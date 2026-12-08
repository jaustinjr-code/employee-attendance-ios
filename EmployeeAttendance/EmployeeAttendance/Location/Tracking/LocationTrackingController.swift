import Foundation
import OSLog

/// Decides HOW location tracking runs for the current grant and worksite, and runs the background
/// producer. The one place that encodes the graceful-degradation policy (parity T1, T5).
///
/// - Always with an active worksite: starts significant-change monitoring (`SignificantLocationMonitor`),
///   whose fixes publish into `LocationStateRepository`. Status is `backgroundActive` once monitoring is
///   running, or `foregroundOnly` if the device cannot monitor.
/// - While Using with an active worksite: runs nothing here. Status is `foregroundOnly`, and the
///   foreground collector (owned by the location view model) supplies fixes.
/// - Otherwise: nothing runs and status is `stopped`.
///
/// There is no session to confirm, so (unlike the earlier `CLBackgroundActivitySession` design) the
/// status is decided by policy and the monitor's own answer, never by an asynchronous diagnostic.
///
/// Called at launch, before the foreground gate, by `TrackingLaunchTask` (so a no-scene relaunch for a
/// significant-change fix re-arms the monitor), and again by `LocationFeatureCoordinator` once the app
/// reaches the foreground. Neither requests authorization, and `sync` only acts on transitions.
///
/// Main-actor isolated. `sync` is synchronous, so two calls never interleave.
final class LocationTrackingController {
    private let monitor: any SignificantLocationMonitor
    private let locationState: any LocationStateRepository
    private let logger = AppLog.logger("LocationTrackingController")

    private var producer: LocationProducer = .none
    private var isMonitoring = false

    init(monitor: any SignificantLocationMonitor, locationState: any LocationStateRepository) {
        self.monitor = monitor
        self.locationState = locationState
        // The handler lives in the monitor, which this object owns, so it must not own us back.
        monitor.onLocation = { [weak self, locationState] sample in
            guard self?.producer == .background else { return } // A stale fix after leaving the producer.
            locationState.publishLocation(sample)
        }
    }

    /// Reconciles the running mode with `permission` and the worksite. Safe to call repeatedly: it acts
    /// only on transitions.
    /// - Returns: which producer should now supply fixes. A caller that owns the foreground collector
    ///   starts it when this is `.foreground` and stops it otherwise.
    @discardableResult
    func sync(permission: LocationPermissionState, hasActiveWorksite: Bool) -> LocationProducer {
        let next = LocationProducer.select(access: permission.accessLevel, hasActiveWorksite: hasActiveWorksite)
        logger.debug("sync: access=\(permission.accessLevel.rawValue, privacy: .public) producer=\(String(describing: next), privacy: .public)")
        producer = next
        switch next {
        case .background:
            isMonitoring = monitor.start()
        case .foreground, .none:
            stopMonitoring()
        }
        publishStatus()
        return next
    }

    /// Stops all tracking regardless of permission.
    func stop() {
        logger.debug("stop")
        producer = .none
        stopMonitoring()
        publishStatus()
    }

    private func stopMonitoring() {
        monitor.stop()
        isMonitoring = false
    }

    private func publishStatus() {
        switch producer {
        case .none:
            locationState.updateStatus(.stopped)
        case .foreground:
            locationState.updateStatus(.foregroundOnly)
        case .background:
            locationState.updateStatus(isMonitoring ? .backgroundActive : .foregroundOnly)
        }
    }
}
