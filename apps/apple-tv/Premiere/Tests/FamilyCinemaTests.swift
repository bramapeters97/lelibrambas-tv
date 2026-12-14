import LeliBrambasCore
import SwiftUI
import XCTest
@testable import Premiere

@MainActor
final class FamilyCinemaTests: XCTestCase {
    let directory = FamilySession.fixtureRoot.appending(path: UUID().uuidString)

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    func testPreStudioAppearanceAndLegacyLibrary() throws {
        struct PreviouslySaved: Codable {
            var name = "Test Cinema"
            var theme = "plum"
            var typeface = "lora"
        }
        try FamilyFile<PreviouslySaved>(directory, "Appearance-v1.plist").write(PreviouslySaved())
        let old = FamilyStyle(directory: directory)
        XCTAssertEqual(old.displayName, "Test Cinema")
        XCTAssertNil(old.storageError)
        XCTAssertEqual(old.typeface, .lora)
        XCTAssertEqual(old.theme, .plum)
        XCTAssertTrue(old.options.intro)
        let legacy = #"{"favourites":[2],"history":[{"id":2,"seconds":14,"duration":46,"completed":false}],"recordsHistory":true,"autoResume":false,"privacyScreen":true,"useCellular":false}"#
        try Data(legacy.utf8).write(to: directory.appending(path: "Premiere/Library-v1.json"))
        let archive = Archive(directory: directory)
        archive.items = FixtureCatalog.items
        XCTAssertEqual(archive.favourites.map(\.id), [2])
        XCTAssertEqual(archive.resume(FixtureCatalog.items[1]), 14)
        XCTAssertFalse(archive.autoResume)
        XCTAssertTrue(archive.privacyScreen)
    }

    func testProtectedReadRecoveryAndNoClobbering() throws {
        let file = FamilyFile<[LocalProfile]>(directory, "Profiles-v1.plist")
        try file.write([LocalProfile(Arrival.profiles[0], admin: true)])
        let invalid = Data("Unreadable".utf8)
        try invalid.write(to: file.path)
        let locked = FamilySession(directory: directory)
        XCTAssertTrue(locked.profiles.isEmpty)
        XCTAssertThrowsError(try locked.save(LocalProfile(Arrival.profiles[1])))
        XCTAssertEqual(try Data(contentsOf: file.path), invalid)
        try file.write([LocalProfile(Arrival.profiles[0], admin: true)])
        let restored = locked.afterUnlock()
        XCTAssertTrue(restored.downloads === locked.downloads)
        XCTAssertEqual(restored.profiles.count, 1)
        let path = directory.appending(path: "Premiere/Library-v1.json")
        try invalid.write(to: path)
        let archive = Archive(directory: directory)
        archive.toggleFavourite(FixtureCatalog.items[0])
        XCTAssertNotNil(archive.storageError)
        XCTAssertEqual(try Data(contentsOf: path), invalid)
    }

    func testStableOwnerAndProtectedLastAdmin() throws {
        let session = FamilySession(directory: directory)
        XCTAssertEqual(session.profiles.map(\.admin), [true, false, false])
        let first = session.profiles[0].viewer
        let second = session.profiles[1].viewer
        XCTAssertThrowsError(try session.setAdmin(true, id: second.id))
        session.select(second)
        XCTAssertThrowsError(try session.setAdmin(true, id: second.id))
        session.switchProfile()
        session.select(first)
        XCTAssertThrowsError(try session.setAdmin(false, id: first.id))
        try session.setAdmin(true, id: second.id)
        try session.setAdmin(false, id: first.id)
        XCTAssertFalse(session.isAdmin)
        XCTAssertThrowsError(try session.setAdmin(true, id: first.id))
        let restored = FamilySession(directory: directory)
        XCTAssertEqual(restored.profiles.map(\.admin), [false, true, false])
        restored.select(first)
        XCTAssertFalse(restored.isAdmin)
    }

    func testFourthProfileIdentityAndSymbols() throws {
        let session = FamilySession(directory: directory)
        var profile = LocalProfile()
        profile.name = "Avery"
        profile.initials = "P3"
        XCTAssertThrowsError(try session.save(profile))
        profile.initials = "A"
        XCTAssertThrowsError(try session.save(profile))
        profile.initials = "Å東"
        profile.admin = true
        profile.display = .both
        profile.symbol = .plane
        try session.save(profile)
        session.select(profile.viewer)
        XCTAssertFalse(session.isAdmin)
        let film = FixtureCatalog.items[0]
        session.active?.catalogue.archive.toggleFavourite(film)
        session.switchProfile()
        profile.name = "Ana"
        profile.initials = "Aa"
        profile.symbol = .cake
        try session.save(profile)
        let relaunched = FamilySession(directory: directory)
        XCTAssertEqual(relaunched.profiles.count, 4)
        relaunched.select(profile.viewer)
        XCTAssertEqual(relaunched.current?.id, profile.id)
        XCTAssertEqual(relaunched.current?.symbol, .cake)
        XCTAssertTrue(try XCTUnwrap(relaunched.active).catalogue.archive.isFavourite(film))
        relaunched.switchProfile()
        relaunched.select(Arrival.profiles[0])
        XCTAssertFalse(try XCTUnwrap(relaunched.active).catalogue.archive.isFavourite(film))
        let engravings = GoldSymbol.allCases.filter { $0 != .ribbon }
        XCTAssertEqual(engravings.count, 10)
        XCTAssertTrue(engravings.allSatisfy { !$0.drawing.isEmpty })
    }

