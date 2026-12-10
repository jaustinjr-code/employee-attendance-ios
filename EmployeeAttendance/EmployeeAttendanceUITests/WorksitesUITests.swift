import XCTest

/// The worksite list and the registration form, against `UITestAppContainer`'s fake geocoder and
/// autocomplete (nothing touches the network) and its fixed location fix. Identifiers mirror
/// `AccessibilityID.swift` in the app target.
@MainActor
final class WorksitesUITests: XCTestCase {
    private enum ID {
        static let manage = "main.worksitesButton"
        static let addButton = "worksites.addButton"
        static let empty = "worksites.empty"
        static let row = "worksites.row"
        static let rowName = "worksites.row.name"
        static let activeMarker = "worksites.row.activeMarker"
        static let setActive = "worksites.row.setActive"
        static let remove = "worksites.row.remove"
        static let switchConfirm = "worksites.switch.confirm"
        static let switchCancel = "worksites.switch.cancel"
        static let nameField = "worksite.registration.name"
        static let nameError = "worksite.registration.nameError"
        static let modePicker = "worksite.registration.mode"
        static let captureButton = "worksite.registration.capture"
        static let addressField = "worksite.registration.address"
        static let suggestion = "worksite.registration.suggestion.0"
        static let findAddress = "worksite.registration.findAddress"
        static let status = "worksite.registration.status"
        static let confirmation = "worksite.registration.confirmation"
        static let accuracy = "worksite.registration.accuracy"
        static let locationError = "worksite.registration.locationError"
        static let save = "worksite.registration.save"
        static let clockButton = "attendance.clockButton"
        static let pill = "location.pill"
    }

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { UITestSupport.element(app, id) }

    private func openWorksites(_ app: XCUIApplication) {
        let manage = app.buttons[ID.manage]
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        manage.tap()
        XCTAssertTrue(app.buttons[ID.addButton].waitForExistence(timeout: 5))
    }

    private func openRegistration(_ app: XCUIApplication) {
        openWorksites(app)
        app.buttons[ID.addButton].tap()
        XCTAssertTrue(app.textFields[ID.nameField].waitForExistence(timeout: 5))
    }

    private func type(_ text: String, into field: XCUIElement) {
        field.tap()
        field.typeText(text)
    }

