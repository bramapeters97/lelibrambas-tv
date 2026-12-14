import AVFoundation
import LeliBrambasCore
import XCTest
@testable import Premiere

@MainActor
final class ChannelTests: XCTestCase {
    private let epoch = Date(timeIntervalSinceReferenceDate: 0)

    func testWallClockTuneAndExactWrap() throws {
        func programme(_ seconds: Double) -> [ChannelClock.Slot] {
            ChannelClock.programme(anchor: epoch, ids: [1, 2], durations: [1: 60, 2: 90],
                                   at: epoch.addingTimeInterval(seconds))
        }
        let joined = programme(75)
        XCTAssertEqual(joined.map(\.id), [2, 1, 2])
        XCTAssertEqual(joined.first?.offset(at: epoch.addingTimeInterval(75)), 15)
        XCTAssertEqual(joined.map(\.start), [60, 150, 210].map { epoch.addingTimeInterval($0) })
        let wrapped = try XCTUnwrap(programme(150).first)
        XCTAssertEqual(wrapped.id, 1)
        XCTAssertEqual(wrapped.offset(at: epoch.addingTimeInterval(150)), 0)
        XCTAssertEqual(programme(60).first?.id, 2)
        XCTAssertEqual(programme(-1).first?.id, 2)
        XCTAssertEqual(programme(150 * 1234 + 75).first?.id, 2)
    }

    func testInvalidLengthsUnknownItemsAndSingleFilmLoop() {
        let durations: [Int: Double] = [1: .infinity, 2: .nan, 3: -1, 4: 0, 5: 31]
        let date = epoch.addingTimeInterval(67)
        let empty = ChannelClock.programme(anchor: epoch, ids: [1, 2, 3, 4, 6], durations: durations, at: date)
        XCTAssertTrue(empty.isEmpty)
        let one = ChannelClock.programme(anchor: epoch, ids: [5, 6, 1], durations: durations, at: date)
        XCTAssertEqual(one.map(\.id), [5])
        XCTAssertEqual(one.first?.offset(at: date), 5)
    }

    func testChannelsTrackCollectionsAndPreserveLocalOrderPerViewer() throws {
        let folder = FamilySession.fixtureRoot.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = folder.appending(path: "a")
        let films = Array(FixtureCatalog.items.prefix(3))
        let store = ChannelStore(directory: a, now: { self.epoch })
        store.sync(films)
        let initial = try XCTUnwrap(store.current)
        XCTAssertEqual(initial.filmIDs, [1, 2, 3])
        XCTAssertEqual(store.channels.count, 4)
        store.step(-1)
        XCTAssertEqual(store.current, store.channels.last)
        store.step(1)
        XCTAssertEqual(store.current, initial)
        let collection = TVChannel(name: "Travel", source: .collection(films[1].category), filmIDs: [], anchor: epoch)
        store.save(collection)
        XCTAssertEqual(store.current?.filmIDs, [2])
        store.sync(films + [FixtureCatalog.items[4]])
        XCTAssertEqual(store.current?.filmIDs, [2, 5])
        var playlist = TVChannel(name: "At home", source: .playlist, filmIDs: [3, 1], anchor: epoch)
        store.save(playlist)
        playlist.filmIDs.reverse()
        playlist.name = "Cove"
        store.save(playlist)
        store.move(from: IndexSet(integer: store.channels.count - 1), to: 0)
        XCTAssertNil(store.error)

        let restored = ChannelStore(directory: a)
        restored.sync(Array(films.reversed()))
        XCTAssertEqual(restored.channels.first, playlist)
        XCTAssertEqual(restored.current, playlist)
        XCTAssertEqual(restored.channels.first { $0.id == initial.id }, initial)
        restored.delete(playlist.id)
        XCTAssertFalse(restored.channels.contains(playlist))
        restored.delete(initial.id)
        XCTAssertTrue(restored.channels.contains(initial))
        let other = ChannelStore(directory: folder.appending(path: "b"))
        other.sync(films)
        XCTAssertTrue(other.channels.allSatisfy(\.curated))
        XCTAssertFalse(other.channels.contains { $0.id == initial.id })
    }

    func testPartialCatalogueDoesNotReplacePersistedSchedule() throws {
        let directory = FamilySession.fixtureRoot.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let films = Array(FixtureCatalog.items.prefix(3))
        let original = ChannelStore(directory: directory)
        original.sync(films)
        let family = try XCTUnwrap(original.current)
        let offline = ChannelStore(directory: directory)
        offline.sync([films[1]], authoritative: false)
        XCTAssertEqual(offline.current, family)
        XCTAssertEqual(offline.channels.count, 2)
        XCTAssertEqual(offline.byID.keys.sorted(), [2])
        let reconnected = ChannelStore(directory: directory)
        reconnected.sync(films)
        XCTAssertEqual(reconnected.current, family)
        offline.sync([films[1]], authoritative: true)
        XCTAssertEqual(offline.current?.filmIDs, [2])
    }

