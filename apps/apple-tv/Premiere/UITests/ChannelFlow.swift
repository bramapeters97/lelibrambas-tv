import XCTest

/// Exercise the real inline AVKit transport. No source overrides outside the
/// dedicated synthetic suite, no live archive content in attachments.
@MainActor
final class ChannelFlow: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func tab(_ name: String) {
        let button = app.tabBars.buttons[name].firstMatch
        XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 10))
        button.tap()
    }

    private func launch(reset: Bool) {
        app.launchArguments = ["--ui-testing", "--scenic-fixtures", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        if reset { app.launchArguments.append("--reset-fixtures") }
        app.launch()
        tab("TV")
        checkLive()
    }

    @discardableResult
    private func element(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let view = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(view.exists || view.waitForExistence(timeout: 10), "Expected \(identifier)", file: file, line: line)
        return view
    }

    private func checkLive() {
        let live = element("tv-live")
        XCTAssertTrue(live.label == "Live" || live.wait(for: \.label, toEqual: "Live", timeout: 8))
        XCTAssertFalse(element("tv-current").label.isEmpty)
    }

    private func capture(_ name: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testChannelHoppingAndAutomaticBoundary() async throws {
        launch(reset: true)
        let family = element("tv-channels").label
        capture("50-FamilyTV")
        XCTContext.runActivity(named: "Start channel change") { _ in }
        try await Task.sleep(for: .seconds(1))
        XCTContext.runActivity(named: "Switching channels") { _ in
            element("tv-next").tap()
            let first = element("tv-channels").label
            XCTAssertNotEqual(first, family)
            element("tv-next").tap()
            checkLive()
            let second = element("tv-channels").label
            XCTAssertNotEqual(second, first)
            XCTAssertNotEqual(second, family)
            capture("51-CollectionTV")
            element("tv-previous").tap()
            XCTAssertEqual(element("tv-channels").label, first)
            checkLive()
        }
        XCTContext.runActivity(named: "End channel change") { _ in
            element("tv-previous").tap()
            XCTAssertEqual(element("tv-channels").label, family)
            checkLive()
        }

        let film = element("tv-current")
        let initialTitle = film.label
        let changed = NSPredicate(format: "label != %@ AND label != ''", initialTitle)
        let advanced = XCTNSPredicateExpectation(predicate: changed, object: film)
        await fulfillment(of: [advanced], timeout: 24)
        checkLive()
        XCTAssertNotEqual(element("tv-current").label, initialTitle)
        XCTAssertEqual(element("tv-channels").label, family)
        capture("52-NextFilm")

        XCUIDevice.shared.orientation = .landscapeLeft
        try await Task.sleep(for: .seconds(1))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        capture("53-ImmersiveTV")
        XCUIDevice.shared.orientation = .portrait
        checkLive()
        tab("Home")
        tab("TV")
        checkLive()
        XCTAssertEqual(element("tv-channels").label, family)
        element("tv-live").tap()
        checkLive()
    }

    func testCreatePlaylistAndReopen() {
        launch(reset: true)
        element("tv-channels").tap()
        XCTAssertTrue(element("tv-new").wait(for: \.isHittable, toEqual: true, timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        capture("54-Channels")
        element("tv-new").tap()
        let field = element("tv-name")
        field.tap()
        let title = "Drift Cinema"
        field.typeText(title + "\n")
        element("tv-film-1").tap()
        let second = element("tv-film-2")
        if !second.isHittable { app.swipeUp() }
        second.tap()
        capture("55-Playlist")
        element("tv-save").tap()
        checkLive()
        XCTAssertEqual(element("tv-channels").label, title)
        app.terminate()
        launch(reset: false)
        XCTAssertEqual(element("tv-channels").label, title)
        XCTAssertTrue(["The Lantern Archive", "North Sea Summer"].contains(element("tv-current").label))
        capture("56-SavedChannel")
        element("tv-channels").tap()
        element("tv-tune-0").tap()
        checkLive()
        XCTAssertNotEqual(element("tv-channels").label, title)
    }
}
