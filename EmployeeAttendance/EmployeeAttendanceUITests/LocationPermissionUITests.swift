import XCTest

/// The location permission flow, run against `UITestAppContainer`'s fake authorizer, so no system
/// prompt ever appears. `-uiTestingAccess` picks the starting authorization. Identifiers mirror
/// `AccessibilityID.swift` in the app target.
@MainActor
final class LocationPermissionUITests: XCTestCase {
    private enum ID {
        static let setupChip = "location.setupChip"
        static let confirm = "location.permission.confirm"
        static let dismiss = "location.permission.dismiss"
        static let clockButton = "attendance.clockButton"
    }

    private enum Label {
        static let setUp = "Set Up Location"
        static let limited = "Limited Location Access"
        static let on = "Location On"
        static let openSettings = "Open Settings"
    }

    private func launch(access: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Pinned: the tests assert English labels.
        app.launchArguments = ["-uiTesting", "-uiTestingAccess", access, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    /// A button until full access, then static text, so the lookup is by identifier across types.
    private func chip(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[ID.setupChip] }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 5) {
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [matches], timeout: timeout), .completed,
                       "expected label \(label), got \(element.label)")
    }

    /// Asserts the dialog is absent and stays absent. Callers first wait for a positive anchor (the
    /// chip, or its label settling), so this inverted wait only guards against a late re-presentation.
    private func assertNoDialog(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let appears = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: app.buttons[ID.confirm])
        appears.isInverted = true
        XCTAssertEqual(XCTWaiter().wait(for: [appears], timeout: 1), .completed, file: file, line: line)
    }

    // MARK: chip label by access level (F5)

    func testChipLabelFollowsAccessLevel() {
        for (access, label) in [("none", Label.setUp), ("whenInUse", Label.limited), ("always", Label.on)] {
            let app = launch(access: access)
            // The rationale auto-presents for none and whenInUse. The chip sits behind it, still in
            // the hierarchy.
            XCTAssertTrue(chip(app).waitForExistence(timeout: 5), access)
            XCTAssertEqual(chip(app).label, label, access)
            app.terminate()
        }
    }

    func testFullAccessShowsNoDialog() {
        let app = launch(access: "always")
        XCTAssertTrue(chip(app).waitForExistence(timeout: 5))
        XCTAssertEqual(chip(app).label, Label.on)
        XCTAssertFalse(app.buttons[ID.setupChip].exists, "not a button at full access")
        assertNoDialog(app)
    }

    // MARK: rationale before the first system prompt, Maybe Later (P3, P6)

    func testRationaleAppearsThenMaybeLaterDismissesAndStaysDismissed() {
        let app = launch(access: "none")
        let dismiss = app.buttons[ID.dismiss]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[ID.confirm].exists)

        dismiss.tap()
        XCTAssertTrue(chip(app).waitForExistence(timeout: 5))
        assertNoDialog(app)
        XCTAssertEqual(chip(app).label, Label.setUp) // Nothing was requested.

        // Still dismissed after the screen is exercised.
        app.buttons[ID.clockButton].tap()
        assertNoDialog(app)
    }

    func testChipTapShowsTheRationaleAgainAfterMaybeLater() {
        let app = launch(access: "none")
        app.buttons[ID.dismiss].tap()
        XCTAssertTrue(chip(app).waitForExistence(timeout: 5))
        assertNoDialog(app)

        chip(app).tap()
        XCTAssertTrue(app.buttons[ID.confirm].waitForExistence(timeout: 5))
    }

    func testEnablingFromTheRationaleGrantsWhileUsingAndOffersTheUpgrade() {
        let app = launch(access: "none")
        let confirm = app.buttons[ID.confirm]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        // The fake grants While Using. The chip says so, and the upgrade rationale follows (P4).
        waitForLabel(chip(app), Label.limited)
        XCTAssertTrue(app.buttons[ID.confirm].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons[ID.confirm].label, "Allow All the Time")
    }

    // MARK: upgrade (P4)

    func testUpgradeFromWhileUsingGrantsAlways() {
        let app = launch(access: "whenInUse")
        let confirm = app.buttons[ID.confirm]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        waitForLabel(chip(app), Label.on)
        assertNoDialog(app)
    }

    func testUpgradeMaybeLaterKeepsLimitedAccess() {
        let app = launch(access: "whenInUse")
        app.buttons[ID.dismiss].tap()
        XCTAssertTrue(chip(app).waitForExistence(timeout: 5))
        assertNoDialog(app)
        XCTAssertEqual(chip(app).label, Label.limited)
    }

    // MARK: permanent denial (P5)

    func testDeniedOffersOpenSettingsInsteadOfTheSystemPrompt() {
        let app = launch(access: "denied")
        let confirm = app.buttons[ID.confirm]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertEqual(confirm.label, Label.openSettings)
        // Not tapped: that would leave the app for the Settings app.

        app.buttons[ID.dismiss].tap()
        XCTAssertTrue(chip(app).waitForExistence(timeout: 5))
        assertNoDialog(app)

        // The chip brings the Settings path back, and the fake never grants.
        chip(app).tap()
        XCTAssertTrue(app.buttons[ID.confirm].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons[ID.confirm].label, Label.openSettings)
        XCTAssertEqual(chip(app).label, Label.setUp)
    }
}
