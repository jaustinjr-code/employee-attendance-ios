import Foundation

/// Everything the settings screen renders: the two preferences, and where "Delete all data" is.
struct SettingsUiState: Equatable {
    var preference = ClockNotificationPreference.default
    var reverseGeocodeEnabled = PrivacySettingsDefaults.reverseGeocodeEnabled
    /// Whether the system will show our notifications. Read, never requested, here.
    var notificationsAuthorized = true
    /// The destructive confirmation is showing.
    var isConfirmingDelete = false
    var deleteStatus = DeleteStatus.idle

    enum DeleteStatus: Equatable {
        case idle
        /// The eraser is running.
        case deleting
        /// Everything was erased. Shown as the result of the last delete.
        case deleted
    }

    /// "Ask me to confirm" records nothing without a notification to confirm, so say so when they are off.
    var showsConfirmNeedsNotificationsNote: Bool { !notificationsAuthorized }

    var isDeleting: Bool { deleteStatus == .deleting }
}
