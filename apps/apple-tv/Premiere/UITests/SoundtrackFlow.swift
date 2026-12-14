import XCTest

/// Run against the same isolated catalogue on phones and iPads. Only the
/// fixture directory is reset, so subsequent launches exercise persistence.
@MainActor
final class SoundtrackFlow: XCTestCase {
    private let app = XCUIApplication()
    private let product = "MyPremierePlus"
    private let defaultScore = "Golden Hour"
    private let newScore = "The Grand Premiere"

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(reset: Bool, arrival: Bool = true) {
        app.launchArguments = ["--ui-testing", "--scenic-fixtures", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        if reset { app.launchArguments.append("--reset-fixtures") }
        if arrival { app.launchArguments.append("--test-arrival") }
        app.launch()
    }

    private func find(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @discardableResult
    private func wait(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = find(id)
        XCTAssertTrue(element.exists || element.waitForExistence(timeout: 15), "Missing \(id)", file: file, line: line)
        return element
    }

    private func reveal(_ id: String, towardTop: Bool = false) -> XCUIElement {
        reveal(find(id), towardTop: towardTop)
    }

    @discardableResult
    private func reveal(_ row: XCUIElement, towardTop: Bool = false) -> XCUIElement {
        for _ in 0..<6 {
            if row.exists && row.isHittable { return row }
            // In landscape an application-wide swipe can begin in a
            // system gesture area. Drag inside the sheet's visible content.
            if app.frame.width > app.frame.height {
                let top = app.coordinate(withNormalizedOffset: .init(dx: 0.49, dy: 0.26))
                let bottom = app.coordinate(withNormalizedOffset: .init(dx: 0.49, dy: 0.79))
                (towardTop ? top : bottom).press(forDuration: 0.08,
                    thenDragTo: towardTop ? bottom : top, withVelocity: .fast, thenHoldForDuration: 0)
            } else if towardTop { app.swipeDown() } else { app.swipeUp() }
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(row.exists && row.isHittable, "Could not reach \(row)")
        return row
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.lifetime = .keepAlways
        shot.name = name
        add(shot)
    }

    private func rotate(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(app.frame.width > app.frame.height, orientation.isLandscape)
    }

    private func selectViewer() {
        // Rotation can temporarily expose a second copy of the label in the
        // scene snapshot. Wait for the live, interactive profile control.
        let viewer = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "profile-", "Alex & Sky")
        ).firstMatch
        XCTAssertTrue(viewer.wait(for: \.isHittable, toEqual: true, timeout: 15))
        viewer.tap()
        wait("hero-play")
    }

    private func openTheme() {
        XCTAssertEqual(wait("customization-heading").label, "Customization")
        XCTAssertFalse(find("appearance-settings").exists)
        wait("appearance-preview")
        app.segmentedControls.buttons["Theme"].firstMatch.tap()
        wait("appearance-theme-plum")
    }

    private func showScores(_ title: String) {
        let button = reveal("appearance-soundtrack")
        XCTAssertEqual(button.value as? String, title)
        button.tap()
        wait("soundtrack-done")
    }

    private func choose(_ key: String) {
        let row = reveal("choose-" + key)
        row.tap()
        XCTAssertTrue(row.wait(for: \.isSelected, toEqual: true, timeout: 3))
        wait("soundtrack-done").tap()
    }

    private func skip(_ expected: String) {
        XCTAssertEqual(wait("intro-screen").value as? String, expected)
        wait("intro-skip").tap()
        XCTAssertTrue(find("intro-screen").waitForNonExistence(timeout: 5))
    }

    func testBrandingInPortraitAndLandscape() {
        launch(reset: true)
        wait("intro-loader")
        capture("90-RibbonIntro")
        XCTAssertEqual(wait("intro-title").label, product)
        wait("profile-selector")
        Thread.sleep(forTimeInterval: 0.6)
        capture("91-RibbonProfiles")
        rotate(.landscapeLeft)
        capture("92-RibbonProfilesWide")
        rotate(.portrait)
        selectViewer()
        XCTAssertEqual(wait("family-wordmark").label, product)
        capture("93-RibbonHome")
        XCTAssertEqual(wait("settings").label, "Settings")
        wait("settings").tap()
        XCTAssertEqual(wait("customization-heading").label, "Customization")
        wait("appearance-name")
        if app.frame.width >= 700 {
            Thread.sleep(forTimeInterval: 0.5)
            capture("89-TabletCustomization")
        }
        let about = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "About this archive")).firstMatch
        reveal(about)
        Thread.sleep(forTimeInterval: 0.45)
        capture("94-RibbonSettings")
        rotate(.landscapeLeft)
        reveal(about)
        capture("95-RibbonSettingsWide")
        rotate(.portrait)
        reveal(about).tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[product].firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.45)
        capture("96-RibbonAbout")
        app.terminate()
        launch(reset: false)
        rotate(.landscapeLeft)
        wait("intro-loader")
        capture("97-RibbonIntroWide")
    }

    func testAuditionDraftIntroSaveCancelAndReset() {
        launch(reset: true, arrival: false)
        XCTAssertEqual(wait("settings").label, "Settings")
        wait("settings").tap()
        openTheme()
        showScores(defaultScore)
        let first = reveal("audition-golden-hour")
        let second = reveal("audition-grand-premiere")
        capture("98-Soundtrack")
        let initialLabel = first.label
        first.tap()
        XCTAssertTrue(first.label.localizedCaseInsensitiveContains("stop"))
        first.tap()
        XCTAssertEqual(first.label, initialLabel)
        // Change scores while the first recording is still playing.
        first.tap()
        second.tap()
        XCTAssertEqual(first.label, initialLabel)
        XCTAssertTrue(second.label.localizedCaseInsensitiveContains("stop"))
        second.tap()
        rotate(.landscapeLeft)
        wait("soundtrack-done")
        capture("99-SoundtrackWide")
        rotate(.portrait)
        choose("grand-premiere")
        XCTAssertEqual(wait("appearance-soundtrack").value as? String, newScore)
        reveal("appearance-intro", towardTop: true).tap()
        skip(newScore)
        wait("appearance-save").tap()
        wait("done").tap()
        wait("hero-play")

        app.terminate()
        launch(reset: false)
        skip(newScore)
        selectViewer()
        XCTAssertEqual(wait("settings").label, "Settings")
        wait("settings").tap()
        openTheme()
        showScores(newScore)
        XCTAssertTrue(reveal("choose-grand-premiere").isSelected)
        choose("golden-hour")
        XCTAssertEqual(wait("appearance-soundtrack").value as? String, defaultScore)
        wait("appearance-cancel").tap()

        wait("done")
        XCTAssertEqual(reveal("appearance-soundtrack").value as? String, newScore)
        reveal("appearance-reset").tap()
        XCTAssertEqual(reveal("appearance-soundtrack", towardTop: true).value as? String, defaultScore)
        wait("appearance-save").tap()
        wait("done").tap()
        wait("hero-play")
        app.terminate()
        launch(reset: false)
        skip(defaultScore)
    }
}
