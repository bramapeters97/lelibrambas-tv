import LeliBrambasCore
import XCTest
@testable import Premiere

@MainActor
final class DownloadsTests: XCTestCase {
    private let directory = FamilySession.fixtureRoot.appending(path: UUID().uuidString)
    private var root: URL { directory.appending(path: "Premiere/Downloads", directoryHint: .isDirectory) }

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    private func film(id: Int = 51, available: Bool = true, priority: Int = 0, hls: Bool = false) -> MediaItem {
        let path = hls ? "movie.m3u8" : "movie.mp4"
        return MediaItem(id: id, title: "Lighthouse", year: 2000, description: "Never store this description",
                         category: "Summer", posterURL: "https://example.invalid/art.jpg?private-art",
                         streamURL: "https://example.invalid/\(path)?private-link", playbackAssetID: "private-id",
                         available: available, priority: priority)
    }

    /// Seed only the persistence layer. The UI transfer test exercises the
    /// separate HTTP download path. This fixture is never a download source.
    private func savedMedia() throws -> URL {
        var record = DownloadRecord(owner: "alpha", film: film(), hls: false, cellular: false)
        record.state = .ready
        let source = try XCTUnwrap(Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4"))
        let data = try Data(contentsOf: source)
        record.bytes = Int64(data.count)
        try DownloadIndex(entries: [record]).save(in: root)
        let file = try XCTUnwrap(record.media(in: root))
        try data.write(to: file)
        return file
    }

    func testProtectedSnapshotOmitsPrivateURLsAndSurvivesRelaunchPerViewer() throws {
        let file = try savedMedia()
        let data = try Data(contentsOf: DownloadIndex.file(root))
        for forbidden in ["https://", "private-art", "private-link", "private-id", "Never store"] {
            XCTAssertNil(data.range(of: Data(forbidden.utf8)))
        }
        let downloads = Downloads(directory: directory)
        XCTAssertTrue(downloads.offlineItems.isEmpty)
        downloads.select("alpha")
        XCTAssertFalse(downloads.allowsCellular)
        downloads.allowsCellular = true
        downloads.select("beta")
        XCTAssertFalse(downloads.allowsCellular)
        XCTAssertTrue(downloads.offlineItems.isEmpty)
        XCTAssertNil(downloads.localURL(for: film()))
        downloads.remove(film())
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        let cold = Downloads(directory: directory)
        cold.select("alpha")
        XCTAssertTrue(cold.allowsCellular)
        XCTAssertEqual(cold.state(for: film()), .ready)
        XCTAssertGreaterThan(cold.storedBytes, 0)
        let archive = Archive(directory: directory)
        archive.downloads = cold
        archive.items = cold.offlineItems
        let local = try XCTUnwrap(archive.items.first)
        XCTAssertNil(local.playURL)
        XCTAssertEqual(archive.playbackURL(for: local), file)
        cold.reconcile(catalogue: [film()])
        cold.start(film())
        XCTAssertEqual(cold.entries.count, 1)
        XCTAssertEqual(cold.localURL(for: film()), file)
        cold.remove(film())
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(cold.offlineItems.isEmpty)
    }

    func testOfflineEventRequiresLocalSourceAndRelease() async throws {
        let file = try savedMedia()
        let downloads = Downloads(directory: directory)
        downloads.select("alpha")
        final class Clock { var date = Date(timeIntervalSinceReferenceDate: 100) }
        let clock = Clock()
        let schedule = PremiereSchedule(directory: directory, clock: { clock.date })
        let event = FamilyEvent(sourceID: 51, title: "Lighthouse Night", category: "Summer",
                                description: "", artwork: "StockLake", start: clock.date.addingTimeInterval(10))
        try schedule.save(event)
        let archive = Archive(directory: directory)
        let catalogue = Catalogue(archive: archive) { throw URLError(.notConnectedToInternet) }
        catalogue.connect(downloads, schedule: schedule)
        await catalogue.refresh()
        XCTAssertEqual(catalogue.spotlight?.id, event.id)
        XCTAssertFalse(archive.items.contains { $0.id == event.id })
        clock.date = event.start
        catalogue.synchronize()
        let demo = try XCTUnwrap(archive.items.first { $0.id == event.id })
        XCTAssertEqual(archive.playbackURL(for: demo), file)
        downloads.select("beta")
        catalogue.synchronize()
        XCTAssertNil(catalogue.spotlight)
        XCTAssertNil(archive.playbackURL(for: demo))
    }

    func testOfflineValidationRejectsManifestRemoteAndNonVideoContent() async throws {
        let file = try savedMedia()
        let size = try await Downloads.checkAsset(file, hls: false)
        XCTAssertGreaterThan(size, 0)
        try Data("#EXTM3U\n#EXT-X-ENDLIST".utf8).write(to: file)
        for url in [file, try XCTUnwrap(film().playURL)] {
            do {
                _ = try await Downloads.checkAsset(url, hls: false)
                XCTFail("Accepted an invalid offline file")
            } catch {}
        }
    }

    func testPurgeAndAuthoritativeRevocationEvenForInactiveViewer() throws {
        let file = try savedMedia()
        let downloads = Downloads(directory: directory)
        downloads.select("alpha")
        XCTAssertNil(downloads.localURL(for: film(available: false)))
        XCTAssertNil(downloads.localURL(for: film(priority: -1)))
        try FileManager.default.removeItem(at: file)
        downloads.checkFiles()
        XCTAssertEqual(downloads.state(for: film()), .failed)
        XCTAssertTrue(downloads.offlineItems.isEmpty)
        let restoredFile = try savedMedia()
        let restored = Downloads(directory: directory)
        restored.select("beta")
        restored.reconcile(catalogue: [film(priority: -1)])
        restored.select("alpha")
        XCTAssertTrue(restored.entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: restoredFile.path))
    }