    private func useAddressMode(_ app: XCUIApplication) {
        // The second segment of the mode picker, found through the picker's identifier, not its text.
        app.segmentedControls[ID.modePicker].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.textFields[ID.addressField].waitForExistence(timeout: 5))
    }

    // These tests launch with no fix: with a fix at the worksite, the auto clock controller would clock
    // the user in on arrival, and they want to drive the clock by hand.

    // MARK: list (W1)

    func testTheEmptyListInvitesTheUserToAddAWorksite() {
        let app = UITestSupport.launch()
        openWorksites(app)
        XCTAssertTrue(element(app, ID.empty).exists)
    }

    func testTheListMarksTheActiveWorksiteWithTextAndSetsAnotherActive() {
        let app = UITestSupport.launch(worksites: 2, withFix: false)
        openWorksites(app)
        XCTAssertEqual(app.staticTexts.matching(identifier: ID.rowName).count, 2)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: ID.activeMarker).count, 1)
        // Only the inactive row offers "Set Active".
        let setActive = app.buttons.matching(identifier: ID.setActive)
        XCTAssertEqual(setActive.count, 1)
        setActive.firstMatch.tap()
        // The marker moves: the former active row now offers "Set Active" and the other does not.
        let moved = NSPredicate { _, _ in
            app.descendants(matching: .any).matching(identifier: ID.activeMarker).count == 1
                && app.buttons.matching(identifier: ID.setActive).count == 1
                && app.staticTexts.matching(identifier: ID.rowName).element(boundBy: 0).label == "Test HQ"
                && app.buttons.matching(identifier: ID.setActive).firstMatch.frame.minY
                    < app.descendants(matching: .any).matching(identifier: ID.activeMarker).firstMatch.frame.minY
        }
        let expectation = XCTNSPredicateExpectation(predicate: moved, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 5), .completed)
    }

    func testRemovingAWorksiteDropsItFromTheList() {
        let app = UITestSupport.launch(worksites: 2, withFix: false)
        openWorksites(app)
        app.buttons.matching(identifier: ID.remove).firstMatch.tap()
        let confirmRemove = app.alerts.buttons["worksites.remove.confirm"].firstMatch
        XCTAssertTrue(confirmRemove.waitForExistence(timeout: 5))
        // The alert names the worksite it would remove.
        XCTAssertTrue(app.alerts.firstMatch.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Test HQ")).count > 0)
        confirmRemove.tap()
        let one = NSPredicate { _, _ in app.staticTexts.matching(identifier: ID.rowName).count == 1 }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: one, object: nil)], timeout: 5), .completed)
        // The survivor became active.
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: ID.activeMarker).count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: ID.setActive).count, 0)
    }

    func testCancellingARemovalKeepsTheWorksite() {
        let app = UITestSupport.launch(worksites: 2, withFix: false)
        openWorksites(app)
        app.buttons.matching(identifier: ID.remove).firstMatch.tap()
        let cancel = app.alerts.buttons["worksites.remove.cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: app.alerts.firstMatch)], timeout: 5), .completed)
        XCTAssertEqual(app.staticTexts.matching(identifier: ID.rowName).count, 2)
    }

    // MARK: switching while clocked in (W2)

    func testSwitchingWhileClockedInAsksFirstAndConfirmingSwitches() {
        let app = UITestSupport.launch(worksites: 2, withFix: false)
        let clock = app.buttons[ID.clockButton]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        clock.tap() // Clock in at the active worksite, Test HQ.
        XCTAssertTrue(app.staticTexts["attendance.status"].waitForExistence(timeout: 5))
        openWorksites(app)

        app.buttons.matching(identifier: ID.setActive).firstMatch.tap()
        let confirm = app.alerts.buttons[ID.switchConfirm].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.firstMatch.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Test Annex")).count > 0)
        confirm.tap()
        // Switched: Test Annex is now active, so the only "Set Active" belongs to Test HQ.
        let switched = NSPredicate { _, _ in
            !app.alerts.firstMatch.exists
                && app.staticTexts.matching(identifier: ID.rowName).element(boundBy: 1).exists
                && app.buttons.matching(identifier: ID.setActive).count == 1
        }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: switched, object: nil)], timeout: 5), .completed)
    }

    func testCancellingTheSwitchKeepsTheActiveWorksite() {
        let app = UITestSupport.launch(worksites: 2, withFix: false)
        let clock = app.buttons[ID.clockButton]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        clock.tap()
        XCTAssertTrue(app.staticTexts["attendance.status"].waitForExistence(timeout: 5))
        openWorksites(app)

        app.buttons.matching(identifier: ID.setActive).firstMatch.tap()
        let cancel = app.alerts.buttons[ID.switchCancel].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: app.alerts.firstMatch)], timeout: 5), .completed)
        // Still clocked in at Test HQ: it is the first row and still active.
        XCTAssertEqual(app.staticTexts.matching(identifier: ID.rowName).element(boundBy: 0).label, "Test HQ")
        XCTAssertEqual(app.buttons.matching(identifier: ID.setActive).count, 1)
    }

    func testSwitchingWhileNotClockedInNeedsNoConfirmation() {
        let app = UITestSupport.launch(worksites: 2, withFix: false)
        openWorksites(app)
        app.buttons.matching(identifier: ID.setActive).firstMatch.tap()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1))
    }

    // MARK: register by address (W3, W5, W7)

    func testRegisterByPickingASuggestion() {
        let app = UITestSupport.launch()
        openRegistration(app)
        type("Annex", into: app.textFields[ID.nameField])
        useAddressMode(app)
        type("Test", into: app.textFields[ID.addressField])

        let suggestion = app.buttons[ID.suggestion]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
        suggestion.tap()
        XCTAssertTrue(element(app, ID.confirmation).waitForExistence(timeout: 5))

        app.buttons[ID.save].tap()
        // Back on the list, with the new worksite active.
        XCTAssertTrue(app.buttons[ID.addButton].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts[ID.rowName].label, "Annex")
        XCTAssertTrue(element(app, ID.activeMarker).exists)
    }

    func testRegisterByFindingTheAddress() {
        let app = UITestSupport.launch()
        openRegistration(app)
        type("Depot", into: app.textFields[ID.nameField])
        useAddressMode(app)
        type("12 Elm Street", into: app.textFields[ID.addressField])
        app.buttons[ID.findAddress].tap()
        XCTAssertTrue(element(app, ID.confirmation).waitForExistence(timeout: 5))

        app.buttons[ID.save].tap()
        XCTAssertTrue(app.buttons[ID.addButton].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts[ID.rowName].label, "Depot")
    }

    func testAnAddressThatIsNotFoundShowsAnErrorAndSavesNothing() {
        let app = UITestSupport.launch()
        openRegistration(app)
        type("Ghost", into: app.textFields[ID.nameField])
        useAddressMode(app)
        type("Nowhere Lane", into: app.textFields[ID.addressField])
        app.buttons[ID.findAddress].tap()
        let status = element(app, ID.status)
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        UITestSupport.waitForLabel(status, containing: "find that address")
        XCTAssertFalse(element(app, ID.confirmation).exists)
    }

    // MARK: register by current location (W3, W6)

    func testRegisterByCurrentLocationShowsTheAccuracyAndTheReverseGeocodedAddress() {
        let app = UITestSupport.launch(access: "always", withFix: true)
        openRegistration(app)
        type("Here", into: app.textFields[ID.nameField])
        app.buttons[ID.captureButton].tap()
        let confirmation = element(app, ID.confirmation)
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8))
        XCTAssertTrue(element(app, ID.accuracy).exists)
        XCTAssertTrue(app.staticTexts["100 Test Street"].exists)

        app.buttons[ID.save].tap()
        XCTAssertTrue(app.buttons[ID.addButton].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts[ID.rowName].label, "Here")
    }

    func testWithoutAccessTheFormStartsInAddressMode() {
        let app = UITestSupport.launch(access: "none")
        // The rationale sheet presents over the home screen. Dismiss it to reach the toolbar.
        let dismiss = app.buttons["location.permission.dismiss"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5))
        dismiss.tap()
        openRegistration(app)
        XCTAssertTrue(app.textFields[ID.addressField].exists)
        XCTAssertFalse(app.buttons[ID.captureButton].exists)
    }

    // MARK: validation (the model's errors shown as field errors)

    func testSavingAnEmptyFormShowsTheFieldErrors() {
        let app = UITestSupport.launch()
        openRegistration(app)
        app.buttons[ID.save].tap()
        XCTAssertTrue(element(app, ID.nameError).waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, ID.locationError).exists)
        // Nothing was registered: still on the form.
        XCTAssertTrue(app.textFields[ID.nameField].exists)
    }
}
