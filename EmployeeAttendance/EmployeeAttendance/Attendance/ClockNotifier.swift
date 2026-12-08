import Foundation
import OSLog
import UserNotifications

/// The identity and facts of one auto clock event, carried in a notification's `userInfo` so the action
/// handler can act on it even after a relaunch (parity A5).
nonisolated struct ClockNotificationPayload: Sendable, Equatable {
    let locationId: String
    let type: ClockType
    /// When the event happened. Used to check that Undo still matches the latest event. Confirm records at the tap time, as on Android.
    let timestamp: Date
    let source: ClockSource

    init(locationId: String, type: ClockType, timestamp: Date, source: ClockSource = .auto) {
        self.locationId = locationId
        self.type = type
        self.timestamp = timestamp
        self.source = source
    }

    private enum Key {
        static let locationId = "clock.locationId"
        static let type = "clock.type"
        static let timestamp = "clock.timestamp"
        static let source = "clock.source"
    }

    /// The `userInfo` to attach to a notification. Property-list types only.
    var userInfo: [String: Any] {
        [
            Key.locationId: locationId,
            Key.type: type.rawValue,
            Key.timestamp: timestamp.timeIntervalSince1970,
            Key.source: source.rawValue,
        ]
    }

    /// Reads a payload back, or `nil` if any field is missing, mistyped, blank, or not finite. A caller
    /// treats `nil` as a malformed notification and does nothing.
    init?(userInfo: [AnyHashable: Any]) {
        guard let locationId = userInfo[Key.locationId] as? String,
              !locationId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let typeRaw = userInfo[Key.type] as? String, let type = ClockType(rawValue: typeRaw),
              let seconds = userInfo[Key.timestamp] as? Double, seconds.isFinite,
              let sourceRaw = userInfo[Key.source] as? String, let source = ClockSource(rawValue: sourceRaw)
        else { return nil }
        self.init(locationId: locationId, type: type, timestamp: Date(timeIntervalSince1970: seconds), source: source)
    }
}

/// One clock notification to post.
nonisolated struct ClockNotificationRequest: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// "Clocked in at X", already recorded. With `withUndo` it carries the Undo action.
        case recorded(withUndo: Bool)
        /// "Arrived at X. Clock in?", nothing recorded. Carries the Confirm action.
        case confirm
    }

    let kind: Kind
    /// Shown in the title. Personal data: log only with `privacy: .private`.
    let worksiteName: String
    let payload: ClockNotificationPayload
}

/// Stable identifiers for the notification categories and actions. Part of the contract with the
/// system: they appear in posted notifications that can outlive the process, so never rename them.
nonisolated enum ClockNotificationIdentifiers {
    static let undoCategory = "clock.category.undo"
    static let confirmCategory = "clock.category.confirm"
    static let recordedCategory = "clock.category.recorded"
    static let undoAction = "clock.action.undo"
    static let confirmAction = "clock.action.confirm"
    static let dismissAction = "clock.action.dismiss"

    /// Stable per (worksite, type), so a later event replaces the card instead of stacking.
    static func requestIdentifier(locationId: String, type: ClockType) -> String {
        "clock.\(type.rawValue).\(locationId)"
    }
}

/// Seam over the clock notifications (parity A5), so strategies and the controller are testable without
/// `UNUserNotificationCenter`.
///
/// ### Contract (for fakes)
/// - `registerCategories()` is synchronous, idempotent, and safe at launch. It registers the Undo,
///   Confirm, and recorded categories. It never requests authorization.
/// - `post(_:)` never requests authorization and never throws. If notifications are not authorized
///   (or posting fails) it logs and returns, and the caller's record is unaffected.
/// - `removeAll()` removes every pending and delivered clock notification, for "delete all data".
/// - Callers: `AttendanceAutoClockController` (auto events) and the worksite switch flow (W2: a manual
///   clock-out of the previous worksite, posted as `.recorded(withUndo: false)`, as on Android).
protocol ClockNotifier: AnyObject {
    func registerCategories()
    func post(_ request: ClockNotificationRequest) async
    func removeAll() async
}

/// Pure construction of the notification categories and content, so they are unit-testable.
nonisolated enum ClockNotificationCatalog {
    static func categories() -> Set<UNNotificationCategory> {
        // Undo and Confirm change the attendance record, so they need the device unlocked.
        let undo = UNNotificationAction(identifier: ClockNotificationIdentifiers.undoAction, title: ClockNotificationContent.undoActionTitle, options: [.authenticationRequired])
        let confirm = UNNotificationAction(identifier: ClockNotificationIdentifiers.confirmAction, title: ClockNotificationContent.confirmActionTitle, options: [.authenticationRequired])
        let dismiss = UNNotificationAction(identifier: ClockNotificationIdentifiers.dismissAction, title: ClockNotificationContent.dismissActionTitle, options: [])
        func category(_ identifier: String, _ actions: [UNNotificationAction]) -> UNNotificationCategory {
            UNNotificationCategory(
                identifier: identifier, actions: actions, intentIdentifiers: [],
                hiddenPreviewsBodyPlaceholder: ClockNotificationContent.hiddenPreviewPlaceholder, options: []
            )
        }
        return [
            category(ClockNotificationIdentifiers.undoCategory, [undo]),
            category(ClockNotificationIdentifiers.confirmCategory, [confirm, dismiss]),
            category(ClockNotificationIdentifiers.recordedCategory, []),
        ]
    }

    static func categoryIdentifier(for kind: ClockNotificationRequest.Kind) -> String {
        switch kind {
        case .recorded(withUndo: true): ClockNotificationIdentifiers.undoCategory
        case .recorded(withUndo: false): ClockNotificationIdentifiers.recordedCategory
        case .confirm: ClockNotificationIdentifiers.confirmCategory
        }
    }

    /// Time-sensitive interruption levels would need an entitlement, so the default level is kept.
    static func content(for request: ClockNotificationRequest) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = ClockNotificationContent.title(for: request)
        content.categoryIdentifier = categoryIdentifier(for: request.kind)
        content.threadIdentifier = request.payload.locationId
        content.userInfo = request.payload.userInfo
        return content
    }

    /// Whether the system will show a notification at this authorization status.
    static func canPost(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }
}

/// `ClockNotifier` over the shared `UNUserNotificationCenter`. Authorization is requested elsewhere, from
/// the permission flow behind `ForegroundGate`; this only reads it.
final class UserNotificationClockNotifier: ClockNotifier {
    private let logger = AppLog.logger("ClockNotifier")

    init() {}

    func registerCategories() {
        UNUserNotificationCenter.current().setNotificationCategories(ClockNotificationCatalog.categories())
    }

    func post(_ request: ClockNotificationRequest) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard ClockNotificationCatalog.canPost(status) else {
            logger.debug("notifications not authorized; not posting")
            return
        }
        let identifier = ClockNotificationIdentifiers.requestIdentifier(
            locationId: request.payload.locationId, type: request.payload.type
        )
        let notification = UNNotificationRequest(
            identifier: identifier, content: ClockNotificationCatalog.content(for: request), trigger: nil
        )
        do {
            try await center.add(notification)
            logger.debug("posted \(request.payload.type.rawValue, privacy: .public) for \(request.worksiteName, privacy: .private)")
        } catch {
            logger.warning("posting failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func removeAll() async {
        let center = UNUserNotificationCenter.current()
        let prefix = "clock."
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let delivered = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(prefix) }
        center.removeDeliveredNotifications(withIdentifiers: delivered)
        logger.debug("removed \(pending.count + delivered.count) clock notification(s)")
    }
}
