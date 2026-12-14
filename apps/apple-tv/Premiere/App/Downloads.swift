import AVFoundation
import Foundation
import LeliBrambasCore
import Observation
import UIKit

enum DownloadState: String, Codable {
    case queued, downloading, paused, checking, ready, failed, unavailable

    var inFlight: Bool {
        switch self {
        case .queued, .downloading, .paused, .checking: true
        default: false
        }
    }
}

enum DownloadFailure: String, Codable, Error {
    case interrupted, storage, unsupported, missing, validation, network

    var message: String {
        switch self {
        case .interrupted: String(localized: "The transfer was interrupted. Retry to start again.")
        case .storage: String(localized: "Check free space on your device, then retry.")
        case .unsupported: String(localized: "This source doesn’t provide an unprotected, downloadable film.")
        case .missing: String(localized: "The local copy is missing. Download it again to watch offline.")
        case .validation: String(localized: "The file didn’t pass the offline playback check.")
        case .network: String(localized: "Check your connection and retry. The source may have expired.")
        }
    }

    static func classify(_ error: Error) -> Self {
        if let known = error as? Self { return known }
        let value = error as NSError
        if value.domain == NSCocoaErrorDomain && value.code == NSUserCancelledError { return .interrupted }
        if value.domain == NSURLErrorDomain {
            switch URLError.Code(rawValue: value.code) {
            case .cancelled: return .interrupted
            case .cannotCreateFile, .cannotMoveFile, .cannotWriteToFile: return .storage
            case .noPermissionsToReadFile, .userAuthenticationRequired: return .unsupported
            default: break
            }
        }
        if value.domain == NSCocoaErrorDomain && value.code == NSFileWriteOutOfSpaceError
            || value.domain == NSPOSIXErrorDomain && value.code == ENOSPC
            || value.domain == AVFoundationErrorDomain && value.code == AVError.diskFull.rawValue {
            return .storage
        }
        if let cause = value.userInfo[NSUnderlyingErrorKey] as? NSError,
           cause !== value, cause.domain == NSPOSIXErrorDomain, cause.code == ENOSPC { return .storage }
        return .network
    }
}

/// The task description contains only this UUID. Neither signed links nor HTTP
/// responses belong in the app's index, UI, logs or playback history.
struct DownloadRecord: Codable, Identifiable {
    let id: UUID
    let owner: String
    let hls: Bool
    let cellular: Bool
    let item: MediaItem
    var state = DownloadState.queued
    var failure: DownloadFailure?
    var bytes: Int64 = 0
    var package: String?

    init(owner: String, film: MediaItem, hls: Bool, cellular: Bool) {
        id = UUID()
        self.owner = owner
        self.hls = hls
        self.cellular = cellular
        item = MediaItem(id: film.id, title: film.title, year: film.year, description: "",
                         category: film.category, posterURL: "", streamURL: "offline://item",
                         durationSeconds: film.durationSeconds.flatMap { $0.isFinite && $0 > 0 ? $0 : nil })
    }

    func media(in root: URL) -> URL? {
        guard hls else { return root.appending(path: "\(id).mp4") }
        return Self.packageURL(package)
    }

    static func packageURL(_ package: String?) -> URL? {
        guard let package, package.hasPrefix("Library/"), package.hasSuffix(".movpkg"),
              !package.split(separator: "/").contains("..") else { return nil }
        return URL(fileURLWithPath: NSHomeDirectory()).appending(path: package)
    }

    func poster(in root: URL) -> URL { root.appending(path: "\(id).jpg") }
}

/// Deleted films must stay inaccessible even when iOS refuses an unlink.
/// Keep only opaque paths for retry. Never include a title, profile or link.
struct DownloadCleanup: Codable {
    let id: UUID
    let package: String?

    func files(in root: URL) -> [URL] {
        var files = ["mp4", "mp4.partial", "jpg"].map { root.appending(path: "\(id).\($0)") }
        if let package = DownloadRecord.packageURL(package) { files.append(package) }
        return files
    }
}

struct DownloadIndex: Codable {
    var entries: [DownloadRecord] = []
    var cellular: Set<String> = []
    // Optional so an existing v1 index remains readable.
    var pendingCleanup: [DownloadCleanup]?

    static func file(_ root: URL) -> URL { root.appending(path: "Downloads-v1.plist") }

