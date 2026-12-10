import XCTest

/// The location permission flow, run against `UITestAppContainer`'s fake authorizer, so no system
/// prompt ever appears. `-uiTestingAccess` picks the starting authorization. Identifiers mirror
/// `AccessibilityID.swift` in the app target.
@MainActor
final class LocationPermissionUITests: XCTestCase {
    private enum ID {
        static let setupChip = "location.setupChip"
        static let addWorksiteChip = "location.addWorksiteChip"
        static let pill = "location.pill"
        static let map = "location.detail.map"
        static let mapLocked = "location.detail.mapLocked"
        static let confirm = "location.permission.confirm"
        static let dismiss = "location.permission.dismiss"
        static let clockButton = "attendance.clockButton"
    }

    private enum Label {
        static let setUp = "Set Up Location"
        /// Granted with no worksite: the home screen offers to add one (F4).
        static let addWorksite = "Add Worksite"
        static let openSettings = "Open Settings"
    }

    private func launch(access: String, worksites: Int = 0) -> XCUIApplication {
        continueAfterFailure = false
        // `UITestSupport.launch` pins English: the tests assert English labels.
        return UITestSupport.launch(access: access, worksites: worksites, withFix: false)
    }

    /// The one location control while no worksite exists: the setup chip until access is granted, then
    /// the add-worksite chip (F4). Looked up by identifier across types.
    private func chip(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", [ID.setupChip, ID.addWorksiteChip]))
            .firstMatch
    }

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
        for (access, label) in [("none", Label.setUp), ("whenInUse", Label.addWorksite), ("always", Label.addWorksite)] {
            let app = launch(access: access)
            // The rationale auto-presents for none. The chip sits behind it, still in the hierarchy.
            XCTAssertTrue(chip(app).waitForExistence(timeout: 5), access)
            XCTAssertEqual(chip(app).label, label, access)
            app.terminate()
        }
    }

    func testFullAccessShowsNoDialog() {
        let app = launch(access: "always")
        XCTAssertTrue(chip(app).waitForExistence(timeout: 5))
        XCTAssertEqual(chip(app).label, Label.addWorksite)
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

    func testEnablingFromTheRationaleGrantsWhileUsingAndOffersTheUpgradeOnceAWorksiteExists() {
        let app = launch(access: "none", worksites: 1)
        let confirm = app.buttons[ID.confirm]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        // The fake grants While Using. With a worksite the upgrade rationale follows (P4).
        let upgrade = NSPredicate(format: "label == %@", "Allow All the Time")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: upgrade, object: app.buttons[ID.confirm])], timeout: 5), .completed)
    }

    func testWhileUsingWithNoWorksiteIsNotAskedToUpgrade() {
        let app = launch(access: "whenInUse", worksites: 0)
        XCTAssertTrue(chip(app).waitForExistence(timeout: 5))
        assertNoDialog(app)
    }

    // MARK: upgrade (P4)

    /// Opens the detail screen from the pill. With a worksite, the map shows only under Always, so it
    /// tells the two grants apart where the chip no longer can.
    private func openDetail(_ app: XCUIApplication) {
        let pill = app.descendants(matching: .any)[ID.pill]
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        pill.tap()
    }

    func testUpgradeFromWhileUsingGrantsAlways() {
        let app = launch(access: "whenInUse", worksites: 1)
        let confirm = app.buttons[ID.confirm]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        assertNoDialog(app)
        openDetail(app)
        XCTAssertTrue(app.descendants(matching: .any)[ID.map].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)[ID.mapLocked].exists)
    }

    func testUpgradeMaybeLaterKeepsLimitedAccess() {
        let app = launch(access: "whenInUse", worksites: 1)
        app.buttons[ID.dismiss].tap()
        assertNoDialog(app)
        openDetail(app)
        XCTAssertTrue(app.descendants(matching: .any)[ID.mapLocked].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)[ID.map].exists)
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
