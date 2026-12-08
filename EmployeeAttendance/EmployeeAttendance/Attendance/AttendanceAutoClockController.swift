import Combine
import Foundation
import OSLog

/// The hands-off clock engine (parity A3, A6). It consumes `ProximityEvent`s and turns each into an
/// attendance record, with visibility governed by the user's CURRENT preference.
///
/// ### Placement
/// A LAUNCH task (overview section 8). A region event can relaunch the app with no scene, and the
/// departure must still be recorded, so this must not wait for `ForegroundGate`. It posts a notification
/// but never requests authorization, which keeps it launch-safe. `ProximityRepository.events` does not
/// replay (ADR 0001), so it subscribes in `prepare()`, which `AppStartup` calls before any launch task's
/// `run()` starts. Array order in `launchTasks` therefore does not matter.
///
/// ### Rules (match Android)
/// - The preference is read per event (`currentPreference`), never cached.
/// - An event for a target that is not a registered worksite is ignored and logged.
/// - There is no duplicate filter here, as on Android. Duplicates are already absorbed upstream, because
///   `ProximityRepository` emits only on a state change.
/// - Recording is synchronous. Posting is queued in order on a mirror this object owns, so a slow
///   notification never delays or loses the record.
///
/// Errors are logged and never escape. `run()` ends only when cancelled.
final class AttendanceAutoClockController: StartupTask {
    let name = "AttendanceAutoClockController"

    private let events: AnyPublisher<ProximityEvent, Never>
    private let workLocationRepository: any WorkLocationRepository
    private let attendanceRepository: any AttendanceRepository
    private let notifier: any ClockNotifier
    private let settings: any ClockNotificationSettingsStore
    private let now: () -> Date
    private let outbox = BestEffortMirror(label: "ClockNotifications")
    private let logger = AppLog.logger("AutoClock")
    private let eraseGeneration: EraseGeneration
    private var hasStarted = false
    private var subscription: AnyCancellable?

    /// - Parameters:
    ///   - events: `ProximityRepository.events`.
    ///   - now: the clock for event timestamps. Tests control it.
    ///   - eraseGeneration: shared with `DefaultAppDataEraser`, so a post queued before an erase is dropped.
    init(
        events: AnyPublisher<ProximityEvent, Never>,
        workLocationRepository: any WorkLocationRepository,
        attendanceRepository: any AttendanceRepository,
        notifier: any ClockNotifier,
        settings: any ClockNotificationSettingsStore,
        now: @escaping () -> Date = { Date() },
        eraseGeneration: EraseGeneration
    ) {
        self.eraseGeneration = eraseGeneration
        self.events = events
        self.workLocationRepository = workLocationRepository
        self.attendanceRepository = attendanceRepository
        self.notifier = notifier
        self.settings = settings
        self.now = now
    }

    /// Subscribes to the proximity events. Synchronous and idempotent.
    func prepare() {
        guard subscription == nil else { return }
        subscription = events.sink { [weak self] in self?.handle($0) }
    }

    /// Suspends until cancelled (subscribing first if `prepare()` was not called). A second call returns
    /// immediately.
    func run() async throws {
        guard !hasStarted else { return }
        hasStarted = true
        logger.debug("run: consuming proximity events")
        prepare()
        let (idle, continuation) = AsyncStream.makeStream(of: Void.self)
        defer {
            subscription?.cancel()
            subscription = nil
            continuation.finish()
        }
        for await _ in idle {} // Ends when the task is cancelled.
    }

    /// Handles one event. Synchronous from the preference read to the record, so nothing interleaves.
    func handle(_ event: ProximityEvent) {
        guard let worksite = resolve(event.targetId) else {
            logger.warning("no registered worksite for \(event.targetId, privacy: .private); ignoring")
            return
        }
        let preference = settings.currentPreference
        let strategy = ClockNotificationStrategy.forPreference(preference)
        let type: ClockType = switch event {
        case .arrived: .clockIn
        case .departed: .clockOut
        }
        let timestamp = now()
        logger.debug("handle \(type.rawValue, privacy: .public) via \(preference.rawValue, privacy: .public)")
        if strategy.recordsImmediately {
            switch type {
            case .clockIn: attendanceRepository.recordClockIn(locationId: worksite.id, source: .auto, at: timestamp)
            case .clockOut: attendanceRepository.recordClockOut(locationId: worksite.id, source: .auto, at: timestamp)
            }
        }
        guard let notification = strategy.notification else { return }
        let kind: ClockNotificationRequest.Kind = switch notification {
        case let .recorded(withUndo): .recorded(withUndo: withUndo)
        case .confirm: .confirm
        }
        let request = ClockNotificationRequest(
            kind: kind,
            worksiteName: worksite.name,
            payload: ClockNotificationPayload(locationId: worksite.id, type: type, timestamp: timestamp, source: .auto)
        )
        let notifier = notifier
        let generation = eraseGeneration
        let queuedAt = generation.current
        outbox.enqueue {
            // "Delete all data" ran after this was queued: the notification is about erased data.
            guard generation.current == queuedAt else { return }
            await notifier.post(request)
        }
    }

    /// Suspends until queued notifications have been handed to the notifier. For tests.
    func waitForNotifications() async {
        await outbox.waitUntilIdle()
    }

    private func resolve(_ targetId: String) -> WorkLocation? {
        workLocationRepository.currentWorkLocations.first { $0.id == targetId }
            ?? workLocationRepository.currentActiveWorkLocation.flatMap { $0.id == targetId ? $0 : nil }
    }
}
