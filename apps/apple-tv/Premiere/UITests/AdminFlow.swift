import XCTest

@MainActor
final class AdminFlow: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["--ui-testing", "--scenic-fixtures", "--reset-fixtures", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        tap("admin-open")
        wait("admin-upload")
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func wait(_ id: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id)
        XCTAssertTrue(target.exists || target.waitForExistence(timeout: timeout), "Expected \(id)", file: file, line: line)
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        wait(id, file: file, line: line)
        let button = element(id)
        if !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable || button.wait(for: \.isHittable, toEqual: true, timeout: 5), "\(id) cannot be tapped", file: file, line: line)
        button.tap()
    }

    private func capture(_ name: String) {
        // Let sheet, navigation and press animations settle before exporting the frame.
        RunLoop.current.run(until: Date().addingTimeInterval(0.45))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testCoverAndEditLeaveCatalogueIntact() {
        capture("60-Admin")
        tap("admin-library")
        wait("admin-edit-1")
        capture("61-VideoLibrary")
        tap("admin-layout")
        capture("62-VideoGrid")
        tap("admin-layout")
        tap("admin-edit-1")
        wait("edit-cover")
        capture("63-EditVideo")
        tap("edit-cover")
        tap("cover-ai")
        capture("64-ChooseCover")
        tap("cover-next")
        wait("cover-use")
        capture("65-CreateCover")
        app.swipeUp()
        tap("cover-style-vintage")
        XCTAssertTrue(element("cover-style-vintage").isSelected)
        capture("66-CoverStyle")
        tap("cover-generate")
        tap("cover-use")

        let title = app.textFields["edit-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "The Lantern Archive")
        title.tap()
        title.typeText(" preview\n")
        XCTAssertTrue((title.value as? String)?.contains("preview") == true)
        tap("edit-save")
        XCTAssertTrue(app.alerts.buttons["Done"].waitForExistence(timeout: 5))
        app.alerts.buttons["Done"].tap()
        tap("admin-edit-1")
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "The Lantern Archive")
        tap("edit-cancel")
    }

    func testLocalUploadAndClear() {
        tap("admin-upload")
        tap("sample-source-1")
        capture("67-UploadVideo")
        tap("upload-continue")
        wait("edit-title")
        tap("upload-continue")
        tap("edit-cover")
        tap("cover-photo")
        tap("cover-next")
        wait("cover-use")
        capture("68-SamplePhotos")
        tap("cover-use")
        tap("upload-continue")
        tap("upload-now")
        tap("upload-continue")
        wait("upload-confirm")
        capture("69-UploadReview")
        tap("upload-confirm")
        wait("upload-done")
        capture("80-UploadComplete")
        tap("upload-done")
        tap("admin-clear")
        let clear = app.buttons["Clear demos"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        XCTAssertTrue(element("admin-clear").waitForNonExistence(timeout: 5))
        tap("admin-library")
        wait("admin-edit-1")
    }

    func testScheduleRescheduleAndCancel() {
        tap("admin-upload")
        tap("sample-source-1")
        tap("upload-continue")
        wait("edit-title")
        tap("upload-continue")
        tap("edit-cover")
        tap("cover-frame")
        tap("cover-next")
        wait("cover-use")
        capture("85-SampleFrames")
        tap("cover-use")
        tap("upload-continue")
        tap("upload-schedule")
        wait("premiere-add-time")
        capture("86-Availability")
        tap("upload-continue")
        wait("upload-confirm")
        capture("87-ReviewPremiere")
        tap("upload-confirm")
        tap("upload-done")
        let event = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'admin-reschedule-'")).firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 5))
        let original = event.label
        event.tap()
        tap("premiere-add-time")
        capture("88-Reschedule")
        tap("reschedule-save")
        XCTAssertTrue(event.waitForExistence(timeout: 5))
        XCTAssertNotEqual(original, event.label)
        event.tap()
        tap("cancel-premiere")
        let confirm = app.buttons["Confirm cancellation"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(event.waitForNonExistence(timeout: 5))
        XCTAssertFalse(element("admin-clear").exists)
    }

    func testPremiereIsLockedUntilRelease() async throws {
        tap("admin-shortcut")
        tap("sample-source-1")
        capture("81-SamplePremiere")
        tap("schedule-sample")
        wait("premiere-countdown")
        XCTAssertFalse(element("premiere-play").exists)
        tap("premiere-join")
        tap("premiere-later")
        capture("82-PremiereHome")
        let tabs = app.tabBars.buttons
        tabs["Search"].firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("One golden evening\n")
        XCTAssertTrue(app.staticTexts["No matching films"].waitForExistence(timeout: 5))
        tabs["Home"].firstMatch.tap()
        wait("premiere-countdown")
        XCTAssertFalse(element("premiere-play").exists)
        wait("premiere-play", timeout: 35)
        capture("83-PremiereReleased")
        tap("premiere-play")
        wait("player-screen")
        try await Task.sleep(for: .seconds(4))
        capture("84-PremierePlayer")
    }
}
