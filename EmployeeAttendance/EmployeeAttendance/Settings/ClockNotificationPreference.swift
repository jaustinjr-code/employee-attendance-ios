import Foundation

/// How visible an automatic clock in or out is to the user (parity A4). The user picks one in
/// Settings, and `ClockNotificationStrategy` maps the choice to behavior on every event.
///
/// Raw values are persisted (`ClockNotificationSettingsStore`) and must not change.
nonisolated enum ClockNotificationPreference: String, Sendable, Equatable, Codable, CaseIterable {
    /// Record silently, with no notification. Most seamless, least recoverable if a region misfires.
    case silent
    /// Record immediately and post a notification with an Undo action. The recommended default.
    case notifyUndo
    /// Record nothing automatically. Post a notification asking the user to confirm first.
    case confirm

    /// Balances hands-off operation with recoverability from false triggers.
    static let `default`: ClockNotificationPreference = .notifyUndo
}
