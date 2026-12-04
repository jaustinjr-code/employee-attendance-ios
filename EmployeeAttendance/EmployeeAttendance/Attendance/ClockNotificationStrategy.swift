import Foundation

/// What happens, and how visibly, when the user arrives at or leaves a worksite (parity A3). Pure policy:
/// each `ClockNotificationPreference` maps to one strategy, and the controller executes it. Android's
/// strategies are classes with side effects; here the decision is a value, so it is trivially testable.
///
/// | Preference | Records now | Notification |
/// | --- | --- | --- |
/// | `silent` | yes | none |
/// | `notifyUndo` | yes, then post | recorded, with Undo |
/// | `confirm` | no (Confirm records it later) | confirm request |
nonisolated struct ClockNotificationStrategy: Sendable, Equatable {
    enum Notification: Sendable, Equatable {
        /// A "clocked in/out" card, with or without Undo.
        case recorded(withUndo: Bool)
        /// An "arrived/left, confirm?" card.
        case confirm
    }

    /// Whether the event is recorded as soon as it happens.
    let recordsImmediately: Bool
    let notification: Notification?

    /// Selects the strategy for `preference`. Arriving and leaving behave the same.
    static func forPreference(_ preference: ClockNotificationPreference) -> ClockNotificationStrategy {
        switch preference {
        case .silent: ClockNotificationStrategy(recordsImmediately: true, notification: nil)
        case .notifyUndo: ClockNotificationStrategy(recordsImmediately: true, notification: .recorded(withUndo: true))
        case .confirm: ClockNotificationStrategy(recordsImmediately: false, notification: .confirm)
        }
    }
}