    func save(in root: URL) throws {
        var folder = root
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try PropertyListEncoder().encode(self).write(
            to: Self.file(folder), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }
}

struct DownloadProgress {
    var fraction: Double?
    var bytes: Int64 = 0
}

/// A single manager lives for the lifetime of the app. A selection only
/// changes the visible slice. Every delegate event uses its original UUID.
@MainActor
@Observable
final class Downloads {
    private let root: URL
    private let unlink: (URL) throws -> Void
    private var index = DownloadIndex()
    private var profile: String?
    private var catalogue: [Int: MediaItem]?
    private var progress: [UUID: DownloadProgress] = [:]
    private var artworkIDs = Set<UUID>()
    private var indexAvailable = true
    private(set) var storageError: String?
    @ObservationIgnored private let posters = NSCache<NSUUID, UIImage>()
    @ObservationIgnored private var sessions: [String: URLSession] = [:]
    @ObservationIgnored private var tasks: [UUID: URLSessionTask] = [:]
    @ObservationIgnored private var observers: [UUID: NSKeyValueObservation] = [:]
    @ObservationIgnored private var work: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var artworkTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private let events = DownloadEvents()

    init(directory: URL, unlink: @escaping (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }) {
        root = directory.appending(path: "Premiere/Downloads", directoryHint: .isDirectory)
        self.unlink = unlink
        posters.countLimit = 12
        events.manager = self
        do {
            let data = try Data(contentsOf: DownloadIndex.file(root))
            index = try PropertyListDecoder().decode(DownloadIndex.self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            // Nothing saved on this device yet.
        } catch {
            indexAvailable = false
            storageError = String(localized: "Downloads couldn’t be read. Unlock your device and reopen the app.")
            return
        }
        artworkIDs = Set(index.entries.lazy.filter { [root] in
            FileManager.default.fileExists(atPath: $0.poster(in: root).path)
        }.map(\.id))
        checkFiles()
        reconnect()
    }

    func select(_ id: String?) {
        profile = id
        posters.removeAllObjects()
        checkFiles()
    }

    var entries: [DownloadRecord] { index.entries.filter { $0.owner == profile } }
    var offlineItems: [MediaItem] {
        entries.compactMap { localURL(for: $0.item) == nil ? nil : $0.item }
    }
    var storedBytes: Int64 {
        entries.reduce(0) { $0 + ($1.state == .ready ? $1.bytes : 0) }
    }
    var allowsCellular: Bool {
        get { profile.map { index.cellular.contains($0) } ?? false }
        set {
            guard let profile else { return }
            if newValue { index.cellular.insert(profile) } else { index.cellular.remove(profile) }
            if !save() { index.cellular.remove(profile) }
        }
    }

    private func record(_ item: MediaItem) -> DownloadRecord? {
        index.entries.first { $0.owner == profile && $0.item.id == item.id }
    }

    func state(for item: MediaItem) -> DownloadState? { record(item)?.state }
    func meter(for record: DownloadRecord) -> DownloadProgress {
        progress[record.id] ?? DownloadProgress(bytes: record.bytes)
    }

    func localURL(for item: MediaItem) -> URL? {
        guard item.id >= 0, item.available, item.priority != -1,
              let entry = record(item), entry.state == .ready,
              let url = entry.media(in: root), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func artwork(for item: MediaItem) -> UIImage? {
        guard let entry = record(item) else { return nil }
        if let cached = posters.object(forKey: entry.id as NSUUID) { return cached }
        guard artworkIDs.contains(entry.id) else { return nil }
        guard let image = UIImage(contentsOfFile: entry.poster(in: root).path) else { return nil }
        posters.setObject(image, forKey: entry.id as NSUUID)
        return image
    }

    // Only call for authoritative responses. A connection error never revokes
    // somebody's film. Family-wide revocation also stops inactive viewers' jobs.
    func reconcile(catalogue films: [MediaItem]) {
        let eligible = films.filter { $0.id >= 0 && $0.available && $0.priority != -1 && $0.playURL != nil }
        catalogue = Dictionary(eligible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        discard(index.entries.filter { catalogue?[$0.item.id] == nil })
        checkFiles()
    }

    func checkFiles() {
        retryCleanup()
        for entry in index.entries where entry.state == .ready {
            guard let url = entry.media(in: root), FileManager.default.fileExists(atPath: url.path),
                  !entry.hls || AVURLAsset(url: url).assetCache?.isPlayableOffline == true else {
                fail(entry.id, .missing)
                continue
            }
        }
    }

    // Always use the most recent authorised source, even when a Details sheet
    // or a now-playing menu still holds an older signed link.
    func source(for item: MediaItem) -> URL? {
        guard item.id >= 0, item.available, item.priority != -1,
              let film = catalogue?[item.id], let url = film.playURL else { return nil }
        #if DEBUG
        if FamilySession.testing, url.host == "example.test" {
            let args = ProcessInfo.processInfo.arguments
            guard let i = args.firstIndex(of: "--download-port"), args.indices.contains(i + 1),
                  let port = UInt16(args[i + 1]), port > 0 else { return nil }
            return URL(string: "http://127.0.0.1:\(port)/archive-16x9.mp4")
        }
        #endif
        guard ["mp4", "m3u8"].contains(url.pathExtension.lowercased()) else { return nil }
        return url
    }

    func unsupportedReason(for item: MediaItem) -> String? {
        if item.id < 0 { return String(localized: "Demo premieres can’t be downloaded.") }
        if item.priority == -1 { return String(localized: "Downloads are unavailable before release.") }
        if catalogue == nil { return String(localized: "Connect to the archive to download this film.") }
        guard source(for: item) != nil else { return DownloadFailure.unsupported.message }
        return nil
    }

    func start(_ item: MediaItem) {
        guard indexAvailable, let profile, let url = source(for: item), let current = catalogue?[item.id] else { return }
        if let existing = record(item) {
            guard existing.state == .failed || existing.state == .unavailable else { return }
            discard([existing])
        }
        let entry = DownloadRecord(owner: profile, film: current,
                                   hls: url.pathExtension.lowercased() == "m3u8", cellular: allowsCellular)
        index.entries.insert(entry, at: 0)
        guard save() else {
            index.entries.removeAll { $0.id == entry.id }
            return
        }
        artworkTasks[entry.id] = Task { [weak self] in
            await self?.saveArtwork(current, id: entry.id)
            self?.artworkTasks[entry.id] = nil
        }
        if entry.hls {
            work[entry.id] = Task { [weak self] in
                guard !Task.isCancelled else { return }
                let asset = AVURLAsset(url: url, options: [AVURLAssetAllowsCellularAccessKey: entry.cellular])
                do {
                    let (duration, playable, protected) = try await withTaskCancellationHandler {
                        try await asset.load(.duration, .isPlayable, .hasProtectedContent)
                    } onCancel: { asset.cancelLoading() }
                    guard let self, !Task.isCancelled, self.contains(entry.id) else { return }
                    // AVFoundation rejects live assets. Request only finite VOD.
                    guard duration.seconds.isFinite, duration.seconds > 0, playable, !protected,
                          let session = self.session(for: entry) as? AVAssetDownloadURLSession
                    else { self.fail(entry.id, .unsupported); return }
                    let config = AVAssetDownloadConfiguration(asset: asset, title: String(localized: "Private film"))
                    let task = session.makeAssetDownloadTask(downloadConfiguration: config)
                    self.work[entry.id] = nil
                    self.attach(task, id: entry.id, start: true)
                } catch {
                    if !Task.isCancelled { self?.fail(entry.id, .classify(error)) }
                }
            }
        } else {
            var request = URLRequest(url: url)
            request.allowsCellularAccess = entry.cellular
            attach(session(for: entry).downloadTask(with: request), id: entry.id, start: true)
        }
    }

    func pause(_ item: MediaItem) {
        guard let entry = record(item), [.queued, .downloading].contains(entry.state),
              let task = tasks[entry.id], task.state == .running else { return }
        task.suspend()
        update(entry.id) { $0.state = .paused }
    }

    func resume(_ item: MediaItem) {
        guard let entry = record(item), entry.state == .paused, let task = tasks[entry.id] else { return }
        task.resume()
        update(entry.id) { $0.state = .downloading }
    }

    func cancel(_ item: MediaItem) {
        guard let entry = record(item), entry.state.inFlight else { return }
        discard([entry])
    }

    func remove(_ item: MediaItem) {
        if let entry = record(item) { discard([entry]) }
    }

    private func discard(_ entries: [DownloadRecord]) {
        guard !entries.isEmpty else { return }
        let ids = Set(entries.map(\.id))
        index.entries.removeAll { ids.contains($0.id) }
        for entry in entries { retire(entry) }
        // Revoke the entire batch in one atomic write before removing bytes.
        save()
        retryCleanup()
    }

    private func retire(_ entry: DownloadRecord) {
        cleanUp(entry.id)
        posters.removeObject(forKey: entry.id as NSUUID)
        artworkIDs.remove(entry.id)
        if index.pendingCleanup == nil { index.pendingCleanup = [] }
        if index.pendingCleanup?.contains(where: { $0.id == entry.id }) == false {
            index.pendingCleanup?.append(DownloadCleanup(id: entry.id, package: entry.hls ? entry.package : nil))
        }
    }

    private func retryCleanup() {
        guard let pending = index.pendingCleanup, !pending.isEmpty else { return }
        let retained = Set(index.entries.filter { $0.state == .ready || $0.state.inFlight }
            .flatMap { [$0.media(in: root), $0.poster(in: root)].compactMap { $0 } })
        let remaining = pending.filter { cleanup in
            var failed = false
            for url in cleanup.files(in: root) where !retained.contains(url) {
                do { try unlink(url) }
                catch CocoaError.fileNoSuchFile { continue }
                catch { failed = true }
            }
            return failed
        }
        index.pendingCleanup = remaining.isEmpty ? nil : remaining
        save()
    }

    private func cleanUp(_ id: UUID) {
        observers.removeValue(forKey: id)?.invalidate()
        tasks.removeValue(forKey: id)?.cancel()
        work.removeValue(forKey: id)?.cancel()
        artworkTasks.removeValue(forKey: id)?.cancel()
        progress[id] = nil
    }

    private func fail(_ id: UUID, _ cause: DownloadFailure) {
        guard let entry = index.entries.first(where: { $0.id == id }) else { return }
        retire(entry)
        update(id) {
            $0.state = cause == .unsupported ? .unavailable : .failed
            $0.failure = cause
            $0.package = nil
            $0.bytes = 0
        }
        retryCleanup()
    }

    private func contains(_ id: UUID) -> Bool { index.entries.contains { $0.id == id } }

    private func update(_ id: UUID, _ change: (inout DownloadRecord) -> Void) {
        guard let i = index.entries.firstIndex(where: { $0.id == id }) else { return }
        change(&index.entries[i])
        save()
    }

    @discardableResult
    private func save() -> Bool {
        guard indexAvailable else { return false }
        do {
            try index.save(in: root)
            storageError = index.pendingCleanup == nil ? nil
                : String(localized: "Some files couldn’t be removed. Your device will try again when you reopen the app.")
            return true
        } catch {
            storageError = DownloadFailure.storage.message
            return false
        }
    }

    private func saveArtwork(_ item: MediaItem, id: UUID) async {
        guard !Task.isCancelled, contains(id) else { return }
        var still: Still?
        #if DEBUG
        still = Still.preview(item)
        #endif
        if still == nil { still = await Stills.shared.load(item.posterURL, pixels: 560) }
        guard !Task.isCancelled, let entry = index.entries.first(where: { $0.id == id }),
              entry.state.inFlight || entry.state == .ready, let still,
              let data = UIImage(cgImage: still.image).jpegData(compressionQuality: 0.81) else { return }
        do {
            try data.write(to: entry.poster(in: root), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            artworkIDs.insert(id)
        } catch {
            // Artwork is optional. Losing it must never invalidate a film.
        }
    }
}

// MARK: - Background transfer lifecycle

extension Downloads {
    private func session(for entry: DownloadRecord) -> URLSession {
        var key = "Premiere.\(entry.hls ? "hls" : "movie").\(entry.cellular ? "any" : "wifi")"
        #if DEBUG
        if FamilySession.testing { key += ".synthetic" }
        #endif
        if let existing = sessions[key] { return existing }
        let config = URLSessionConfiguration.background(withIdentifier: key)
        config.allowsCellularAccess = entry.cellular
        config.sessionSendsLaunchEvents = true
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let result: URLSession
        if entry.hls {
            result = AVAssetDownloadURLSession(configuration: config, assetDownloadDelegate: events, delegateQueue: .main)
        } else {
            result = URLSession(configuration: config, delegate: events, delegateQueue: .main)
        }
        sessions[key] = result
        DownloadsDelegate.register(key)
        return result
    }

    private func reconnect() {
        let pending = index.entries.filter { $0.state.inFlight }
        guard !pending.isEmpty else { return }
        for entry in pending { _ = session(for: entry) }
        Task { [weak self, sessions] in
            for session in sessions.values {
                let restored = await session.allTasks
                for task in restored {
                    guard let self, let id = task.transferID,
                          self.index.entries.contains(where: { $0.id == id && $0.state.inFlight })
                    else { task.cancel(); continue }
                    guard pending.contains(where: { $0.id == id }), task.state != .completed else { continue }
                    self.attach(task, id: id, start: false)
                }
            }
            guard let self else { return }
            for entry in pending where self.tasks[entry.id] == nil && self.work[entry.id] == nil {
                guard let restored = self.index.entries.first(where: { $0.id == entry.id }),
                      restored.state.inFlight else { continue }
                if let url = restored.media(in: self.root), FileManager.default.fileExists(atPath: url.path) {
                    self.verify(restored, url: url)
                } else {
                    self.fail(entry.id, .interrupted)
                }
            }
        }
    }

    private func attach(_ task: URLSessionTask, id: UUID, start: Bool) {
        tasks[id] = task
        if start { task.taskDescription = id.uuidString }
        observers[id] = task.progress.observe(\.fractionCompleted, options: [.initial, .new]) { [weak self] value, _ in
            let fraction = value.fractionCompleted
            Task { @MainActor in
                guard let self, self.tasks[id] != nil, fraction.isFinite, fraction > 0 else { return }
                self.progress[id, default: DownloadProgress()].fraction = min(fraction, 1)
                self.began(id)
            }
        }
        if start { task.resume() }
        else if task.state == .suspended {
            update(id) { $0.state = .paused }
        } else if index.entries.first(where: { $0.id == id })?.state == .paused {
            task.suspend()
        }
    }

    private func began(_ id: UUID) {
        if index.entries.first(where: { $0.id == id })?.state == .queued {
            update(id) { $0.state = .downloading }
        }
    }

    fileprivate func wrote(_ id: UUID, bytes: Int64, total: Int64) {
        guard contains(id) else { return }
        let fraction = total > 0 ? min(1, Double(bytes) / Double(total)) : nil
        progress[id] = DownloadProgress(fraction: fraction, bytes: max(bytes, 0))
        began(id)
    }

    // AVFoundation owns this package. Never move it. Save a relative path
    // because app container UUIDs can change after an update.
    fileprivate func package(_ id: UUID, location: URL) {
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path + "/"
        let path = location.resolvingSymlinksInPath().path
        guard location.isFileURL, path.hasPrefix(home), path.hasSuffix(".movpkg") else {
            fail(id, .unsupported)
            return
        }
        update(id) { $0.package = String(path.dropFirst(home.count)) }
    }

    // Move URLSession's temporary file synchronously before the callback
    // returns. No file becomes playable until successful task completion AND
    // an independent AVAsset check of the protected copy.
    fileprivate func receive(_ id: UUID, temporary: URL, response: HTTPURLResponse?) {
        guard let entry = index.entries.first(where: { $0.id == id }), entry.state.inFlight, !entry.hls,
              let destination = entry.media(in: root) else { return }
        guard let response, [200, 206].contains(response.statusCode) else {
            let code = response?.statusCode ?? 0
            fail(id, [401, 403, 404, 410].contains(code) ? .unsupported : .network)
            return
        }
        do {
            let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            // A transfer resumed by the system can receive 206 for its final
            // range. Compare the assembled file against the complete length.
            let expected: Int64
            if response.statusCode == 206 {
                guard let length = response.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last,
                      let whole = Int64(length), whole > 0 else { fail(id, .interrupted); return }
                expected = whole
            } else {
                expected = response.expectedContentLength
            }
            guard size > 0, expected < 1 || Int64(size) == expected else {
                fail(id, .interrupted)
                return
            }
            // A successful HTTP response might still be HTML, a manifest or
            // an error payload. Only accept an actual ISO base media file.
            guard try Self.isMovie(temporary) else { fail(id, .unsupported); return }
            do {
                try FileManager.default.moveItem(at: temporary, to: destination)
            } catch {
                // A URLSession temporary file can be readable without being
                // renameable. Copy to a sibling first so a crash cannot leave
                // a partial film at the playable URL.
                let partial = destination.appendingPathExtension("partial")
                defer { try? FileManager.default.removeItem(at: partial) }
                try FileManager.default.copyItem(at: temporary, to: partial)
                try FileManager.default.moveItem(at: partial, to: destination)
            }
            try Self.protect(destination)
        } catch { fail(id, .storage) }
    }

    private static func protect(_ file: URL) throws {
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path
        )
    }

    fileprivate func completed(_ id: UUID, error: Error?) {
        guard let record = index.entries.first(where: { $0.id == id }), record.state.inFlight else { return }
        observers.removeValue(forKey: id)?.invalidate()
        tasks[id] = nil
        if let error { fail(id, .classify(error)); return }
        guard let url = record.media(in: root) else { fail(id, .missing); return }
        verify(record, url: url)
    }

    private func verify(_ entry: DownloadRecord, url: URL) {
        guard work[entry.id] == nil else { return }
        update(entry.id) { $0.state = .checking }
        work[entry.id] = Task { [weak self] in
            do {
                try Self.protect(url)
                let size = try await Self.checkAsset(url, hls: entry.hls)
                guard let self, self.contains(entry.id), !Task.isCancelled else { return }
                self.work[entry.id] = nil
                self.progress[entry.id] = nil
                self.update(entry.id) {
                    $0.state = .ready
                    $0.bytes = size
                }
            } catch {
                if !Task.isCancelled { self?.fail(entry.id, .validation) }
            }
        }
    }

    private nonisolated static func isMovie(_ url: URL) throws -> Bool {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try file.read(upToCount: 12)?.dropFirst(4).prefix(4) == Data("ftyp".utf8)
    }

    @concurrent
    static func checkAsset(_ localURL: URL, hls: Bool) async throws -> Int64 {
        guard localURL.isFileURL, try hls || isMovie(localURL) else { throw DownloadFailure.validation }
        let asset = AVURLAsset(url: localURL, options: [AVURLAssetAllowsCellularAccessKey: false])
        let (playable, length) = try await asset.load(.isPlayable, .duration)
        guard playable, length.seconds.isFinite, length.seconds > 0,
              try await !asset.loadTracks(withMediaType: .video).isEmpty else { throw DownloadFailure.validation }
        if hls {
            guard asset.assetCache?.isPlayableOffline == true else { throw DownloadFailure.validation }
        }
        return try size(of: localURL, package: hls)
    }

    private nonisolated static func size(of url: URL, package: Bool) throws -> Int64 {
        if !package { return Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        guard let files = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]
        ) else { throw DownloadFailure.validation }
        var result: Int64 = 0
        for case let file as URL in files {
            let attributes = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if attributes.isRegularFile == true { result += Int64(attributes.fileSize ?? 0) }
        }
        guard result > 0 else { throw DownloadFailure.validation }
        return result
    }

    fileprivate func finishedBackgroundEvents(_ key: String) {
        // Keep the background wake alive until any newly delivered media has
        // been verified and the resulting state written to disk.
        let checks = index.entries.filter { $0.state == .checking }.compactMap { work[$0.id] }
        Task {
            for task in checks { await task.value }
            DownloadsDelegate.finish(key)
        }
    }
}

private extension URLSessionTask {
    var transferID: UUID? { taskDescription.flatMap(UUID.init(uuidString:)) }
}

/// All sessions use OperationQueue.main. This lets delegate delivery and
/// index mutation share strict ordering, including cancellation races.
@MainActor
private final class DownloadEvents: NSObject, URLSessionDownloadDelegate, AVAssetDownloadDelegate {
    weak var manager: Downloads?

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.transferID else { return }
        MainActor.assumeIsolated {
            manager?.wrote(id, bytes: totalBytesWritten, total: totalBytesExpectedToWrite)
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.transferID else { return }
        MainActor.assumeIsolated {
            manager?.receive(id, temporary: location, response: downloadTask.response as? HTTPURLResponse)
        }
    }

    nonisolated func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                                willDownloadTo location: URL) {
        guard let id = assetDownloadTask.transferID else { return }
        MainActor.assumeIsolated { manager?.package(id, location: location) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.transferID else { return }
        MainActor.assumeIsolated { manager?.completed(id, error: error) }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let key = session.configuration.identifier else { return }
        MainActor.assumeIsolated { manager?.finishedBackgroundEvents(key) }
    }
}

@MainActor
final class DownloadsDelegate: NSObject, UIApplicationDelegate {
    private static var completions: [String: () -> Void] = [:]
    private static var registered = Set<String>()

    fileprivate static func register(_ key: String) { registered.insert(key) }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        // A cancelled or revoked transfer can wake a cold process after its
        // record has gone. No reattached session will send finish events then.
        guard Self.registered.contains(identifier) else { completionHandler(); return }
        Self.completions.updateValue(completionHandler, forKey: identifier)?()
    }

    fileprivate static func finish(_ key: String) { completions.removeValue(forKey: key)?() }
}
