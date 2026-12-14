import LeliBrambasCore
import UIKit
import XCTest
@testable import Premiere

@MainActor
final class AdminTests: XCTestCase {
    private let sample = MediaItem(id: 55, title: "Green café", year: 2001, description: "Summer",
                                   category: "POSTCARDS", posterURL: "sample",
                                   streamURL: "https://example.test/green.mp4")

    func testFiveBundledScenesAndLocalSuggestions() throws {
        XCTAssertEqual(StudioScene.allCases.count, 5)
        var scenes = Set<Data>()
        for scene in StudioScene.allCases {
            let image = try XCTUnwrap(UIImage(named: scene.rawValue))
            XCTAssertEqual(image.size.width / image.size.height, 16 / 9, accuracy: 0.001)
            scenes.insert(try XCTUnwrap(image.jpegData(compressionQuality: 0.5)))
        }
        XCTAssertEqual(scenes.count, 5)
        XCTAssertEqual(StudioScene.suggest(keywords: ["WINTER"], description: "", variation: 0), .mountains)
        XCTAssertEqual(StudioScene.suggest(keywords: [], description: "A party at dusk", variation: 0), .garden)
        XCTAssertEqual(Set((0..<5).map { StudioScene.suggest(keywords: [], description: "", variation: $0) }).count, 5)
    }

    func testFilterDoesNotHideComingSoonOrUnavailableFilms() {
        let gated = MediaItem(id: 56, title: "Tomorrow", year: nil, description: "Rain",
                              category: "POSTCARDS", posterURL: "", priority: -1)
        let missing = MediaItem(id: 57, title: "Missing", year: nil, description: "",
                                category: "FILMS", posterURL: "")
        let films = [sample, gated, missing]
        XCTAssertEqual(StudioFilter().apply(to: films), films)
        XCTAssertEqual(StudioFilter(status: .upcoming).apply(to: films), [gated])
        XCTAssertEqual(StudioFilter(status: .unavailable).apply(to: films), [missing])
        XCTAssertEqual(StudioFilter(missingCover: true).apply(to: films), [gated, missing])
        XCTAssertEqual(StudioFilter(category: "POSTCARDS", term: "2001 CAFE").apply(to: films), [sample])
        XCTAssertEqual(StudioFilter(status: .published, category: "FILMS").apply(to: films), [])
    }

    func testDraftIsolationAndValidation() {
        var draft = StudioDraft(film: sample)
        XCTAssertNil(draft.issue)
        draft.title = "  "
        XCTAssertNotNil(draft.issue)
        draft.title = "New"
        draft.category = ""
        XCTAssertNotNil(draft.issue)
        draft.category = "New group"
        draft.year = "12"
        XCTAssertNotNil(draft.issue)
        draft.year = ""
        draft.status = .unavailable
        draft.description = "Only in the preview"
        XCTAssertNil(draft.issue)
        XCTAssertEqual(sample.title, "Green café")
        XCTAssertEqual(sample.year, 2001)
        XCTAssertEqual(sample.category, "POSTCARDS")
        XCTAssertEqual(sample.description, "Summer")
        XCTAssertEqual(StudioStatus(sample), .published)
    }

    func testEventRequiresCoverOriginalAndPlaybackEligibility() throws {
        var draft = StudioDraft()
        let date = Date(timeIntervalSinceReferenceDate: 750)
        XCTAssertNil(draft.event(source: sample, start: date))
        draft.cover = StudioCover(scene: .coast)
        let event = try XCTUnwrap(draft.event(source: sample, start: date))
        XCTAssertEqual(event.sourceID, sample.id)
        XCTAssertEqual(event.artwork, "StockCoast")
        XCTAssertLessThan(event.id, 0)
        let released = try XCTUnwrap(event.film(from: sample, at: date))
        XCTAssertNil(draft.event(source: released, start: date), "A demo must not reference another demo")
        let soon = MediaItem(id: 5, title: "Next", year: nil, description: "", category: "FILMS",
                             posterURL: "", streamURL: sample.streamURL, priority: -1)
        XCTAssertNil(draft.event(source: soon, start: date))
        draft.title = "\n"
        XCTAssertNil(draft.event(source: sample, start: date))
    }
}
