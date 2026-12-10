import Foundation
import OSLog
import UserNotifications

/// Seam over `UNUserNotificationCenter` authorization (parity P7), so the request flow is testable.
protocol NotificationAuthorizer: AnyObject {
    /// Shows the system prompt if the user has not decided yet, then reports whether notifications
    /// are allowed. Never prompts twice: the system ignores a second request.
    func requestAuthorization() async -> Bool

    /// Whether the system will currently show our notifications (authorized, provisional, or ephemeral).
    /// READ-ONLY: it never prompts and never requests anything, so any layer may ask, for example to
    /// explain that "Ask me to confirm" needs notifications.
    func isAuthorized() async -> Bool
}

/// `NotificationAuthorizer` over the shared notification center.
final class UserNotificationAuthorizer: NotificationAuthorizer {
    private let logger = AppLog.logger("UserNotificationAuthorizer")

    func isAuthorized() async -> Bool {
        ClockNotificationCatalog.canPost(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.error("notification authorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
