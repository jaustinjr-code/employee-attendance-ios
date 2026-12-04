import Foundation
import Testing
@testable import EmployeeAttendance

/// The notification strings resolve through the String Catalog (not just their defaults), and the
/// worksite name is substituted into the catalog's format string.
@MainActor
struct NotificationStringsTests {
    private func request(_ kind: ClockNotificationRequest.Kind, _ type: ClockType) -> ClockNotificationRequest {
        ClockNotificationRequest(
            kind: kind, worksiteName: "Test HQ",
            payload: ClockNotificationPayload(locationId: "hq", type: type, timestamp: Date(timeIntervalSince1970: 0))
        )
    }

    @Test func titlesNameTheWorksiteInEnglish() {
        #expect(ClockNotificationContent.title(for: request(.recorded(withUndo: true), .clockIn)) == "Clocked in at Test HQ")
        #expect(ClockNotificationContent.title(for: request(.recorded(withUndo: false), .clockOut)) == "Clocked out at Test HQ")
        #expect(ClockNotificationContent.title(for: request(.confirm, .clockIn)) == "Arrived at Test HQ. Clock in?")
        #expect(ClockNotificationContent.title(for: request(.confirm, .clockOut)) == "Left Test HQ. Clock out?")
    }

    @Test func actionTitles() {
        #expect(ClockNotificationContent.undoActionTitle == "Undo")
        #expect(ClockNotificationContent.confirmActionTitle == "Confirm")
        #expect(ClockNotificationContent.dismissActionTitle == "Dismiss")
    }
}
