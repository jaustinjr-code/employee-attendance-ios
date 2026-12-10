import Combine
import Foundation
import OSLog

/// Keeps significant-change monitoring armed from LAUNCH, with no scene (parity T3, A6, N3).
///
/// iOS relaunches a terminated app for a significant-change fix, but delivers it only if the app creates a
/// location manager and calls `startMonitoringSignificantLocationChanges()` again during that launch. The
/// coordinator that normally does this waits for the foreground gate, which a no-scene relaunch never
/// reaches, so this launch task syncs the controller on its own.
///
/// ### The rule
/// It passes the REAL "has an active worksite" to `LocationTrackingController.sync`, so Always with no
/// worksite never starts monitoring (otherwise every ~500 m move would relaunch the app for nothing). The
/// one exception is while the worksite store is degraded: after a reboot the worksites are unreadable until
/// first unlock, so "no worksite" may be false, and the task assumes there is one. When the reseeder
/// recovers the store, the republished worksites re-sync and monitoring stops if there really is none.
///
/// `prepare()` applies the rule once, synchronously at launch. `run()` owns a subscription to the same
/// inputs and re-applies it on every change, until cancelled. The coordinator uses the same inputs and
/// `sync` only acts on transitions, so the two never fight.
///
/// It deliberately does NOT move the coordinator to launch: a launch-time region reconcile would see "no
/// worksite" on a locked boot and clear the monitored region and reset proximity.
///
/// It never requests authorization (it reads the current grant), so it is safe at launch.
final class TrackingLaunchTask: StartupTask {
    let name = "TrackingLaunchTask"

    private let trackingController: LocationTrackingController
    private let permissionRepository: any LocationPermissionRepository
    private let workLocationRepository: any WorkLocationRepository
    private let logger = AppLog.logger("TrackingLaunchTask")

    init(
        trackingController: LocationTrackingController,
        permissionRepository: any LocationPermissionRepository,
        workLocationRepository: any WorkLocationRepository
    ) {
        self.trackingController = trackingController
        self.permissionRepository = permissionRepository
        self.workLocationRepository = workLocationRepository
    }

    /// Starts (or leaves stopped) the monitor synchronously, before any launch task's `run()`.
    func prepare() {
        apply(permission: permissionRepository.currentPermission, activeWorksite: workLocationRepository.currentActiveWorkLocation)
    }

    /// Re-applies the rule whenever the grant or the active worksite changes, until cancelled.
    func run() async throws {
        let subscription = Publishers.CombineLatest(
            permissionRepository.permission,
            workLocationRepository.activeWorkLocation
        )
        .sink { [weak self] permission, active in self?.apply(permission: permission, activeWorksite: active) }
        let (idle, continuation) = AsyncStream.makeStream(of: Void.self)
        defer {
            subscription.cancel()
            continuation.finish()
        }
        for await _ in idle {} // Ends when the task is cancelled.
    }

    private func apply(permission: LocationPermissionState, activeWorksite: WorkLocation?) {
        // While the store is unreadable an empty list proves nothing, so assume a worksite exists.
        let hasActiveWorksite = activeWorksite != nil || workLocationRepository.isDegraded
        let producer = trackingController.sync(permission: permission, hasActiveWorksite: hasActiveWorksite)
        logger.debug("launch sync: producer=\(String(describing: producer), privacy: .public) degraded=\(self.workLocationRepository.isDegraded, privacy: .public)")
    }
}
