import Combine
import Foundation
import OSLog

/// App-scoped glue that connects the moving parts of the location feature, so the UI layer does not
/// have to. It reconciles background tracking and the OS region with the current permission and
/// active worksite, and feeds fixes into proximity detection. Port of the Android
/// `LocationFeatureCoordinator`.
///
/// Two pipelines, both started by `run()`:
/// 1. (permission x active worksite) drives `LocationTrackingController` and the `GeofenceRegistrar`.
///    The region is registered only with Always access and an active worksite (parity G5), and
///    cleared otherwise. A new input cancels the reconcile in flight and waits for it to finish before
///    the next starts (Kotlin's `collectLatest`), so `clear()` and `register(_:)` never interleave.
/// 2. (latest fix x active worksite) computes foreground proximity. It covers the While Using case,
///    where no region exists, and is harmless next to the region because `ProximityRepository`
///    dedupes state. With no active worksite it resets proximity.
///
/// ### Placement
/// A `foregroundTasks` entry in `AppStartup` (overview section 8): the controller creates a
/// `CLBackgroundActivitySession`, which must not happen during a background relaunch. The region
/// events themselves are awaited by `GeofenceEventRelay`, a launch task.
///
/// The foreground collector is NOT started here, matching Android, where the coordinator only
/// observes `latestLocation`. `LocationViewModel` owns the collector and starts it when
/// `LocationTrackingController.sync` returns `.foreground`.
///
/// Errors never escape: a registration failure is logged and the feature degrades to foreground
/// proximity (parity G7, N4).
final class LocationFeatureCoordinator: StartupTask {
    let name = "LocationFeatureCoordinator"

    /// What a reconcile is computed from. Equality looks only at what changes the outcome, the access
    /// level and the region geometry, so renaming a worksite or a change in precision does not
    /// reconcile (Kotlin's `distinctUntilChanged`, and it keeps the OS region from being touched).
    private struct Inputs: Equatable, Sendable {
        let permission: LocationPermissionState
        let activeWorkLocation: WorkLocation?

        static func == (lhs: Inputs, rhs: Inputs) -> Bool {
            lhs.permission.accessLevel == rhs.permission.accessLevel
                && lhs.activeWorkLocation?.geofenceTarget() == rhs.activeWorkLocation?.geofenceTarget()
        }
    }

    private let permissionRepository: any LocationPermissionRepository
    private let workLocationRepository: any WorkLocationRepository
    private let trackingController: LocationTrackingController
    private let registrar: any GeofenceRegistrar
    private let locationState: any LocationStateRepository
    private let proximityUpdater: any ProximityUpdater
    private let activation: any AppActivationSignal
    private let currentProximity: () -> ProximityState
    private let currentProximityTargetId: () -> String?
    private let logger = AppLog.logger("LocationFeatureCoordinator")
    private var hasStarted = false

    init(
        permissionRepository: any LocationPermissionRepository,
        workLocationRepository: any WorkLocationRepository,
        trackingController: LocationTrackingController,
        registrar: any GeofenceRegistrar,
        locationState: any LocationStateRepository,
        proximityUpdater: any ProximityUpdater,
        activation: any AppActivationSignal,
        currentProximity: @escaping () -> ProximityState,
        currentProximityTargetId: @escaping () -> String?
    ) {
        self.permissionRepository = permissionRepository
        self.workLocationRepository = workLocationRepository
        self.trackingController = trackingController
        self.registrar = registrar
        self.locationState = locationState
        self.proximityUpdater = proximityUpdater
        self.activation = activation
        self.currentProximity = currentProximity
        self.currentProximityTargetId = currentProximityTargetId
    }