    func testFailedCleanupCannotResurrectRevokedFilmAndRetriesAfterColdStart() throws {
        let file = try savedMedia()
        let partial = file.appendingPathExtension("partial")
        let poster = file.deletingPathExtension().appendingPathExtension("jpg")
        try Data([1]).write(to: partial)
        try Data([2]).write(to: poster)
        let downloads = Downloads(directory: directory) { _ in throw CocoaError(.fileWriteNoPermission) }
        downloads.select("alpha")
        downloads.reconcile(catalogue: [])
        XCTAssertTrue(downloads.entries.isEmpty)
        XCTAssertNil(downloads.localURL(for: film()))
        XCTAssertNotNil(downloads.storageError)
        downloads.allowsCellular = true
        XCTAssertNotNil(downloads.storageError)
        for path in [file, poster, partial] { XCTAssertTrue(FileManager.default.fileExists(atPath: path.path)) }
        let pending = try PropertyListDecoder().decode(DownloadIndex.self, from: Data(contentsOf: DownloadIndex.file(root)))
        XCTAssertEqual(pending.pendingCleanup?.count, 1)
        XCTAssertTrue(pending.entries.isEmpty)

        let cold = Downloads(directory: directory)
        cold.select("alpha")
        XCTAssertNil(cold.storageError)
        XCTAssertTrue(cold.offlineItems.isEmpty)
        let cleared = try PropertyListDecoder().decode(DownloadIndex.self, from: Data(contentsOf: DownloadIndex.file(root)))
        XCTAssertNil(cleared.pendingCleanup)
        for path in [file, poster, partial] { XCTAssertFalse(FileManager.default.fileExists(atPath: path.path)) }
    }

    func testCleanupNeverDeletesAnotherViewersCopy() throws {
        let file = try savedMedia()
        let id = try XCTUnwrap(UUID(uuidString: file.deletingPathExtension().lastPathComponent))
        var index = try PropertyListDecoder().decode(DownloadIndex.self, from: Data(contentsOf: DownloadIndex.file(root)))
        index.pendingCleanup = [.init(id: id, package: "Library/../example.movpkg")]
        try index.save(in: root)
        let restored = Downloads(directory: directory)
        restored.select("alpha")
        XCTAssertNil(DownloadRecord.packageURL("Library/../example.movpkg"))
        XCTAssertEqual(restored.localURL(for: film()), file)
    }

    func testEarlyCancellationAndViewerSwitchDoNotDuplicateOrReassignTransfer() async throws {
        let downloads = Downloads(directory: directory)
        let source = film(hls: true)
        downloads.reconcile(catalogue: [source, film(id: -11), film(id: 64, available: false)])
        downloads.select("alpha")
        XCTAssertNotNil(downloads.unsupportedReason(for: film(id: -11)))
        XCTAssertNotNil(downloads.unsupportedReason(for: film(id: 64, available: false)))
        downloads.start(source)
        downloads.start(source)
        XCTAssertEqual(downloads.entries.count, 1)
        XCTAssertEqual(downloads.state(for: source), .queued)
        downloads.select("beta")
        downloads.cancel(source)
        XCTAssertTrue(downloads.entries.isEmpty)
        downloads.select("alpha")
        XCTAssertEqual(downloads.state(for: source), .queued)
        // Cancel before the main-actor VOD preflight can open a connection.
        downloads.cancel(source)
        await Task.yield()
        XCTAssertTrue(downloads.entries.isEmpty)
        XCTAssertNil(downloads.localURL(for: source))
        XCTAssertEqual(DownloadFailure.classify(CocoaError(.fileWriteOutOfSpace)), .storage)
        XCTAssertEqual(DownloadFailure.classify(URLError(.cancelled)), .interrupted)
    }
}
