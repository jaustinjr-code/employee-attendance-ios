/// Accessibility identifiers for UI tests. Mirrored as string literals in `EmployeeAttendanceUITests`
/// (the UI test target cannot import the app module). Keep both sides in step.
enum AccessibilityID {
    enum Main {
        static let settingsButton = "main.settingsButton"
        static let worksitesButton = "main.worksitesButton"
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
        static let pill = "location.pill"
        static let addWorksiteChip = "location.addWorksiteChip"
        static let approximateNotice = "location.notice.approximate"
        static let degradedNotice = "location.notice.degraded"
        static let detailName = "location.detail.name"
        static let detailEmpty = "location.detail.empty"
        static let detailProximity = "location.detail.proximity"
        static let detailDistance = "location.detail.distance"
        static let detailTracking = "location.detail.tracking"
        static let detailMap = "location.detail.map"
        static let detailMapLocked = "location.detail.mapLocked"
        static let detailLastClockIn = "location.detail.lastClockIn"
        static let detailLastClockOut = "location.detail.lastClockOut"
        static let detailManageWorksites = "location.detail.manageWorksites"
    }

    enum Worksites {
        static let addButton = "worksites.addButton"
        static let empty = "worksites.empty"
        static let row = "worksites.row"
        static let rowName = "worksites.row.name"
        static let activeMarker = "worksites.row.activeMarker"
        static let setActiveButton = "worksites.row.setActive"
        static let removeButton = "worksites.row.remove"
        static let removeConfirm = "worksites.remove.confirm"
        static let removeCancel = "worksites.remove.cancel"
        static let switchConfirm = "worksites.switch.confirm"
        static let switchCancel = "worksites.switch.cancel"
    }

    enum Registration {
        static let nameField = "worksite.registration.name"
        static let nameError = "worksite.registration.nameError"
        static let radiusPicker = "worksite.registration.radius"
        static let modePicker = "worksite.registration.mode"
        static let captureButton = "worksite.registration.capture"
        static let addressField = "worksite.registration.address"
        static let addressError = "worksite.registration.addressError"
        static let suggestion = "worksite.registration.suggestion"
        static let findAddressButton = "worksite.registration.findAddress"
        static let status = "worksite.registration.status"
        static let confirmation = "worksite.registration.confirmation"
        static let accuracy = "worksite.registration.accuracy"
        static let locationError = "worksite.registration.locationError"
        static let saveButton = "worksite.registration.save"
    }

    enum Legal {
        static let content = "legal.content"
        static let heading = "legal.heading"
        static let unavailable = "legal.unavailable"
        static let loading = "legal.loading"
    }

    enum Intro {
        static let overlay = "intro.overlay"
    }

    enum Settings {
        static let preferenceSilent = "settings.preference.silent"
        static let preferenceNotifyUndo = "settings.preference.notifyUndo"
        static let preferenceConfirm = "settings.preference.confirm"
        static let reverseGeocodeToggle = "settings.reverseGeocodeToggle"
        static let confirmNeedsNotificationsNote = "settings.confirmNeedsNotificationsNote"
        static let legalPrefix = "settings.legal."
        static let contactSupport = "settings.contactSupport"
        static let deleteAll = "settings.deleteAll"
        static let deleteConfirm = "settings.deleteConfirm"
        static let deleteCancel = "settings.deleteCancel"
        static let deleteResult = "settings.deleteResult"
    }
}
