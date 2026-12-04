import Foundation
import OSLog
import UserNotifications

/// Acts on the user's response to a clock notification (parity A5). Main-actor, synchronous, and free of
/// `UserNotifications` types, so it is unit-testable. `ClockNotificationDelegate` feeds it.
///
/// - Undo: `AttendanceRepository.undoLast(locationId:)`, but only if the worksite's latest event still
///   has the payload's type and timestamp. If the user has clocked since, Undo would remove the wrong
///   event, so it is a logged no-op. (A deliberate improvement over Android.)
/// - Confirm: records the payload's clock event with source `auto`, at the TAP time (`now`), as Android
///   does. The payload's own timestamp is the arrival or departure time, which the user did not confirm.
///   Confirm for a worksite that no longer exists is a logged no-op (also an improvement over Android).
/// - Dismiss, the default tap, and any unknown action: nothing.
/// - A missing or malformed payload: nothing, logged.
final class ClockActionHandler {
    /// Events are stored to the millisecond, so a payload timestamp can differ from a reloaded event by
    /// up to that much.
    static let timestampToleranceSeconds = 0.002

    private let attendanceRepository: any AttendanceRepository
    private let workLocationRepository: any WorkLocationRepository
    private let now: () -> Date
    private let logger = AppLog.logger("ClockAction")

    /// - Parameter now: the clock for a Confirm tap. Tests control it.
    init(
        attendanceRepository: any AttendanceRepository,
        workLocationRepository: any WorkLocationRepository,
        now: @escaping () -> Date = { Date() }
    ) {
        self.attendanceRepository = attendanceRepository
        self.workLocationRepository = workLocationRepository
        self.now = now
    }

    /// - Parameters:
    ///   - actionIdentifier: the tapped action's identifier (`ClockNotificationIdentifiers`).
    ///   - payload: the notification's payload, or `nil` if it could not be read.
    func handle(actionIdentifier: String, payload: ClockNotificationPayload?) {
        switch actionIdentifier {
        case ClockNotificationIdentifiers.undoAction:
            guard let payload else { return logMalformed() }
            let latest = attendanceRepository.currentAttendance[payload.locationId]?.latestEvent
            guard let latest, latest.type == payload.type,
                  abs(latest.timestamp.timeIntervalSince(payload.timestamp)) <= Self.timestampToleranceSeconds else {
                logger.notice("undo skipped: the latest event is no longer the notified one")
                return
            }
            logger.debug("undo \(payload.type.rawValue, privacy: .public) for \(payload.locationId, privacy: .private)")
            attendanceRepository.undoLast(locationId: payload.locationId)
        case ClockNotificationIdentifiers.confirmAction:
            guard let payload else { return logMalformed() }
            guard workLocationRepository.currentWorkLocations.contains(where: { $0.id == payload.locationId }) else {
                logger.notice("confirm skipped: the worksite no longer exists")
                return
            }
            logger.debug("confirm \(payload.type.rawValue, privacy: .public) for \(payload.locationId, privacy: .private)")
            let tapped = now()
            switch payload.type {
            case .clockIn:
                attendanceRepository.recordClockIn(locationId: payload.locationId, source: .auto, at: tapped)
            case .clockOut:
                attendanceRepository.recordClockOut(locationId: payload.locationId, source: .auto, at: tapped)
            }
        default:
            logger.debug("ignoring action \(actionIdentifier, privacy: .public)")
        }
    }

    private func logMalformed() {
        logger.warning("clock notification payload missing or malformed; doing nothing")
    }
}

/// The `UNUserNotificationCenterDelegate` for clock notifications. It is `nonisolated` because the system
/// calls it off the main actor: it extracts a `Sendable` payload and hops to the main actor to run
/// `ClockActionHandler`.
///
/// ### Installing (launch contract)
/// The center holds its delegate WEAKLY, so the owner (`AppContainer`) must keep this object alive for the
/// process. `AppDelegate.application(_:didFinishLaunchingWithOptions:)` must call `install()` and
/// `ClockNotifier.registerCategories()` before returning, so an action tap that relaunches the app is
/// delivered. Neither requests authorization. Do not call them under unit tests.
nonisolated final class ClockNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    private let handler: ClockActionHandler

    init(handler: ClockActionHandler) {
        self.handler = handler
        super.init()
    }

    /// Makes this the center's delegate. Does not request authorization.
    @MainActor
    func install(on center: UNUserNotificationCenter = .current()) {
        center.delegate = self
    }

    /// Shows a banner even while the app is in the foreground.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionIdentifier = response.actionIdentifier
        let payload = ClockNotificationPayload(userInfo: response.notification.request.content.userInfo)
        await handler.handle(actionIdentifier: actionIdentifier, payload: payload)
    }
}
