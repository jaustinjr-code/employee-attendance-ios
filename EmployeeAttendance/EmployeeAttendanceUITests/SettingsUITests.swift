import XCTest

/// The settings screen against `UITestAppContainer`: in-memory stores (so persistence is asserted within
/// one launch, by leaving the screen and opening it again), and a fake clock notifier. Identifiers mirror
/// `AccessibilityID.swift` in the app target.
@MainActor
final class SettingsUITests: XCTestCase {
    private enum ID {
        static let settingsButton = "main.settingsButton"
        static let silent = "settings.preference.silent"
        static let notifyUndo = "settings.preference.notifyUndo"
        static let confirm = "settings.preference.confirm"
        static let reverseGeocode = "settings.reverseGeocodeToggle"
        static let deleteAll = "settings.deleteAll"
        static let deleteConfirm = "settings.deleteConfirm"
        static let deleteCancel = "settings.deleteCancel"
        static let deleteResult = "settings.deleteResult"
        static let pill = "location.pill"
        static let addWorksiteChip = "location.addWorksiteChip"
        static let worksitesButton = "main.worksitesButton"
        static let addButton = "worksites.addButton"
        static let empty = "worksites.empty"
        static let nameField = "worksite.registration.name"
        static let captureButton = "worksite.registration.capture"
        static let confirmation = "worksite.registration.confirmation"
    }

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { UITestSupport.element(app, id) }

    private func openSettings(_ app: XCUIApplication) {
        let button = app.buttons[ID.settingsButton]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(element(app, ID.notifyUndo).waitForExistence(timeout: 5))
    }

    private func closeSettings(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons[ID.settingsButton].waitForExistence(timeout: 5))
    }

    // MARK: S1

    func testSettingsOpensWithTheDefaultPreferenceSelected() {
        let app = UITestSupport.launch()
        openSettings(app)
        XCTAssertTrue(element(app, ID.notifyUndo).isSelected)
        XCTAssertFalse(element(app, ID.silent).isSelected)
        XCTAssertFalse(element(app, ID.confirm).isSelected)
    }

    func testChoosingAPreferenceSelectsItAndItPersistsWhenSettingsIsOpenedAgain() {
        let app = UITestSupport.launch()
        openSettings(app)
        element(app, ID.confirm).tap()
        let selected = NSPredicate(format: "isSelected == true")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: selected, object: element(app, ID.confirm))], timeout: 5), .completed)
        XCTAssertFalse(element(app, ID.notifyUndo).isSelected)

        closeSettings(app)
        openSettings(app)
        XCTAssertTrue(element(app, ID.confirm).isSelected)
    }

    func testTheConfirmRowExplainsThatNotificationsAreOffOnlyWhenTheyAre() {
        let app = UITestSupport.launch(notificationsDenied: true)
        openSettings(app)
        XCTAssertTrue(element(app, "settings.confirmNeedsNotificationsNote").waitForExistence(timeout: 5))
        app.terminate()

        let allowed = UITestSupport.launch()
        openSettings(allowed)
        UITestSupport.assertAbsent(element(allowed, "settings.confirmNeedsNotificationsNote"))
    }

    // MARK: S2

    func testTheReverseGeocodeToggleIsOnByDefaultAndTurnsOff() {
        let app = UITestSupport.launch()
        openSettings(app)
        let toggle = app.switches[ID.reverseGeocode]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.switches.firstMatch.tap()
        let off = NSPredicate { _, _ in (toggle.value as? String) == "0" }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: off, object: nil)], timeout: 5), .completed)

        closeSettings(app)
        openSettings(app)
        XCTAssertEqual(app.switches[ID.reverseGeocode].value as? String, "0")
    }

    func testTurningReverseGeocodingOffKeepsTheAddressOutOfACurrentLocationCapture() {
        let app = UITestSupport.launch()
        openSettings(app)
        app.switches[ID.reverseGeocode].switches.firstMatch.tap()
        closeSettings(app)

        app.buttons[ID.worksitesButton].tap()
        app.buttons[ID.addButton].tap()
        XCTAssertTrue(app.textFields[ID.nameField].waitForExistence(timeout: 5))
        app.buttons[ID.captureButton].tap()
        XCTAssertTrue(element(app, ID.confirmation).waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["100 Test Street"].exists)
    }

    // MARK: S3

    func testCancellingDeleteAllKeepsEverything() {
        let app = UITestSupport.launch(worksites: 1)
        openSettings(app)
        element(app, ID.deleteAll).tap()
        let cancel = app.alerts.buttons[ID.deleteCancel].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        UITestSupport.assertAbsent(element(app, ID.deleteResult))
        closeSettings(app)
        XCTAssertTrue(element(app, ID.pill).waitForExistence(timeout: 5))
    }

    func testConfirmingDeleteAllShowsTheResultAndTheHomeScreenIsNotSetUp() {
        let app = UITestSupport.launch(worksites: 1)
        XCTAssertTrue(element(app, ID.pill).waitForExistence(timeout: 5))
        openSettings(app)
        element(app, ID.confirm).tap() // Something to reset.
        element(app, ID.deleteAll).tap()
        let confirm = app.alerts.buttons[ID.deleteConfirm].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(element(app, ID.deleteResult).waitForExistence(timeout: 5))
        UITestSupport.waitForLabel(element(app, ID.deleteResult), containing: "All data deleted")
        // The preference went back to its default.
        let reset = NSPredicate(format: "isSelected == true")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: reset, object: element(app, ID.notifyUndo))], timeout: 5), .completed)

        closeSettings(app)
        // Granted access with no worksite: the pill is gone and the home screen offers to add one.
        XCTAssertTrue(element(app, ID.addWorksiteChip).waitForExistence(timeout: 5))
        UITestSupport.assertAbsent(element(app, ID.pill))
        // And the worksite list is empty.
        app.buttons[ID.worksitesButton].tap()
        XCTAssertTrue(element(app, ID.empty).waitForExistence(timeout: 5))
    }

    // MARK: Legal

    func testLegalSectionOpensThePrivacyPolicyWithItsTitleHeading() {
        let app = UITestSupport.launch()
        openSettings(app)
        let row = element(app, "settings.legal.privacy-policy")
        scrollTo(row, in: app)
        row.tap()
        let heading = app.staticTexts.matching(identifier: "legal.heading").firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertEqual(heading.label, "Privacy Policy")
        XCTAssertTrue(app.navigationBars["Privacy Policy"].exists)
    }

    func testLegalSectionListsSupportAndContactSupport() {
        let app = UITestSupport.launch()
        openSettings(app)
        let support = element(app, "settings.legal.support")
        scrollTo(support, in: app)
        XCTAssertTrue(support.exists)
        XCTAssertTrue(element(app, "settings.contactSupport").exists)
    }

    /// The legal rows sit below the fold of the Settings scroll view.
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        var swipes = 0
        while !element.isHittable, swipes < 6 {
            app.swipeUp()
            swipes += 1
        }
    }
}
