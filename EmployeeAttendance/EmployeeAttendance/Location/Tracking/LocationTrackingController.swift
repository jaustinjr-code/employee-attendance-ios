import Foundation
import OSLog

/// Decides HOW location tracking runs for the current grant and worksite, and runs the background
/// producer. The one place that encodes the graceful-degradation policy (parity T1, T5).
///
/// - Always with an active worksite: starts the background session and a low-power stream that
///   publishes into `LocationStateRepository`. Status is `foregroundOnly` until the session reports
///   it is active, then `backgroundActive`. **The controller never sets `backgroundActive` itself.**
/// - While Using with an active worksite: runs nothing. Status is `foregroundOnly`, and the
///   foreground collector (owned by the location view model) supplies fixes.
/// - Otherwise: nothing runs and status is `stopped`.
///
/// Must be called only after the app has reached the foreground, because it creates a
/// `CLBackgroundActivitySession` (overview section 8). `LocationFeatureCoordinator` is the caller and
/// is a `foregroundTasks` entry.
///
/// Main-actor isolated. `sync` is synchronous, so two calls never interleave. The background stream
/// task is owned here and cancelled by `stop()`, by leaving the background producer, and by `deinit`.
final class LocationTrackingController {
    private let session: any BackgroundLocationSession
    private let tracker: any LocationTracker
    private let locationState: any LocationStateRepository
    private let backgroundConfig: LocationRequestConfig
    private let logger = AppLog.logger("LocationTrackingController")

    private var producer: LocationProducer = .none
    private var sessionConfirmed = false
    private var streamTask: Task<Void, Never>?
    /// Identifies the current stream task, so a finished task clears only its own slot.
    private var streamGeneration = 0

    init(
        session: any BackgroundLocationSession,
        tracker: any LocationTracker,
        locationState: any LocationStateRepository,
        backgroundConfig: LocationRequestConfig = .background
    ) {
        self.session = session
        self.tracker = tracker
        self.locationState = locationState
        self.backgroundConfig = backgroundConfig
        // The handler lives in the session, which this object owns, so it must not own us back.
        session.onActiveChange = { [weak self] active in self?.sessionActiveChanged(active) }
    }

    deinit {
        // The session is owned by this controller; releasing it invalidates it (see
        // `CoreLocationBackgroundSession.deinit`), which ends the system indicator.
        streamTask?.cancel()
    }

    /// Reconciles the running mode with `permission` and the worksite. Safe to call repeatedly: it
    /// acts only on transitions.
    /// - Returns: which producer should now supply fixes. A caller that owns the foreground collector
    ///   starts it when this is `.foreground` and stops it otherwise.
    @discardableResult
    func sync(permission: LocationPermissionState, hasActiveWorksite: Bool) -> LocationProducer {
        let next = LocationProducer.select(access: permission.accessLevel, hasActiveWorksite: hasActiveWorksite)
        logger.debug("sync: access=\(permission.accessLevel.rawValue, privacy: .public) producer=\(String(describing: next), privacy: .public)")
        producer = next
        switch next {
        case .background:
            startBackground()
        case .foreground, .none:
            stopBackground()
        }
        publishStatus()
        return next
    }

    /// Replaces a background session the OS has not confirmed. Call on every app activation: a session
    /// created while the app was not yet in direct use (the Always grant often arrives mid-alert) can
    /// stay inactive for good, and only a new one can qualify. Does nothing unless the background
    /// producer is selected and unconfirmed, so it is safe to call repeatedly. Also reopens a stream
    /// that ended.
    func revalidate() {
        guard producer == .background else { return }
        if !sessionConfirmed {
            logger.debug("revalidate: replacing unconfirmed session")
            session.stop()
            session.start()
        }
        startStreamIfNeeded()
        publishStatus()
    }

    /// Stops all tracking regardless of permission.
    func stop() {
        logger.debug("stop")
        producer = .none
        stopBackground()
        publishStatus()
    }

    private func startBackground() {
        startStreamIfNeeded()
        session.start()
    }

    private func startStreamIfNeeded() {
        guard streamTask == nil else { return }
        streamGeneration += 1
        let generation = streamGeneration
        let updates = tracker.locationUpdates(config: backgroundConfig)
        let locationState = locationState
        // Holds `self` weakly, so the task cannot keep the controller alive.
        streamTask = Task { [weak self] in
            for await sample in updates {
                locationState.publishLocation(sample)
            }
            self?.streamEnded(generation)
        }
    }

    /// The stream finished on its own (or was cancelled). Clears the slot, but only if no newer stream
    /// replaced it, so the next `sync` or `revalidate` reopens it.
    private func streamEnded(_ generation: Int) {
        guard generation == streamGeneration else { return }
        streamTask = nil
    }

    private func stopBackground() {
        streamGeneration += 1
        streamTask?.cancel()
        streamTask = nil
        session.stop()
        sessionConfirmed = false
    }

    private func sessionActiveChanged(_ active: Bool) {
        guard producer == .background else { return } // a stale callback after leaving the background producer
        sessionConfirmed = active
        publishStatus()
    }

    private func publishStatus() {
        switch producer {
        case .none:
            locationState.updateStatus(.stopped)
        case .foreground:
            locationState.updateStatus(.foregroundOnly)
        case .background:
            locationState.updateStatus(sessionConfirmed ? .backgroundActive : .foregroundOnly)
        }
    }
}
