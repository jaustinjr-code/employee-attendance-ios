import XCTest

/// Behavior of the attendance home screen, run against the deterministic `-uiTesting` container
/// (in-memory store, no clock events). Identifiers mirror `AccessibilityID.swift` in the app target.
@MainActor
final class AttendanceHomeUITests: XCTestCase {
    private enum ID {
        static let profileButton = "main.profileButton"
        static let settingsButton = "main.settingsButton"
        static let greeting = "attendance.greeting"
        static let date = "attendance.date"
        static let clock = "attendance.clock"
        static let status = "attendance.status"
        static let clockButton = "attendance.clockButton"
        static let settingsRoot = "settings.root"
    }

    private func launchApp() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        return app
    }

    func testShowsGreetingAndTodaysDate() {
        let app = launchApp()
        XCTAssertTrue(app.staticTexts[ID.greeting].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[ID.date].exists)
        XCTAssertFalse(app.staticTexts[ID.date].label.isEmpty)
    }

    func testShowsLiveClock() {
        let app = launchApp()
        let clock = app.descendants(matching: .any)[ID.clock]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        let first = clock.value as? String
        XCTAssertNotNil(first)
        // Behavior only, never a screenshot: the value changes as the clock ticks.
        let changed = NSPredicate { _, _ in (clock.value as? String) != first }
        let ticked = XCTNSPredicateExpectation(predicate: changed, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [ticked], timeout: 5), .completed)
    }

    func testClockInThenClockOutTogglesButtonAndStatus() {
        let app = launchApp()
        let button = app.buttons[ID.clockButton]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[ID.status].exists)
        let clockInLabel = button.label

        button.tap()
        let status = app.staticTexts[ID.status]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        let clockedInStatus = status.label
        XCTAssertNotEqual(button.label, clockInLabel)

        button.tap()
        let clockedOutPredicate = NSPredicate(format: "label != %@", clockedInStatus)
        let changed = XCTNSPredicateExpectation(predicate: clockedOutPredicate, object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5), .completed)
        XCTAssertEqual(button.label, clockInLabel)
    }

    func testSettingsButtonOpensSettings() {
        let app = launchApp()
        XCTAssertTrue(app.buttons[ID.profileButton].waitForExistence(timeout: 5))
        let settings = app.buttons[ID.settingsButton]
        XCTAssertTrue(settings.exists)
        settings.tap()
        XCTAssertTrue(app.descendants(matching: .any)[ID.settingsRoot].waitForExistence(timeout: 5))
    }
}
