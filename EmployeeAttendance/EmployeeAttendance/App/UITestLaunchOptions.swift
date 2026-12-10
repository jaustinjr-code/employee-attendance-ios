import Foundation
import OSLog

/// Launch arguments that script `UITestAppContainer`. Each is documented here and read nowhere else,
/// so a UI test never meets the network, the real location, or an unseeded screen by accident.
///
/// | Argument | Effect |
/// | --- | --- |
/// | `-uiTestingAccess <none\|whenInUse\|always\|denied>` | the starting location authorization (`UITestAccess`) |
/// | `-uiTestingLocation <lat>,<lon>` | every location stream yields this one fix (`UITestFix`) |
/// | `-uiTestingWorksite <1\|2>` | seeds that many worksites, the first active (`UITestWorksiteSeed`) |
/// | `-uiTestingIntro` | play the launch intro, which is skipped under `-uiTesting` by default (`IntroPolicy`). The overlay is held 5 s and exposed to accessibility |
/// | `-uiTestingNotifications denied` | notifications are not authorized (`UITestNotificationAuthorizer`) |
/// | `-uiTestingAttendance <autoClockOut>` | seeds an earlier automatic clock-out (`UITestAttendanceSeed`) |
enum UITestLaunchOptions {
    /// The value after `name`, or nil when the argument or its value is absent.
    static func value(after name: String, in arguments: [String] = ProcessInfo.processInfo.arguments) -> String? {
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}

/// A fixed location fix, from `-uiTestingLocation <lat>,<lon>`.
struct UITestFix: Equatable {
    let latitude: Double
    let longitude: Double

    /// Nil when the argument is absent or malformed.
    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> UITestFix? {
        guard let raw = UITestLaunchOptions.value(after: "-uiTestingLocation", in: arguments) else { return nil }
        let parts = raw.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        return UITestFix(latitude: parts[0], longitude: parts[1])
    }
}

/// Worksites registered before the app starts, from `-uiTestingWorksite <count>`. The first is active.
/// Both sit at the fixed fix used in the UI tests (37.7749, -122.4194), so they read as "inside".
enum UITestWorksiteSeed {
    private static let logger = AppLog.logger("UITestWorksiteSeed")

    /// Nil, with a logged failure, if the constants were ever edited into an invalid worksite. A seed
    /// that fails to build leaves the app empty and the UI test fails visibly, rather than crashing.
    private static func seed(id: String, name: String, address: String, radiusMeters: Double) -> WorkLocation? {
        do {
            return try WorkLocation(
                id: id, name: name, address: address, latitude: 37.7749, longitude: -122.4194, radiusMeters: radiusMeters
            )
        } catch {
            logger.error("invalid UI-test worksite seed \(id, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    static let first = seed(id: "uitest-hq", name: "Test HQ", address: "1 Test Plaza", radiusMeters: 150)
    static let second = seed(id: "uitest-annex", name: "Test Annex", address: "2 Test Plaza", radiusMeters: 50)

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> [WorkLocation] {
        switch UITestLaunchOptions.value(after: "-uiTestingWorksite", in: arguments) {
        case "1": [first].compactMap { $0 }
        case "2": [first, second].compactMap { $0 }
        default: []
        }
    }
}

/// Attendance recorded before the app starts, from `-uiTestingAttendance autoClockOut`: a clock-in and
/// then an automatic clock-out for the active worksite (or the general timeclock), so a test can
/// check that an automatic clock-out stays off the attendance screen (F8).
enum UITestAttendanceSeed {
    case autoClockOut

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> UITestAttendanceSeed? {
        UITestLaunchOptions.value(after: "-uiTestingAttendance", in: arguments) == "autoClockOut" ? .autoClockOut : nil
    }
}
