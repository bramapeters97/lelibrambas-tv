import Foundation
import LeliBrambasCore
import Observation

extension MediaItem {
    var playURL: URL? {
        guard available, priority != -1,
              let source = streamURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              var parts = URLComponents(string: source),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil else { return nil }

        // Some legacy watch links use HTTP. Resolve only known Cloudflare player
        // links to HTTPS locally, without ever issuing a cleartext request.
        if parts.scheme?.lowercased() == "http" {
            guard host == "videodelivery.net" || host.hasSuffix(".videodelivery.net")
                    || host.hasSuffix(".cloudflarestream.com"),
                  parts.port == nil,
                  ["watch", "iframe"].contains(parts.url?.lastPathComponent.lowercased()) else { return nil }
            parts.scheme = "https"
        }
        return try? PlaybackURLResolver.resolve(parts.string)
    }
}

/// One local library, keyed by catalogue ID. Metadata, images and stream
/// addresses are always resolved against the current in-memory catalogue.
@MainActor
@Observable
final class Archive {
    var items: [MediaItem] = [] {
        didSet { catalogue = Index(items) }
    }
    private var catalogue = Index([])
    weak var downloads: Downloads?
    weak var schedule: PremiereSchedule?

    /// Resolve by identity again at the moment of use, including stale navigation links.
    func playbackURL(for requested: MediaItem) -> URL? {
        guard var item = catalogue.byID[requested.id], item.available, item.priority != -1 else { return nil }
        if item.id < 0 {
            guard let schedule, let event = schedule.events.first(where: { $0.id == item.id }),
                  event.released(at: schedule.now), let source = catalogue.byID[event.sourceID] else { return nil }
            item = source
        }
        if let local = downloads?.localURL(for: item) { return local }
        guard let remote = item.playURL else { return nil }
        #if DEBUG
        if DebugLaunchOptions.fixtureMode {
            let args = ProcessInfo.processInfo.arguments
            guard !args.contains("--offline") else { return nil }
            if args.contains("--download-port") {
                guard let url = downloads?.source(for: item), url.host == "127.0.0.1" else { return nil }
                return url
            }
            guard let clip = Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4") else { return nil }
            #if targetEnvironment(simulator)
            if args.contains("--scenic-fixtures"), !args.contains("--missing-clip"),
               let scene = Still.scenes[item.id] {
                let file = URL(filePath: "/private/tmp/PremiereScenes").appending(path: scene + ".mp4")
                if FileManager.default.fileExists(atPath: file.path) { return file }
            }
            #endif
            return args.contains("--missing-clip")
                ? clip.deletingLastPathComponent().appending(path: "unavailable-fixture.mp4") : clip
        }
        #endif
        return remote
    }
    private var library = Library() {
        didSet { persist() }
    }
    private let file: URL
    private var libraryReadable = true
    var storageError: String?

    private struct Progress: Codable {
        let id: Int
        let seconds: Double
        let duration: Double?
        let completed: Bool
    }

    private struct Library: Codable {
        var favourites: [Int] = []
        var history: [Progress] = []
        var recordsHistory = true
        var useCellular = false
        var autoResume = true
        var privacyScreen = true
    }

    private static func libraryFile(in root: URL) -> URL {
        root.appending(path: "Premiere/Library-v1.json")
    }

    /// Build 1 had no profiles. Assign its single library once, on first selection.
    /// A same-volume move never overwrites a viewer's existing file.
    static func migrateIfNeeded(from root: URL, to viewer: URL) throws {
        let source = libraryFile(in: root)
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        let destination = libraryFile(in: viewer)
        var folder = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try FileManager.default.moveItem(at: source, to: destination)
    }

    init(directory: URL? = nil) {
        file = Self.libraryFile(in: directory ?? URL.applicationSupportDirectory)
        do {
            library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            // First launch. Don't create a file until the first change.
        } catch {
            libraryReadable = false
            storageError = "Your local library couldn’t be read. Unlock this device and reopen the app. Your saved library has been kept."
        }
    }