    /// Runs both pipelines until cancelled. A second call returns immediately.
    ///
    /// Everything started here is owned by this call: the subscriptions are cancelled and the
    /// in-flight reconcile is cancelled when it ends, and `AppStartup` owns the task running it.
    func run() async throws {
        guard !hasStarted else {
            logger.debug("run: already started; ignoring")
            return
        }
        hasStarted = true
        logger.debug("run: starting coordination pipelines")

        // Pipeline 2: synchronous, so a fix is committed with no suspension in between.
        let proximityPipeline = Publishers.CombineLatest(
            locationState.latestLocation,
            workLocationRepository.activeWorkLocation
        )
        .sink { [weak self] fix, activeWorkLocation in
            guard let self else { return }
            if let fix, let activeWorkLocation {
                proximityUpdater.onLocation(fix, target: activeWorkLocation.geofenceTarget())
            } else if activeWorkLocation == nil {
                proximityUpdater.reset()
            }
        }

        // Each activation re-checks a session the OS never confirmed (an Always grant can land while
        // the app is inactive). Synchronous, so it cannot interleave with a reconcile's `sync`.
        let activationPipeline = activation.didBecomeActive.sink { [weak self] in
            self?.revalidateIfBackgroundStillSelected()
        }

        // Pipeline 1. Only the newest unprocessed input matters, hence a buffer of one.
        let (inputs, continuation) = AsyncStream.makeStream(of: Inputs.self, bufferingPolicy: .bufferingNewest(1))
        let reconcilePipeline = Publishers.CombineLatest(
            permissionRepository.permission,
            workLocationRepository.activeWorkLocation
        )
        .map { Inputs(permission: $0, activeWorkLocation: $1) }
        .removeDuplicates()
        .sink { continuation.yield($0) }

        var inFlight: Task<Void, Never>?
        // Cancelling on exit does not await the reconcile: it only touches the registrar and the
        // controller, both of which tolerate a trailing call, and nothing waits on its result.
        defer {
            proximityPipeline.cancel()
            activationPipeline.cancel()
            reconcilePipeline.cancel()
            continuation.finish()
            inFlight?.cancel()
        }

        for await input in inputs {
            inFlight?.cancel()
            await inFlight?.value // The old run finishes (or notices cancellation) before the next begins.
            inFlight = Task { await self.reconcile(input) }
        }
    }

    /// The controller's producer is the one chosen by the last `sync`. A permission or worksite change
    /// can land before the reconcile that acts on it, so recompute the producer from the current inputs
    /// and do no work unless it is still `.background` (Minor 4).
    private func revalidateIfBackgroundStillSelected() {
        let producer = LocationProducer.select(
            access: permissionRepository.currentPermission.accessLevel,
            hasActiveWorksite: workLocationRepository.currentActiveWorkLocation != nil
        )
        guard producer == .background else { return }
        trackingController.revalidate()
    }

    private func reconcile(_ input: Inputs) async {
        let activeWorkLocation = input.activeWorkLocation
        logger.debug("reconcile: access=\(input.permission.accessLevel.rawValue, privacy: .public) location=\(activeWorkLocation?.id ?? "none", privacy: .private)")
        trackingController.sync(permission: input.permission, hasActiveWorksite: activeWorkLocation != nil)
        guard !Task.isCancelled else { return }

        // A region needs background access to be useful, and a worksite to watch. Otherwise make
        // sure none lingers (parity G5).
        do {
            if input.permission.supportsBackgroundTracking, let activeWorkLocation {
                let target = activeWorkLocation.geofenceTarget()
                // The proximity state describes one target, the one it was last committed for. Only
                // for that target does it seed the OS state; for any other it says nothing. Checking
                // the id also covers the first registration of a run, where the persisted state may
                // belong to a worksite that is no longer active.
                let known = currentProximityTargetId() == target.id ? currentProximity() : ProximityState.unknown
                try await registrar.register(target, proximity: known)
            } else {
                await registrar.clear()
            }
        } catch {
            // Region monitoring can be unavailable; degrade to foreground proximity (parity G7, N4).
            logger.warning("region reconciliation failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