    private func waitFor(_ predicate: () -> Bool, seconds: Int = 10) async throws {
        for _ in 0..<(seconds * 20) {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Channel did not reach expected state.")
    }

    func testRapidChangesAndCancellationIgnoreDelayedDurations() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4"))
        let sources = FixtureCatalog.items.prefix(3).map { ChannelFilm(film: $0, url: url) }
        let channels = sources.map {
            TVChannel(name: "Test", source: .playlist, filmIDs: [$0.film.id], anchor: Date())
        }
        var stalled: CheckedContinuation<[Int: Double], Never>?
        let broadcast = ChannelPlayer(resolve: { films, _ in
            if films.first?.film.id == 1 {
                return await withCheckedContinuation { stalled = $0 }
            }
            return [2: 16, 3: 16]
        })
        broadcast.player.isMuted = true
        defer { broadcast.stop() }
        broadcast.tune(channels[0], sources: sources, cellular: false)
        try await waitFor { stalled != nil }
        broadcast.tune(channels[1], sources: sources, cellular: false)
        broadcast.tune(channels[2], sources: sources, cellular: false)
        stalled?.resume(returning: [1: 16])
        try await waitFor { broadcast.phase == .ready }
        XCTAssertEqual(broadcast.current?.id, 3)
        broadcast.stop()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(broadcast.phase, .idle)
        XCTAssertNil(broadcast.player.currentItem)
        XCTAssertNil(broadcast.current)
    }

    func testInterruptionWhilePreparingAndWhileManuallyPaused() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4"))
        let source = ChannelFilm(film: FixtureCatalog.items[0], url: url)
        var stalled: CheckedContinuation<[Int: Double], Never>?
        let broadcast = ChannelPlayer(resolve: { _, _ in
            await withCheckedContinuation { stalled = $0 }
        })
        defer { broadcast.stop() }
        broadcast.player.isMuted = true
        let channel = TVChannel(name: "Test", source: .playlist, filmIDs: [1], anchor: Date())
        broadcast.tune(channel, sources: [source], cellular: false)
        try await waitFor { stalled != nil }
        broadcast.interruptionBegan()
        broadcast.interruptionEnded(allowed: true)
        XCTAssertEqual(broadcast.phase, .loading)
        stalled?.resume(returning: [1: 16])
        try await waitFor { broadcast.isPlaying }
        broadcast.player.pause()
        try await waitFor { !broadcast.isPlaying }
        let pausedItem = broadcast.player.currentItem
        broadcast.interruptionBegan()
        broadcast.interruptionEnded(allowed: true)
        XCTAssertTrue(broadcast.player.currentItem === pausedItem)
        XCTAssertEqual(broadcast.player.timeControlStatus, .paused)
    }

    func testSlowStartupRejoinsCurrentSlotBeforePlaying() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4"))
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        let sources = FixtureCatalog.items.prefix(2).map { ChannelFilm(film: $0, url: url) }
        var clockReads = 0
        let broadcast = ChannelPlayer(now: {
            // Cross a real programme boundary while AVKit is completing its initial seek.
            clockReads += 1
            return self.epoch.addingTimeInterval(clockReads < 3 ? 0.5 : duration + 2)
        }, resolve: { _, _ in [1: duration, 2: duration] })
        defer { broadcast.stop() }
        broadcast.player.isMuted = true
        let channel = TVChannel(name: "Test", source: .playlist, filmIDs: [1, 2], anchor: epoch)
        broadcast.tune(channel, sources: sources, cellular: false)
        try await waitFor { broadcast.isPlaying }
        XCTAssertEqual(broadcast.current?.id, 2)
        XCTAssertGreaterThan(broadcast.player.currentTime().seconds, 1.75)
    }

    func testActualAVPlayerSkipsBrokenItemAndCrossesBoundary() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4"))
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        let absent = url.deletingLastPathComponent().appending(path: "missing-test-clip.mp4")
        let sources = FixtureCatalog.items.prefix(3).map { ChannelFilm(film: $0, url: $0.id == 1 ? absent : url) }
        let broadcast = ChannelPlayer(resolve: { _, _ in [1: duration, 2: duration, 3: duration] })
        let player = broadcast.player
        player.isMuted = true
        defer { broadcast.stop() }
        let channel = TVChannel(name: "Test", source: .playlist, filmIDs: [1, 2, 3],
                                anchor: Date().addingTimeInterval(-(duration - 5)))
        broadcast.tune(channel, sources: sources, cellular: false)
        try await waitFor { broadcast.current?.id == 2 && broadcast.isPlaying }
        XCTAssertGreaterThan(player.currentTime().seconds, duration - 6)
        try await waitFor { broadcast.current?.id == 3 && broadcast.isPlaying }
        XCTAssertTrue(player === broadcast.player)
        XCTAssertFalse(broadcast.programme.contains { $0.id == 1 })
    }
}