    private func persist() {
        if !libraryReadable {
            // A blocked directory can recover. Only resume writes when we
            // have positively established there is no previous snapshot.
            do {
                _ = try Data(contentsOf: file)
            } catch CocoaError.fileReadNoSuchFile {
                libraryReadable = true
            } catch {}
            guard libraryReadable else {
                storageError = "Your saved library is unavailable. Changes are temporary."
                return
            }
        }
        do {
            var directory = file.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)

            // Small, ordered snapshots keep a close or a background transition
            // from racing a pending save. PiP can still save after screen lock.
            let data = try JSONEncoder().encode(library)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            storageError = nil
        } catch {
            storageError = "Changes couldn’t be saved on this device. Check available storage and try again."
        }
    }

    var recordsHistory: Bool {
        get { library.recordsHistory }
        set { library.recordsHistory = newValue }
    }

    var useCellular: Bool {
        get { library.useCellular }
        set { library.useCellular = newValue }
    }

    var autoResume: Bool {
        get { library.autoResume }
        set { library.autoResume = newValue }
    }

    var privacyScreen: Bool {
        get { library.privacyScreen }
        set { library.privacyScreen = newValue }
    }

    var favourites: [MediaItem] { library.favourites.compactMap { catalogue.byID[$0] } }
    var history: [MediaItem] { library.history.compactMap { catalogue.byID[$0.id] } }
    var continuing: [MediaItem] {
        library.history.compactMap { progress in
            guard canResume(progress), let film = catalogue.byID[progress.id],
                  playbackURL(for: film) != nil else { return nil }
            return film
        }
    }

    func isFavourite(_ item: MediaItem) -> Bool {
        library.favourites.contains(item.id)
    }

    func toggleFavourite(_ item: MediaItem) {
        if isFavourite(item) {
            library.favourites.removeAll { $0 == item.id }
        } else {
            library.favourites.insert(item.id, at: 0)
        }
    }

    func record(_ item: MediaItem, seconds: Double, duration: Double?, completed: Bool) {
        guard recordsHistory, seconds.isFinite, seconds >= 0, seconds > 0 || completed else { return }
        let length = [duration, item.durationSeconds, progress(for: item)?.duration]
            .compactMap { $0 }.first { $0.isFinite && $0 > 0 }
        let position = min(seconds, length ?? seconds)
        // Keep the existing Apple viewer's five-second and 94% thresholds.
        let finished = completed || (length.map { position / $0 >= 0.94 } ?? false)
        let entry = Progress(id: item.id, seconds: position, duration: length, completed: finished)
        var entries = library.history
        entries.removeAll { $0.id == item.id }
        entries.insert(entry, at: 0)
        library.history = entries
    }

    private func progress(for item: MediaItem) -> Progress? {
        library.history.first { $0.id == item.id }
    }

    private func canResume(_ progress: Progress) -> Bool {
        progress.seconds >= 5 && !progress.completed
    }

    func resume(_ item: MediaItem) -> Double {
        guard let entry = progress(for: item), canResume(entry) else { return 0 }
        return entry.seconds
    }

    func fraction(_ item: MediaItem) -> Double {
        guard let entry = progress(for: item) else { return 0 }
        if entry.completed { return 1 }
        guard let length = entry.duration, length > 0 else { return 0 }
        return min(1, max(0, entry.seconds / length))
    }

    func clearHistory() { library.history = [] }
    func clearFavourites() { library.favourites = [] }
    func forget(_ item: MediaItem) { library.history.removeAll { $0.id == item.id } }

    var featured: [MediaItem] { catalogue.featured }
    var recent: [MediaItem] { catalogue.recent }
    var sections: [CatalogSection] { catalogue.sections }

    func related(to item: MediaItem) -> [MediaItem] {
        catalogue.ordered.filter { $0.id != item.id && $0.category == item.category }
    }

    /// Keep a predictable cold start. After viewing, boost categories of
    /// favourites and recent watches, leaving ties in editorial order.
    var recommendations: [MediaItem] {
        var affinity: [String: Int] = [:]
        for film in favourites { affinity[film.category, default: 0] += 3 }
        for (index, film) in history.prefix(12).enumerated() {
            affinity[film.category, default: 0] += index < 4 ? 2 : 1
        }
        let known = Set(library.history.map(\.id)).union(library.favourites)
        return catalogue.ordered
            .filter { !known.contains($0.id) && playbackURL(for: $0) != nil }
            .sorted { affinity[$0.category, default: 0] > affinity[$1.category, default: 0] }
    }

    func search(_ query: String, category: String?, year: Int?, playableOnly: Bool) -> [MediaItem] {
        let terms = Index.fold(query).split(whereSeparator: \.isWhitespace)
        return catalogue.ordered.filter { film in
            guard category == nil || film.category == category,
                  year == nil || film.year == year,
                  !playableOnly || playbackURL(for: film) != nil,
                  let text = catalogue.searchText[film.id] else { return false }
            return terms.allSatisfy { text.contains($0) }
        }
    }

    /// Built once per catalogue refresh, never per keystroke or playback tick.
    private struct Index {
        let ordered: [MediaItem]
        let byID: [Int: MediaItem]
        let searchText: [Int: String]
        let featured: [MediaItem]
        let recent: [MediaItem]
        let sections: [CatalogSection]

        init(_ items: [MediaItem]) {
            // Swift's stable sort preserves API order for equal priorities.
            ordered = items.sorted { $0.priority > $1.priority }
            byID = Dictionary(ordered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            searchText = byID.mapValues { film in
                Self.fold([film.title, film.description, film.category, film.year.map(String.init) ?? ""]
                    .joined(separator: " "))
            }
            let picks = ordered.filter(\.featured)
            featured = picks.isEmpty ? Array(ordered.filter { $0.playURL != nil }.prefix(1)) : picks
            sections = CatalogOrganizer.sectionsPreservingItemOrder(from: ordered)
            recent = ordered.filter { $0.priority != -1 }
                .map { ($0, Self.date($0.createdAt)) }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
        }

        static func fold(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
        }

        // D1 uses UTC "YYYY-MM-DD HH:MM:SS". Also handle full ISO timestamps,
        // fractional seconds and offsets without sorting by a display string.
        private static func date(_ string: String?) -> Date {
            guard var value = string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  value.count >= 10 else { return .distantPast }
            if value.count == 10 { value += "T00:00:00" }
            value = value.replacingOccurrences(of: " ", with: "T")
            if !value.hasSuffix("Z"), !value.dropFirst(10).contains(where: { $0 == "+" || $0 == "-" }) {
                value += "Z"
            }
            let style = Date.ISO8601FormatStyle(includingFractionalSeconds: value.contains("."))
            return (try? style.parse(value)) ?? .distantPast
        }
    }
}
