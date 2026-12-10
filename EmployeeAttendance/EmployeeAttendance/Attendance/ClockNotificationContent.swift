import Foundation

/// Every user-visible string of the clock notifications, in ONE file so the String Catalog owner can
/// add them in one pass. Each call is `String(localized: "<key>", defaultValue: "<English>")`, so the app
/// reads correctly even before the catalog has the entries. `%@` is the worksite name.
///
/// | Key | English value |
/// | --- | --- |
/// | `attendance.notification.clockedIn.title` | `Clocked in at %@` |
/// | `attendance.notification.clockedOut.title` | `Clocked out at %@` |
/// | `attendance.notification.confirmIn.title` | `Arrived at %@. Clock in?` |
/// | `attendance.notification.confirmOut.title` | `Left %@. Clock out?` |
/// | `attendance.notification.action.undo` | `Undo` |
/// | `attendance.notification.action.confirm` | `Confirm` |
/// | `attendance.notification.action.dismiss` | `Dismiss` |
/// | `attendance.notification.hiddenPreview` | `Attendance update` |
///
/// The values match the Android strings. The worksite name is personal data: it appears in the
/// notification the user asked for, and is never logged without `privacy: .private`.
nonisolated enum ClockNotificationContent {
    /// The notification title for `request`.
    static func title(for request: ClockNotificationRequest) -> String {
        let name = request.worksiteName
        switch (request.kind, request.payload.type) {
        case (.recorded, .clockIn):
            return String(localized: "attendance.notification.clockedIn.title", defaultValue: "Clocked in at \(name)")
        case (.recorded, .clockOut):
            return String(localized: "attendance.notification.clockedOut.title", defaultValue: "Clocked out at \(name)")
        case (.confirm, .clockIn):
            return String(localized: "attendance.notification.confirmIn.title", defaultValue: "Arrived at \(name). Clock in?")
        case (.confirm, .clockOut):
            return String(localized: "attendance.notification.confirmOut.title", defaultValue: "Left \(name). Clock out?")
        }
    }

    static var undoActionTitle: String {
        String(localized: "attendance.notification.action.undo", defaultValue: "Undo")
    }

    static var confirmActionTitle: String {
        String(localized: "attendance.notification.action.confirm", defaultValue: "Confirm")
    }

    /// Shown instead of the title when the user hides notification previews on the lock screen, so the
    /// worksite name stays private.
    static var hiddenPreviewPlaceholder: String {
        String(localized: "attendance.notification.hiddenPreview", defaultValue: "Attendance update")
    }

    static var dismissActionTitle: String {
        String(localized: "attendance.notification.action.dismiss", defaultValue: "Dismiss")
    }
}
