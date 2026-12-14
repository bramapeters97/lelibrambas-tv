import LeliBrambasCore
import XCTest
@testable import Premiere

@MainActor
final class CollectionsTests: XCTestCase {
    func testCollectionMembershipFollowsRefreshAndKeepsUnreleasedTitles() {
        let archive = Archive(directory: FamilySession.fixtureRoot.appending(path: UUID().uuidString))
        func film(_ id: Int, _ category: String, priority: Int = 0) -> MediaItem {
            MediaItem(id: id, title: "Test film", year: nil, description: "", category: category,
                      posterURL: "", priority: priority)
        }
        let groups = ["JEUGDFILMS", "VAKANTIEFILMS", "EVENTS", "OTHERS"]
        archive.items = groups.enumerated().map { film($0.offset, $0.element) }
        XCTAssertEqual(archive.sections.map(\.title), groups)
        // Simulate newly added categories with identical slugs and a coming-soon film.
        archive.items += [film(4, "Festival!"), film(5, "Festival"), film(6, "EVENTS", priority: -1)]
        XCTAssertEqual(archive.sections.count, 6)
        XCTAssertEqual(archive.sections.first { $0.title == "EVENTS" }?.items.map(\.id), [2, 6])
        XCTAssertEqual(archive.sections.flatMap(\.items).map(\.id).sorted(), Array(0...6))
        archive.items = [film(2, "Festival"), film(4, "Festival!")]
        XCTAssertEqual(archive.sections.count, 2)
        XCTAssertEqual(archive.sections.first { $0.title == "Festival" }?.items.map(\.id), [2])
        XCTAssertEqual(archive.sections.first { $0.title == "Festival!" }?.items.map(\.id), [4])
    }
}
