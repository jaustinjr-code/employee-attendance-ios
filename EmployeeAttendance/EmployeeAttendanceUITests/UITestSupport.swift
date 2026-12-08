import XCTest

/// Shared launch and lookup helpers. Identifiers mirror `AccessibilityID.swift` in the app target.
/// Every launch pins English and a US locale, because the tests assert English labels and a US
/// measurement system.
@MainActor
enum UITestSupport {
    /// The fixed fix and the seeded worksites' center (see `UITestLaunchOptions`).
    static let fix = "37.7749,-122.4194"

    /// - Parameters:
    ///   - access: `-uiTestingAccess`.
    ///   - worksites: `-uiTestingWorksite`, 0 for none.
    ///   - withFix: whether every location stream yields the fixed fix (`-uiTestingLocation`).
    ///   - attendance: `-uiTestingAttendance`.
    static func launch(
        access: String = "always",
        worksites: Int = 0,
        withFix: Bool = true,
        attendance: String? = nil,
        notificationsDenied: Bool = false,
        intro: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-uiTesting", "-uiTestingAccess", access, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if withFix { arguments += ["-uiTestingLocation", fix] }
        if worksites > 0 { arguments += ["-uiTestingWorksite", String(worksites)] }
        if intro { arguments.append("-uiTestingIntro") }
        if notificationsDenied { arguments += ["-uiTestingNotifications", "denied"] }
        if let attendance { arguments += ["-uiTestingAttendance", attendance] }
        app.launchArguments = arguments
        app.launch()
        return app
    }

    /// An element by identifier regardless of its type.
    static func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id]
    }

    /// Waits until `element`'s label contains `text`.
    static func waitForLabel(
        _ element: XCUIElement, containing text: String, timeout: TimeInterval = 8,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [matches], timeout: timeout), .completed,
                       "expected label containing \(text), got \(element.label)", file: file, line: line)
    }

    /// Asserts `element` does not exist and stays absent for a moment. Callers first wait for a
    /// positive anchor, so this only guards against a late appearance.
    static func assertAbsent(
        _ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        let appears = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: element)
        appears.isInverted = true
        XCTAssertEqual(XCTWaiter().wait(for: [appears], timeout: 1), .completed, file: file, line: line)
    }
}
