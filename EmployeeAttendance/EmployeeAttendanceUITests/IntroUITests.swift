import XCTest

/// The launch intro: skipped under `-uiTesting` unless `-uiTestingIntro` asks for it, and it goes away by
/// itself. How it looks is not covered by automation.
@MainActor
final class IntroUITests: XCTestCase {
    private let overlayID = "intro.overlay"

    override func setUp() {
        continueAfterFailure = false
    }

    func testTheIntroIsAbsentByDefault() {
        let app = UITestSupport.launch()
        XCTAssertTrue(app.buttons["attendance.clockButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(UITestSupport.element(app, overlayID).exists)
    }

    func testTheIntroPlaysWhenRequestedAndGoesAwayByItself() {
        let app = UITestSupport.launch(intro: true)
        let overlay = UITestSupport.element(app, overlayID)
        XCTAssertTrue(overlay.waitForExistence(timeout: 15))
        // In the app it lasts 1.7 s at most; under this flag it is held for 5 s so the test can see it.
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: overlay)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 12), .completed)
        XCTAssertTrue(app.buttons["attendance.clockButton"].isHittable)
    }

    func testATapSkipsTheIntro() {
        let app = UITestSupport.launch(intro: true)
        let overlay = UITestSupport.element(app, overlayID)
        XCTAssertTrue(overlay.waitForExistence(timeout: 15))
        overlay.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: overlay)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed)
    }
}
