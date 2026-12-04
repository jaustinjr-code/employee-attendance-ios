import XCTest

/// The home screen's one location control, the detail screen, and the F8 clock-out rule, against the
/// deterministic `-uiTesting` container (fake authorizer, fixed fix, seeded worksites). Real map
/// rendering, real location, and real geocoding are not covered here (simulator limits).
@MainActor
final class LocationHomeUITests: XCTestCase {
    private enum ID {
        static let chip = "location.setupChip"
        static let pill = "location.pill"
        static let dismiss = "location.permission.dismiss"
        static let detailName = "location.detail.name"
        static let detailEmpty = "location.detail.empty"
        static let detailProximity = "location.detail.proximity"
        static let detailDistance = "location.detail.distance"
        static let detailTracking = "location.detail.tracking"
        static let detailMap = "location.detail.map"
        static let detailMapLocked = "location.detail.mapLocked"
        static let detailDegraded = "location.notice.degraded"
        static let detailManage = "location.detail.manageWorksites"
        static let addWorksite = "worksites.addButton"
        static let clockButton = "attendance.clockButton"
        static let status = "attendance.status"
    }

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement { UITestSupport.element(app, id) }

    // MARK: chip or pill (F4, F5)

    func testWithNoWorksiteAndNoAccessTheHomeScreenShowsTheSetupChipAndNoPill() {
        let app = UITestSupport.launch(access: "denied", worksites: 0)
        XCTAssertTrue(element(app, ID.chip).waitForExistence(timeout: 5))
        UITestSupport.assertAbsent(element(app, ID.pill))
    }

    func testWithoutAccessTheChipShowsEvenWhenAWorksiteExists() {
        let app = UITestSupport.launch(access: "none", worksites: 1)
        XCTAssertTrue(element(app, ID.chip).waitForExistence(timeout: 5))
        UITestSupport.assertAbsent(element(app, ID.pill))
    }

    func testWithAccessAndAWorksiteTheHomeScreenShowsThePillAndNoChip() {
        let app = UITestSupport.launch(access: "always", worksites: 1)
        let pill = element(app, ID.pill)
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        XCTAssertTrue(pill.label.contains("Test HQ"), pill.label)
        UITestSupport.assertAbsent(element(app, ID.chip))
    }

    func testThePillReadsInsideWithItsDistanceOnceTheFixArrives() {
        let app = UITestSupport.launch(access: "always", worksites: 1)
        let pill = element(app, ID.pill)
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        // The state is words, not color alone, and the fix sits on the worksite's center.
        UITestSupport.waitForLabel(pill, containing: "You\u{2019}re at your work location")
        UITestSupport.waitForLabel(pill, containing: "ft")
    }

    func testWithAccessAndNoWorksiteTheChipOffersAddWorksiteAndOpensTheForm() {
        let app = UITestSupport.launch(access: "always", worksites: 0)
        let chip = element(app, "location.addWorksiteChip")
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        XCTAssertEqual(chip.label, "Add Worksite")
        UITestSupport.assertAbsent(element(app, ID.pill))
        UITestSupport.assertAbsent(element(app, ID.chip))
        chip.tap()
        XCTAssertTrue(app.textFields["worksite.registration.name"].waitForExistence(timeout: 5))
    }

    // MARK: detail (F6, W10)

    func testTheHomePillOpensTheDetailScreen() {
        let app = UITestSupport.launch(access: "always", worksites: 1)
        let pill = element(app, ID.pill)
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        pill.tap()
        let name = element(app, ID.detailName)
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.label, "Test HQ")
        XCTAssertTrue(element(app, ID.detailProximity).exists)
        XCTAssertTrue(element(app, ID.detailTracking).exists)
    }

    func testDetailShowsTheMapUnderAlwaysAndNoLockedNotice() {
        let app = UITestSupport.launch(access: "always", worksites: 1)
        element(app, ID.pill).waitForExistence(timeout: 5) ? element(app, ID.pill).tap() : XCTFail("no pill")
        XCTAssertTrue(element(app, ID.detailMap).waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, ID.detailMapLocked).exists)
        // An Always user is never shown a degraded notice just because the iOS 18 session has not
        // confirmed (M4).
        XCTAssertFalse(element(app, ID.detailDegraded).exists)
        UITestSupport.waitForLabel(element(app, ID.detailTracking), containing: "Tracking your work location")
    }

    func testDetailShowsTheLockedNoticeAndNoMapUnderWhileUsing() {
        let app = UITestSupport.launch(access: "whenInUse", worksites: 1)
        // The upgrade rationale presents itself over the home screen.
        let dismiss = app.buttons[ID.dismiss]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5))
        dismiss.tap()
        let pill = element(app, ID.pill)
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        pill.tap()
        XCTAssertTrue(element(app, ID.detailMapLocked).waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, ID.detailMap).exists)
        XCTAssertTrue(element(app, ID.detailDegraded).exists)
        UITestSupport.waitForLabel(element(app, ID.detailTracking), containing: "while the app is open")
        // The distance appears only if the foreground collector started and its fix reached the screen.
        XCTAssertTrue(element(app, ID.detailDistance).waitForExistence(timeout: 8))
    }

    func testDetailManageWorksitesOpensTheList() {
        let app = UITestSupport.launch(access: "always", worksites: 1)
        element(app, ID.pill).waitForExistence(timeout: 5) ? element(app, ID.pill).tap() : XCTFail("no pill")
        let manage = element(app, ID.detailManage)
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        manage.tap()
        XCTAssertTrue(element(app, ID.addWorksite).waitForExistence(timeout: 5))
    }

    // MARK: a manual clock-out shows, an automatic one does not (F8)

    func testAManualClockOutShowsOnTheAttendanceScreen() {
        // No fix: with one at the worksite, arrival would clock the user in automatically first.
        let app = UITestSupport.launch(access: "always", worksites: 1, withFix: false)
        let button = app.buttons[ID.clockButton]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.staticTexts[ID.status].waitForExistence(timeout: 5))
        button.tap()
        let status = app.staticTexts[ID.status]
        UITestSupport.waitForLabel(status, containing: "Clocked out at")
    }

    func testAnAutomaticClockOutStaysOffTheAttendanceScreen() {
        let app = UITestSupport.launch(access: "always", worksites: 1, withFix: false, attendance: "autoClockOut")
        let button = app.buttons[ID.clockButton]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertEqual(button.label, "Clock in") // The seeded record is clocked out.
        UITestSupport.assertAbsent(app.staticTexts[ID.status])
    }

    // MARK: auto clock on arrival (A3)

    func testArrivingAtTheWorksiteClocksTheUserInAutomatically() {
        // The fixed fix sits on the worksite's center, so the first fix is an arrival. The default
        // preference is notify-with-undo: the clock-in is recorded at once, and the fake notifier posts
        // nothing.
        let app = UITestSupport.launch(access: "always", worksites: 1)
        let status = app.staticTexts[ID.status]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        UITestSupport.waitForLabel(status, containing: "Clocked in at")
        XCTAssertEqual(app.buttons[ID.clockButton].label, "Clock out")
    }
}
