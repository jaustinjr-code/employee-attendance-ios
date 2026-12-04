import Foundation

/// How each clock notification preference reads on the settings screen (S1).
extension ClockNotificationPreference {
    var title: LocalizedStringResource {
        switch self {
        case .silent: LocalizedStringResource("settings.behavior.silent")
        case .notifyUndo: LocalizedStringResource("settings.behavior.notifyUndo")
        case .confirm: LocalizedStringResource("settings.behavior.confirm")
        }
    }

    var explanation: LocalizedStringResource {
        switch self {
        case .silent: LocalizedStringResource("settings.behavior.silent.desc")
        case .notifyUndo: LocalizedStringResource("settings.behavior.notifyUndo.desc")
        case .confirm: LocalizedStringResource("settings.behavior.confirm.desc")
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .silent: AccessibilityID.Settings.preferenceSilent
        case .notifyUndo: AccessibilityID.Settings.preferenceNotifyUndo
        case .confirm: AccessibilityID.Settings.preferenceConfirm
        }
    }
}