    func testShelvesAndFeatureFallback() throws {
        let archive = Archive(directory: directory)
        archive.items = FixtureCatalog.items
        var options = HomeOptions()
        options.order = ["Featured", "Featured", "category:OTHERS", "Gone"]
        options.hidden = ["My Favourites"]
        let keys = options.shelves(archive.sections)
        XCTAssertEqual(keys.prefix(2), ["Featured", "category:OTHERS"])
        XCTAssertEqual(Set(keys).count, HomeOptions.baseShelves.count + archive.sections.count)
        XCTAssertFalse(keys.contains("Gone"))
        options.feature = .daily
        let date = Date(timeIntervalSinceReferenceDate: 25)
        let pick = options.featured(in: archive, date: date)
        archive.items.reverse()
        XCTAssertEqual(options.featured(in: archive, date: date), pick)
        options.feature = .library
        options.filmID = 5
        XCTAssertEqual(options.featured(in: archive)?.id, 5)
        archive.items.removeAll { $0.id == 5 }
        XCTAssertEqual(options.featured(in: archive)?.id, archive.recent.first?.id)
        options.intro = false
        options.logo = .cake
        options.mark = .init(edge: .right, lower: true)
        let style = FamilyStyle(directory: directory)
        try style.apply(name: "Cinema", theme: .forest, typeface: .jakarta, header: nil, options: options)
        XCTAssertEqual(FamilyStyle(directory: directory).options, options)
        XCTAssertFalse(FamilySession(directory: directory).showsIntro)
    }

    func testAbsoluteReleaseAndReschedulingAcrossProfiles() async throws {
        final class Clock { var date = Date(timeIntervalSinceReferenceDate: 0) }
        let clock = Clock()
        let schedule = PremiereSchedule(directory: directory, clock: { clock.date })
        let downloads = Downloads(directory: directory)
        let archive = Archive(directory: directory)
        let catalogue = Catalogue(archive: archive) { FixtureCatalog.items }
        catalogue.connect(downloads, schedule: schedule)
        let projector = Projector()
        projector.archive = archive
        var first = FamilyEvent(sourceID: 1, title: "Test Event", year: 2003, category: "Sample",
                                description: "", artwork: "StockLake", start: clock.date.addingTimeInterval(30))
        let next = FamilyEvent(sourceID: 2, title: "Another", year: nil, category: "Sample",
                               description: "", artwork: "StockCoast", start: clock.date.addingTimeInterval(135))
        try schedule.save(next)
        try schedule.save(first)
        try schedule.toggle(first.id, viewer: "a", reminder: false)
        try schedule.toggle(first.id, viewer: "b", reminder: true)
        let persisted = try XCTUnwrap(PremiereSchedule(directory: directory).events.first)
        XCTAssertEqual(persisted.joined, ["a"])
        XCTAssertEqual(persisted.reminders, ["b"])
        await catalogue.refresh()
        XCTAssertEqual(catalogue.spotlight?.id, first.id)
        XCTAssertFalse(archive.items.contains { $0.id == first.id })
        let alias = try XCTUnwrap(first.film(from: FixtureCatalog.items[0], at: first.start))
        projector.start(alias, at: 0)
        XCTAssertNil(projector.presentation)
        XCTAssertTrue(archive.search("Test Event", category: nil, year: nil, playableOnly: false).isEmpty)
        XCTAssertNotNil(archive.playbackURL(for: FixtureCatalog.items[0]))
        first.start = first.start.addingTimeInterval(15)
        try schedule.save(first)
        clock.date = first.start.addingTimeInterval(-0.2)
        catalogue.synchronize()
        XCTAssertEqual(first.countdown(at: clock.date), "00:01")
        XCTAssertNil(archive.playbackURL(for: alias))
        clock.date = first.start
        catalogue.synchronize()
        XCTAssertEqual(first.countdown(at: clock.date), "00:00")
        XCTAssertNotNil(archive.playbackURL(for: alias))
        XCTAssertEqual(archive.items.count, FixtureCatalog.items.count + 1)
        XCTAssertEqual(catalogue.spotlight?.id, first.id)
        clock.date.addTimeInterval(61)
        catalogue.synchronize()
        XCTAssertEqual(catalogue.spotlight?.id, next.id)
        schedule.remove(next)
        catalogue.synchronize()
        XCTAssertNil(catalogue.spotlight)
        schedule.clear()
        catalogue.synchronize()
        XCTAssertNil(archive.playbackURL(for: alias))
        XCTAssertEqual(archive.items, FixtureCatalog.items)
    }
}
