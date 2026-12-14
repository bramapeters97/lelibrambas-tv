import Foundation
import XCTest
import LeliBrambasCore
@testable import Premiere

@MainActor
final class SessionTests: XCTestCase {
    private actor Source {
        var count = 0
        func next() throws -> [MediaItem] {
            count += 1
            switch count {
            case 1: throw URLError(.notConnectedToInternet)
            case 2: return FixtureCatalog.items
            case 3: throw URLError(.timedOut)
            default: throw MoviesAPIError.unsuccessfulStatus(403)
            }
        }
    }

    func testRecoveryThenTransientFailureAndAccessRevocation() async {
        let source = Source()
        let store = Archive(directory: FamilySession.fixtureRoot.appending(path: UUID().uuidString))
        let catalogue = Catalogue(archive: store) { try await source.next() }
        await catalogue.refresh()
        guard case .failed = catalogue.phase else { return XCTFail() }
        await catalogue.refresh()
        XCTAssertEqual(catalogue.phase, .ready)
        XCTAssertEqual(store.items.count, FixtureCatalog.items.count)
        await catalogue.refresh()
        guard case .failed = catalogue.phase else { return XCTFail() }
        XCTAssertFalse(store.items.isEmpty)
        await catalogue.refresh()
        XCTAssertTrue(store.items.isEmpty)
    }

    func testEmptyResponseHasDedicatedState() async {
        let archive = Archive(directory: FamilySession.fixtureRoot.appending(path: UUID().uuidString))
        let catalogue = Catalogue(archive: archive) { throw MoviesAPIError.emptyCatalogue }
        await catalogue.refresh()
        XCTAssertEqual(catalogue.phase, .empty)
    }
}
