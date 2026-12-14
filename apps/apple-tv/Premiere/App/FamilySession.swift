import Foundation
import Observation
import LeliBrambasCore

struct LocalProfile: Codable, Identifiable, Hashable {
    enum Display: String, CaseIterable, Codable { case initials = "Initials", symbol = "Symbol", both = "Both" }

    let id: String
    var name: String
    var initials: String
    var accentHex: String
    var symbol: GoldSymbol = .clapperboard
    var display = Display.initials
    var admin = false

    init(_ viewer: ViewerProfile? = nil, admin: Bool = false) {
        id = viewer?.id ?? UUID().uuidString
        name = viewer?.name ?? ""
        initials = viewer?.initials ?? ""
        accentHex = viewer?.accentHex ?? "#70D8FF"
        self.admin = admin
    }

    var viewer: ViewerProfile { ViewerProfile(id: id, name: name, initials: initials, accentHex: accentHex) }
    var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            name.count <= 40 && initials.count == 2 && initials.allSatisfy { letter in
                letter.isLetter && !letter.unicodeScalars.contains { $0.properties.isEmojiPresentation }
            }
    }
}

/// One identity for the family, separate local libraries for each viewer.
@MainActor
@Observable
final class FamilySession {
    struct Active {
        let profile: ViewerProfile
        let catalogue: Catalogue
        let channels: ChannelStore
    }

    private let directory: URL
    let style: FamilyStyle
    let downloads: Downloads
    let schedule: PremiereSchedule
    private let roster: FamilyFile<[LocalProfile]>
    private(set) var profiles: [LocalProfile] = []
    private(set) var cover: MediaItem?
    var current: LocalProfile? { profiles.first { $0.id == active?.profile.id } }
    var isAdmin: Bool { current?.admin == true }
    private(set) var active: Active?
    private(set) var showsIntro = true
    var error: String?

    init(directory: URL, downloads manager: Downloads? = nil) {
        self.directory = directory
        style = FamilyStyle(directory: directory)
        schedule = PremiereSchedule(directory: directory)
        downloads = manager ?? Downloads(directory: directory)
        roster = FamilyFile(directory, "Profiles-v1.plist")
        showsIntro = style.options.intro
        error = style.storageError ?? schedule.error
        let seeds = Arrival.profiles.enumerated().map { LocalProfile($1, admin: $0 == 0) }
        do {
            if let stored = try roster.read() {
                guard stored.contains(where: \.admin), Set(stored.map(\.id)).count == stored.count,
                      stored.allSatisfy({ entry in
                          UUID(uuidString: entry.id) != nil || seeds.contains { $0.id == entry.id }
                      }) else { throw CocoaError(.fileReadCorruptFile) }
                profiles = stored
            } else {
                profiles = seeds
                try roster.write(seeds)
            }
        } catch { self.error = "Your local profiles couldn’t be loaded or saved. Check storage and reopen the app." }
    }

    static func launch() -> FamilySession {
        let root = URL.applicationSupportDirectory
        #if DEBUG
        if testing {
            let fixtures = fixtureRoot.appending(path: "SyntheticTests")
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--reset-fixtures") {
                try? FileManager.default.removeItem(at: fixtures)
            }
            let session = FamilySession(directory: fixtures)
            if !arguments.contains("--test-arrival"), let first = session.profiles.first?.viewer {
                session.select(first)
            }
            return session
        }
        #endif
        return FamilySession(directory: root)
    }

    /// An OS transfer callback can start a cold process while the fully
    /// protected roster is locked. Reuse its in-flight transfer manager.
    func afterUnlock() -> FamilySession {
        guard active == nil, profiles.isEmpty else { return self }
        return FamilySession(directory: directory, downloads: downloads)
    }

    #if DEBUG
    // Some managed Simulator hosts allow creating but deny replacing files in
    // CoreSimulator/Devices. Keep the synthetic suite isolated per installation.
    nonisolated static let fixtureRoot: URL = {
        let local = URL.applicationSupportDirectory
        #if targetEnvironment(simulator)
        let probe = URL.temporaryDirectory.appending(path: UUID().uuidString)
        do {
            try Data().write(to: probe, options: .atomic)
            try FileManager.default.removeItem(at: probe)
        } catch {
            if let install = UUID(uuidString: URL(filePath: NSHomeDirectory()).lastPathComponent) {
                let folder = URL(filePath: "/private/tmp").appending(path: "PremiereTests-" + install.uuidString)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                         attributes: [.posixPermissions: 0o700])
                return folder
            }
        }
        #endif
        return local
    }()

    static var testing: Bool {
        DebugLaunchOptions.fixtureMode || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
    #endif

    func select(_ profile: ViewerProfile) {
        guard active == nil, let profile = profiles.first(where: { $0.id == profile.id })?.viewer else { return }
        let viewer = directory.appending(path: "Profiles").appending(path: profile.id)
        do {
            try Archive.migrateIfNeeded(from: directory, to: viewer)
            downloads.select(profile.id)
            let catalogue = Catalogue.make(directory: viewer)
            catalogue.connect(downloads, schedule: schedule)
            active = Active(profile: profile, catalogue: catalogue, channels: ChannelStore(directory: viewer))
            cover = nil
            showsIntro = false
        } catch {
            self.error = "Your previous library couldn’t be moved to this profile. It’s still saved. Check available storage and try again."
        }
    }

    func switchProfile() {
        active = nil
        downloads.select(nil)
    }

    func save(_ profile: LocalProfile) throws {
        guard !profiles.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        guard profile.valid else { throw CocoaError(.fileWriteInvalidFileName) }
        var values = profiles
        var draft = profile
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = values.firstIndex(where: { $0.id == profile.id }) {
            draft.admin = values[index].admin
            values[index] = draft
        } else {
            guard UUID(uuidString: draft.id) != nil else { throw CocoaError(.fileWriteInvalidFileName) }
            draft.admin = false
            values.append(draft)
        }
        try roster.write(values)
        profiles = values
    }

    func setAdmin(_ enabled: Bool, id: String) throws {
        guard isAdmin, let index = profiles.firstIndex(where: { $0.id == id }) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        var values = profiles
        values[index].admin = enabled
        guard values.contains(where: \.admin) else { throw CocoaError(.fileWriteNoPermission) }
        try roster.write(values)
        profiles = values
    }

    /// The viewer-independent catalogue is read in memory. No account is selected here.
    func prepareCover() async {
        guard active == nil else { return }
        cover = nil
        do {
            let films: [MediaItem]
            #if DEBUG
            if Self.testing {
                let args = ProcessInfo.processInfo.arguments
                films = args.contains("--offline") || args.contains("--empty") ? [] : FixtureCatalog.items
                if args.contains("--offline") { return }
            } else { films = try await Catalogue.live() }
            #else
            films = try await Catalogue.live()
            #endif
            guard !Task.isCancelled, active == nil else { return }
            downloads.reconcile(catalogue: films)
            let eligible = films.filter { $0.playURL != nil && (!$0.posterURL.isEmpty || $0.backdropURL != nil) }
            cover = eligible.first { $0.id == style.options.filmID && style.options.feature == .library }
                ?? eligible.first(where: \.featured) ?? eligible.first
        } catch {
            guard !Task.isCancelled, active == nil else { return }
            if let failure = error as? MoviesAPIError {
                switch failure {
                case .emptyCatalogue, .unsuccessfulStatus(401), .unsuccessfulStatus(403):
                    downloads.reconcile(catalogue: [])
                    await Stills.shared.clear()
                default: break
                }
            }
        }
    }
}
