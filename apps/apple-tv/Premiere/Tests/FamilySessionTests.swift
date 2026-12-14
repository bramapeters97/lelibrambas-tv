import XCTest
@testable import Premiere

@MainActor
final class FamilySessionTests: XCTestCase {
    private let directory = FamilySession.fixtureRoot.appending(path: UUID().uuidString)

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testFirstSelectionInheritsOldLibraryOnlyOnce() throws {
        let film = FixtureCatalog.items[0]
        let previous = Archive(directory: directory)
        previous.toggleFavourite(film)
        previous.record(film, seconds: 42, duration: 200, completed: false)
        previous.useCellular = true
        let session = FamilySession(directory: directory)
        XCTAssertTrue(session.showsIntro)
        session.select(Arrival.profiles[1])
        let first = try XCTUnwrap(session.active?.catalogue.archive)
        XCTAssertTrue(first.isFavourite(film))
        XCTAssertEqual(first.resume(film), 42)
        XCTAssertTrue(first.useCellular)
        session.switchProfile()
        XCTAssertNil(session.active)
        XCTAssertFalse(session.showsIntro)
        for index in [0, 2] {
            session.select(Arrival.profiles[index])
            let other = try XCTUnwrap(session.active?.catalogue.archive)
            XCTAssertFalse(other.isFavourite(film))
            XCTAssertEqual(other.resume(film), 0)
            XCTAssertFalse(other.useCellular)
            session.switchProfile()
        }
        let relaunched = FamilySession(directory: directory)
        relaunched.select(Arrival.profiles[1])
        XCTAssertEqual(relaunched.active?.catalogue.archive.resume(film), 42)
    }

    func testMigrationConflictPreservesBothLibraries() throws {
        let session = FamilySession(directory: directory)
        session.select(Arrival.profiles[0])
        let existing = try XCTUnwrap(session.active?.catalogue.archive)
        existing.recordsHistory = false
        session.switchProfile()
        Archive(directory: directory).useCellular = true
        session.select(Arrival.profiles[0])
        XCTAssertNil(session.active)
        XCTAssertNotNil(session.error)
        XCTAssertTrue(Archive(directory: directory).useCellular)
        XCTAssertFalse(existing.recordsHistory)
    }
}
