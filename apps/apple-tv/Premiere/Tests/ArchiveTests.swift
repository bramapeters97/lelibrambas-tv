import LeliBrambasCore
import XCTest
@testable import Premiere

@MainActor
final class ArchiveTests: XCTestCase {
    private let directory = FamilySession.fixtureRoot.appending(path: UUID().uuidString)

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private func movie(_ id: Int, title: String = "A summer", year: Int? = 2026,
                       category: String = "EVENTS", added: String? = nil, featured: Bool = false,
                       available: Bool = true, priority: Int = 0,
                       source: String? = "https://media.example.test/film.m3u8") -> MediaItem {
        MediaItem(id: id, title: title, year: year, description: "At the marché",
                  category: category, posterURL: "https://example.test/cover.jpg",
                  streamURL: source, createdAt: added, featured: featured, available: available, priority: priority)
    }

    func testPriorityAndSections() {
        let archive = Archive(directory: directory)
        archive.items = [movie(8, featured: true), movie(4, featured: true, priority: 2), movie(3),
                         movie(1, priority: -1), movie(5, category: "OTHERS")]
        XCTAssertEqual(archive.sections.first?.items.map(\.id), [4, 8, 3, 1])
        XCTAssertEqual(archive.featured.map(\.id), [4, 8])
        XCTAssertEqual(archive.related(to: movie(8)).map(\.id), [4, 3, 1])
        archive.items = [movie(1, priority: -1), movie(2)]
        XCTAssertEqual(archive.featured.map(\.id), [2])
    }

    func testRecentUsesAddedDateInsteadOfMovieYear() {
        let archive = Archive(directory: directory)
        archive.items = [
            movie(1, year: 2020, added: "2025-01-02T03:04:05.001Z"),
            movie(2, year: 2024, added: "2025-01-02 03:04:05"),
            movie(3, year: 2026, added: "2025-01-02T06:04:05+04:00"),
            movie(4, added: "2025-01-03", priority: -1),
            movie(5, added: "broken"), movie(6, added: "2025-01-02")
        ]
        XCTAssertEqual(archive.recent.map(\.id), [1, 2, 3, 6, 5])
    }

    func testSearchCombinesMetadataTokensAndFilters() {
        let archive = Archive(directory: directory)
        archive.items = [movie(1, title: "Lumière", year: 2020), movie(2, title: "Lumière", priority: -1),
                         movie(3, title: "Lumière", category: "OTHERS"), movie(4, year: nil, available: false)]
        XCTAssertEqual(archive.search("  MARCHE  lumiere   events  2020", category: nil, year: nil,
                                      playableOnly: false).map(\.id), [1])
        XCTAssertEqual(archive.search("LUMIÈRE", category: "EVENTS", year: 2026, playableOnly: false).map(\.id), [2])
        XCTAssertEqual(archive.search("", category: nil, year: nil, playableOnly: true).map(\.id), [1, 3])
        XCTAssertEqual(archive.search("", category: nil, year: nil, playableOnly: false).map(\.id), [1, 3, 4, 2])
        archive.items = []
        XCTAssertTrue(archive.search("Lumière", category: nil, year: nil, playableOnly: false).isEmpty)
    }

    func testPlayabilityAndNativeManifestConversion() {
        let host = ["fixture", "cloudflarestream", "com"].joined(separator: ".")
        for scheme in ["https", "http"] {
            for suffix in ["watch", "iframe"] {
                let source = "\(scheme)://\(host)/artificial/\(suffix)?autoplay=1"
                XCTAssertEqual(movie(1, source: source).playURL?.absoluteString,
                               "https://\(host)/artificial/manifest/video.m3u8")
            }
        }
        let direct = "https://media.example.test/film.mp4?sample=1"
        XCTAssertEqual(movie(2, source: direct).playURL?.absoluteString, direct)
        XCTAssertNil(movie(3, available: false).playURL)
        XCTAssertNil(movie(4, priority: -1).playURL)
        for source in [nil, "http://example.test/film.mp4", "https:///film.m3u8",
                       "https://user@example.test/film.mp4", "file:///example.mp4",
                       "https://example.test/id/watch", "https://example.test/film.mov"] {
            XCTAssertNil(movie(5, source: source).playURL)
        }
    }

