import XCTest

@MainActor
final class PremiereFlow: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ flags: String...) {
        app.launchArguments = ["--ui-testing", "--scenic-fixtures", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"] + flags
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func wait(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(id).exists || element(id).waitForExistence(timeout: 15), "Missing \(id)", file: file, line: line)
    }

    private func tap(_ id: String) {
        wait(id)
        element(id).tap()
    }

    private func tapScrollableRow(_ id: String) {
        let row = element(id)
        for _ in 0..<5 {
            if row.exists && row.isHittable { break }
            app.swipeUp()
        }
        tap(id)
    }

    private func chooseViewer(_ name: String) {
        let viewer = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(viewer.waitForExistence(timeout: 15), "Missing fixture viewer \(name)")
        viewer.tap()
        wait("hero-play")
    }

    private func tab(_ label: String) {
        let button = app.tabBars.buttons[label].firstMatch
        XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 6))
        button.tap()
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        add(attachment)
    }

    func testDetailsRotationPreservesControls() async throws {
        launch("--reset-fixtures")
        wait("hero-play")
        tab("Search")
        let query = app.searchFields.firstMatch
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap()
        query.typeText("summer")
        tap("film-search-2")
        wait("detail-play")
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait, .landscapeRight, .portrait] {
            let start = ContinuousClock.now
            XCUIDevice.shared.orientation = orientation
            try await Task.sleep(for: .milliseconds(700))
            XCTAssertEqual(app.frame.width > app.frame.height, orientation.isLandscape)
            XCTAssertTrue(element("detail-play").isHittable)
            XCTAssertLessThan(start.duration(to: .now), .seconds(8))
        }
    }

    func testBrowseAndPersist() async throws {
        launch("--reset-fixtures", "--seed-library")
        wait("hero-play")
        capture("01-Home")
        tap("film-info-1")
        wait("detail-play")
        capture("02-Details")
        tap("detail-favourite")
        app.terminate()
        launch()
        wait("hero-play")
        tab("Library")
        wait("film-favourites-1")
        capture("03-Library")
        tap("page-History")
        wait("film-history-6")
        try await Task.sleep(for: .milliseconds(650))
        capture("04-History")
        tap("library-settings")
        wait("customization-heading")
        try await Task.sleep(for: .milliseconds(650))
        capture("05-Settings")
        tapScrollableRow("clear-history")
        app.alerts.buttons["Clear"].tap()
        tap("done")
        XCTAssertTrue(app.staticTexts["No viewing history"].waitForExistence(timeout: 4))
        tab("Search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("summer")
        wait("film-search-2")
        XCTAssertFalse(element("film-search-1").exists)
        capture("06-Search")
        tap("film-search-2")
        wait("detail-play")
        let rotation = ContinuousClock.now
        XCUIDevice.shared.orientation = .landscapeLeft
        try await Task.sleep(for: .seconds(1))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(element("detail-play").isHittable)
        XCTAssertLessThan(rotation.duration(to: .now), .seconds(8), "Movie details stalled during rotation")
        capture("07-Landscape")
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.press(.home)
        app.activate()
        wait("detail-play")
    }

    func testVideoFinishesAndReturns() {
        launch("--reset-fixtures")
        tap("hero-play")
        wait("player-screen")
        element("player-screen").coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.42)).tap()
        capture("08-Playback")
        XCTAssertTrue(element("player-screen").waitForNonExistence(timeout: 26))
        XCTAssertTrue(element("hero-play").wait(for: \.isHittable, toEqual: true, timeout: 5))
        // Verify the completed entry is on disk, independent of the modal animation.
        app.terminate()
        launch()
        wait("hero-play")
        tab("Library")
        tap("page-History")
        wait("film-history-1")
    }

    func testPlaybackBackgroundAndRestore() {
        launch("--reset-fixtures")
        tap("hero-play")
        wait("player-screen")
        let pip = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'picture in picture'")).firstMatch
        if pip.exists && pip.isHittable { pip.tap() }
        XCUIDevice.shared.press(.home)
        app.activate()
        wait("player-screen")
        Thread.sleep(forTimeInterval: 0.6)
        capture("30-ReturnToPlayer")
    }

    func testPlaybackFailureAndExit() {
        launch("--reset-fixtures", "--missing-clip")
        tap("hero-play")
        wait("player-retry")
        Thread.sleep(forTimeInterval: 0.6)
        capture("16-PlaybackError")
        tap("player-retry")
        wait("player-retry")
        tap("player-close")
        XCTAssertTrue(element("hero-play").wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    func testShelfAndFilters() {
        launch("--reset-fixtures", "--seed-library")
        tap("shelf-continue")
        wait("film-all-continue-6")
        capture("12-Continue")
        tap("film-all-continue-6")
        wait("detail-play")
        XCTAssertTrue(element("detail-play").label.contains("Resume"))
        Thread.sleep(forTimeInterval: 0.65)
        capture("13-Resume")
        tab("Search")
        tap("year-filter")
        let year = app.buttons["2004"].firstMatch
        XCTAssertTrue(year.waitForExistence(timeout: 5))
        year.tap()
        wait("film-search-2")
        XCTAssertFalse(element("film-search-1").exists)
        tap("playable-filter")
        wait("film-search-2")
        capture("14-Filters")
    }

    func testRetryAndEmpty() {
        launch("--reset-fixtures", "--fail-once", "--slow-retry")
        wait("retry-catalogue")
        capture("09-Error")
        tap("retry-catalogue")
        wait("catalogue-loading")
        capture("15-Loading")
        wait("hero-play")
        app.terminate()
        launch("--empty")
        wait("retry-catalogue")
        capture("10-Empty")
    }

    func testLargeText() {
        launch("--reset-fixtures", "--seed-library", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        wait("hero-play")
        capture("11-LargeText")
    }

    func testArrivalAndProfileIsolation() {
        launch("--test-arrival", "--reset-fixtures")
        // The spinner appears after the title reveal. Let the intro finish naturally.
        wait("intro-loader")
        capture("17-Intro")
        wait("profile-selector")
        Thread.sleep(forTimeInterval: 0.75)
        capture("18-Profiles")
        chooseViewer("Alex & Sky")
        tap("hero-favourite")
        tab("Library")
        wait("film-favourites-1")

        tap("library-settings")
        tapScrollableRow("switch-profile")
        chooseViewer("Jo & Rowan")
        XCTAssertFalse(element("admin-open").exists)
        tab("Library")
        XCTAssertTrue(app.staticTexts["No favourites yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("film-favourites-1").exists)

        app.terminate()
        launch("--test-arrival")
        chooseViewer("Alex & Sky")
        tab("Library")
        wait("film-favourites-1")
    }

    func testCollectionToFilm() {
        launch("--reset-fixtures")
        wait("hero-play")
        tab("Collections")
        wait("collection-jeugdfilms")
        wait("collection-vakantiefilms")
        capture("19-Collections")
        tap("collection-jeugdfilms")
        wait("film-collection-jeugdfilms-1")
        wait("film-collection-jeugdfilms-6")
        XCTAssertFalse(element("film-collection-jeugdfilms-2").exists)
        capture("20-CollectionFilms")
        tap("film-collection-jeugdfilms-6")
        wait("detail-play")
        XCTAssertEqual(element("details-title").label, "First Day of Spring")
    }

    func testAppearancePersists() {
        launch("--test-arrival", "--reset-fixtures")
        chooseViewer("Alex & Sky")
        tap("settings")
        wait("customization-heading")
        XCTAssertTrue(app.navigationBars["Settings"].exists)
        XCTAssertFalse(app.buttons["Family appearance"].exists)
        wait("appearance-name")
        Thread.sleep(forTimeInterval: 0.65)
        capture("23-Identity")
        app.buttons["Theme"].firstMatch.tap()
        tap("appearance-theme-plum")
        Thread.sleep(forTimeInterval: 0.4)
        capture("31-Theme")
        tapScrollableRow("appearance-font")
        tapScrollableRow("appearance-font-lora")
        app.buttons["Identity"].firstMatch.tap()
        tap("appearance-clear-name")
        let name = "Silver Cove"
        let field = app.textFields["appearance-name"]
        field.tap()
        field.typeText(name + "\n")
        let preview = "Header preview, \(name), Plum, Lora"
        XCTAssertTrue(element("appearance-preview").wait(for: \.label, toEqual: preview, timeout: 5))
        capture("21-Appearance")
        app.segmentedControls.buttons["Home"].firstMatch.tap()
        wait("feature-Daily pick")
        capture("24-Feature")
        tap("feature-Choose from library")
        wait("pick-2")
        Thread.sleep(forTimeInterval: 0.55)
        capture("25-FilmPicker")
        tap("pick-2")
        tapScrollableRow("appearance-shelves")
        wait("shelves-done")
        capture("26-Shelves")
        tap("shelves-done")
        if !element("appearance-intro").isHittable { app.swipeDown() }
        tap("appearance-intro")
        wait("intro-loader")
        capture("27-IntroPreview")
        tap("intro-skip")
        tap("appearance-save")
        tap("done")
        wait("hero-play")
        XCTAssertTrue(element("family-wordmark").wait(for: \.label, toEqual: name, timeout: 6))
        capture("22-CustomHome")

        app.terminate()
        launch("--test-arrival")
        chooseViewer("Alex & Sky")
        XCTAssertEqual(element("family-wordmark").label, name)
        wait("film-info-2")
        tap("settings")
        wait("customization-heading")
        wait("appearance-preview")
        XCTAssertEqual(element("appearance-preview").label, preview)
        app.buttons["Theme"].firstMatch.tap()
        wait("appearance-theme-plum")
        XCTAssertTrue(element("appearance-theme-plum").isSelected)
        tapScrollableRow("appearance-font")
        wait("appearance-font-lora")
        XCTAssertTrue(element("appearance-font-lora").isSelected)
    }

    func testCreateEditAndRelaunchFourthProfile() {
        launch("--reset-fixtures", "--test-arrival")
        wait("profile-add")
        tap("profile-add")
        let name = app.textFields["profile-name"]
        let initials = app.textFields["profile-initials"]
        name.tap()
        name.typeText("Mira")
        initials.tap()
        initials.typeText("MJ\n")
        app.segmentedControls.buttons["Both"].firstMatch.tap()
        tapScrollableRow("symbol-Palm tree")
        capture("28-ProfileEditor")
        tap("profile-save")
        tap("profile-edit")
        let fourth = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Mira")).firstMatch
        if !fourth.isHittable { app.swipeUp() }
        XCTAssertTrue(fourth.waitForExistence(timeout: 5))
        fourth.tap()
        initials.tap()
        initials.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "MS\n")
        tapScrollableRow("symbol-Birthday cake")
        tap("profile-save")
        chooseViewer("Mira")
        XCTAssertFalse(element("admin-open").exists)
        tap("hero-favourite")
        app.terminate()
        launch("--test-arrival")
        wait("profile-selector")
        app.swipeUp()
        capture("29-FourProfiles")
        chooseViewer("Mira")
        tab("Library")
        wait("film-favourites-1")
        tap("library-settings")
        tap("switch-profile")
        chooseViewer("Alex & Sky")
        wait("admin-open")
        tab("Library")
        XCTAssertTrue(app.staticTexts["No favourites yet"].waitForExistence(timeout: 5))
    }
}
