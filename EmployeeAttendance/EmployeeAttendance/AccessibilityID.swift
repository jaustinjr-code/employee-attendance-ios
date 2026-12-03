/// Accessibility identifiers for UI tests. Mirrored as string literals in `EmployeeAttendanceUITests`
/// (the UI test target cannot import the app module). Keep both sides in step.
enum AccessibilityID {
    enum Main {
        static let profileButton = "main.profileButton"
        static let settingsButton = "main.settingsButton"
    }

    enum Attendance {
        static let greeting = "attendance.greeting"
        static let date = "attendance.date"
        static let clock = "attendance.clock"
        static let status = "attendance.status"
        static let clockButton = "attendance.clockButton"
    }

    enum Location {
        static let setupChip = "location.setupChip"
        static let permissionDialog = "location.permission.dialog"
        static let permissionConfirm = "location.permission.confirm"
        static let permissionDismiss = "location.permission.dismiss"
    }

    enum Settings {
        static let root = "settings.root"
    }
}