    func testRelaunchResolvesCurrentMetadataWithoutPersistingMedia() throws {
        let film = movie(11, title: "Synthetic only")
        let archive = Archive(directory: directory)
        XCTAssertNil(archive.storageError)
        archive.items = [film]
        archive.toggleFavourite(film)
        archive.record(film, seconds: 15, duration: 60, completed: false)
        XCTAssertNil(archive.storageError)
        let data = try Data(contentsOf: directory.appending(path: "Premiere/Library-v1.json"))
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains(film.title))
        XCTAssertFalse(text.contains("https"))
        XCTAssertFalse(text.contains(film.category))
        let restored = Archive(directory: directory)
        XCTAssertTrue(restored.favourites.isEmpty)
        let updated = movie(11, title: "Updated title")
        restored.items = [updated]
        XCTAssertEqual(restored.favourites, [updated])
        XCTAssertEqual(restored.history, [updated])
        XCTAssertEqual(restored.continuing, [updated])
        XCTAssertEqual(restored.resume(updated), 15)
        XCTAssertEqual(restored.fraction(updated), 0.25)
        restored.items = [movie(11, priority: -1)]
        XCTAssertTrue(restored.continuing.isEmpty)
        restored.toggleFavourite(updated)
        XCTAssertFalse(Archive(directory: directory).isFavourite(film))
    }

    func testProgressCompletionAndInvalidSamples() {
        let archive = Archive(directory: directory)
        let film = movie(10)
        archive.items = [film]
        for sample in [-1, 0, Double.nan, Double.infinity] {
            archive.record(film, seconds: sample, duration: 90, completed: false)
        }
        XCTAssertTrue(archive.history.isEmpty)
        archive.record(film, seconds: 4.99, duration: nil, completed: false)
        XCTAssertEqual(archive.resume(film), 0)
        archive.record(film, seconds: 5, duration: .nan, completed: false)
        XCTAssertEqual(archive.resume(film), 5)
        XCTAssertEqual(archive.fraction(film), 0)
        archive.record(film, seconds: 93, duration: 100, completed: false)
        XCTAssertEqual(archive.resume(film), 93)
        archive.record(film, seconds: 94, duration: nil, completed: false)
        XCTAssertEqual(archive.resume(film), 0)
        XCTAssertEqual(archive.fraction(film), 1)
        XCTAssertTrue(archive.continuing.isEmpty)
        archive.record(film, seconds: 22, duration: 80, completed: true)
        XCTAssertEqual(archive.resume(film), 0)
        archive.record(film, seconds: 10, duration: 80, completed: false)
        XCTAssertEqual(archive.resume(film), 10)
        XCTAssertEqual(archive.history, [film])
    }

    func testPrivacySettingsAndClearingSurviveRelaunch() {
        let first = movie(10)
        let second = movie(11)
        let archive = Archive(directory: directory)
        archive.items = [first, second]
        archive.toggleFavourite(first)
        for film in [first, second, first] {
            archive.record(film, seconds: 10, duration: 60, completed: false)
        }
        XCTAssertEqual(archive.history, [first, second])
        archive.forget(second)
        archive.recordsHistory = false
        archive.record(second, seconds: 15, duration: 60, completed: false)
        archive.autoResume = false
        archive.privacyScreen = false
        archive.useCellular = true
        let restored = Archive(directory: directory)
        restored.items = [first, second]
        XCTAssertEqual(restored.history, [first])
        XCTAssertFalse(restored.recordsHistory)
        XCTAssertFalse(restored.autoResume)
        XCTAssertFalse(restored.privacyScreen)
        XCTAssertTrue(restored.useCellular)
        restored.clearHistory()
        XCTAssertTrue(restored.isFavourite(first))
        restored.clearFavourites()
        let cleared = Archive(directory: directory)
        cleared.items = [first, second]
        XCTAssertTrue(cleared.favourites.isEmpty)
        XCTAssertTrue(cleared.history.isEmpty)
        XCTAssertEqual(cleared.resume(first), 0)
    }

    func testRecommendationsReflectLocalAffinityAndAvoidDuplicates() {
        let archive = Archive(directory: directory)
        let watched = movie(1, category: "OTHERS")
        let favourite = movie(2, category: "HOLIDAYS")
        archive.items = [movie(3), watched, favourite, movie(4, category: "OTHERS"),
                         movie(5, category: "HOLIDAYS"), movie(6, available: false), movie(7, priority: -1)]
        XCTAssertEqual(archive.recommendations.map(\.id), [3, 1, 2, 4, 5])
        archive.record(watched, seconds: 10, duration: 60, completed: false)
        XCTAssertEqual(archive.recommendations.map(\.id), [4, 3, 2, 5])
        archive.toggleFavourite(favourite)
        XCTAssertEqual(archive.recommendations.map(\.id), [5, 4, 3])
        archive.clearHistory()
        XCTAssertEqual(archive.recommendations.map(\.id), [5, 3, 1, 4])
    }

    func testFailedWriteIsVisibleAndNextChangeRetries() throws {
        try Data().write(to: directory)
        let archive = Archive(directory: directory)
        let film = movie(1)
        archive.toggleFavourite(film)
        XCTAssertNotNil(archive.storageError)
        try FileManager.default.removeItem(at: directory)
        archive.useCellular = true
        XCTAssertNil(archive.storageError)
        XCTAssertTrue(Archive(directory: directory).isFavourite(film))
    }

    func testSharedAPIRefreshHonoursEditorialFlagsAndKeepsLocalState() async throws {
        let endpoint = try XCTUnwrap(URL(string: "https://example.test/api/movies"))
        let transport = SyntheticFeed()
        let archive = Archive(directory: directory)
        let loader = MoviesAPICatalogLoader(endpoint: endpoint, transport: transport, includesEditorialMetadata: true)

        archive.items = try await loader.loadCatalog()
        let film = try XCTUnwrap(archive.featured.first)
        XCTAssertEqual(film.id, 12)
        XCTAssertEqual(film.backdropURL, "https://example.test/wide.jpg")
        XCTAssertNotNil(film.playURL)
        archive.toggleFavourite(film)
        archive.record(film, seconds: 15, duration: nil, completed: false)
        XCTAssertEqual(archive.fraction(film), 0.25)

        archive.items = try await loader.loadCatalog()
        XCTAssertNil(archive.favourites.first?.playURL)
        XCTAssertTrue(archive.continuing.isEmpty)
        XCTAssertEqual(archive.history.map(\.id), [12])
    }
}

/// Same film on two loads. Its ID changes from a numeric string to an integer,
/// and an editorial change revokes playback while leaving details browsable.
private actor SyntheticFeed: MoviesAPITransport {
    private var initial = true

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200,
                                                   httpVersion: nil, headerFields: nil))
        let json = """
        [{"id":\(initial ? #""12""# : "12"),"title":"Synthetic short","year":null,
          "description":"Sample","category":"OTHERS","poster_url":"https://example.test/poster.jpg",
          "backdrop_url":"https://example.test/wide.jpg","stream_video_id":"https://example.test/a.mp4",
          "created_at":"2026-01-02","duration_seconds":60,"featured":1,"available":\(initial ? 1 : 0)}]
        """
        initial = false
        return (Data(json.utf8), response)
    }
}
