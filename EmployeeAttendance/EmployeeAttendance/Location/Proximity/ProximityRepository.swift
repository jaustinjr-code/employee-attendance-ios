import Combine
import CoreLocation
import Foundation
import OSLog

/// App-scoped source of truth for the user's proximity to the active worksite. Two producers feed it:
///
/// - OS region monitoring calls `onGeofenceTransition(targetId:state:)` (background path).
/// - Foreground tracking calls `onLocation(_:target:)` with each `LocationSample`, and this class computes the
///   transition itself with `ProximityCalculator`.
///
/// Both converge here, so consumers see one `proximity` state and one `events` stream regardless of
/// which producer is running.
///
/// ### Isolation
/// Main-actor isolated. Both producers reach it on the main actor, so a commit is atomic as long as
/// there is no `await` between reading the state and writing the new one. Nothing in this class
/// suspends. That is the Swift form of Android's `@Synchronized` (overview section 6).
///
/// ### Single active target
/// This class holds ONE global state, not per-target state, even though every event carries a
/// `targetId`. That is safe only because `LocationFeatureCoordinator` registers exactly one active
/// worksite at a time (overview section 8). An exit for target B while inside target A would flip
/// the global state and fire a spurious `departed(B)`. Monitoring more than one region at once
/// requires replacing the single state with the set of target ids currently inside.
final class ProximityRepository: ProximityUpdater {
    /// Current truth. Replays the current value to each new subscriber.
    var proximity: AnyPublisher<ProximityState, Never> { proximitySubject.eraseToAnyPublisher() }

    /// Synchronous read of the current state.
    var currentProximity: ProximityState { proximitySubject.value }

    /// Transitions. No replay: a subscriber that arrives late misses earlier events (ADR 0001), so
    /// the auto clock controller must subscribe during launch.
    var events: AnyPublisher<ProximityEvent, Never> { eventsSubject.eraseToAnyPublisher() }

    private let store: any ProximityStateStore
    private let exitBufferMeters: Double
    private let proximitySubject: CurrentValueSubject<ProximityState, Never>
    private let eventsSubject = PassthroughSubject<ProximityEvent, Never>()
    private var lastTargetId: String?
    private let logger = AppLog.logger("ProximityRepository")
    /// The write-skip latch lives in `SecureProximityStateStore`, so only this helper's subscription
    /// half is used (`watch`; its own `canPersist` is never read). The subscription exists only while
    /// the store is degraded.
    private let degraded: DegradedPersistence

    /// The id of the target the current `proximity` state belongs to, or `nil` if none has been
    /// committed. `LocationFeatureCoordinator` seeds the OS region with `currentProximity` only when this
    /// equals the target being registered, because the state describes no other target.
    var currentProximityTargetId: String? { lastTargetId }

    /// Seeds from the persisted state, so a region exit delivered to a freshly relaunched process
    /// still sees the previous `inside` and emits `departed` instead of swallowing it.
    init(
        store: any ProximityStateStore,
        exitBufferMeters: Double = ProximityCalculator.defaultExitBufferMeters,
        protectedData: any ProtectedDataSignal = UIApplicationProtectedDataSignal()
    ) {
        self.store = store
        self.exitBufferMeters = exitBufferMeters
        self.proximitySubject = CurrentValueSubject(store.load())
        self.lastTargetId = store.loadTargetId()
        self.degraded = DegradedPersistence(protectedData: protectedData)
        logger.debug("seeded from store: state=\(self.proximitySubject.value.rawValue, privacy: .public)")
        // Subscribe only while degraded, like the other repositories.
        if store.isDegraded {
            degraded.watch { [weak self] in self?.reseed() }
        }
    }

    /// Reconciles with the store after it was unreadable at construction. Does nothing when the store
    /// was never degraded or is still unreadable.
    ///
    /// **Merge rule:** whatever was committed in memory while degraded wins, because it is newer than
    /// disk, and is written back. If nothing was committed, the persisted state is adopted silently
    /// (no event), so the next exit still emits `departed`. One extra rule closes the missed-departure
    /// window (parity G4): disk says `inside`, memory says `outside` for the same target, so the user
    /// left while we could not read, and `departed` is emitted now. Synchronous end to end.
    func reseed() {
        guard let persisted = store.recoverIfDegraded() else { return }
        degraded.recover()
        let memory = proximitySubject.value
        guard memory != .unknown || lastTargetId != nil else {
            lastTargetId = persisted.targetId
            if persisted.state != .unknown { proximitySubject.send(persisted.state) }
            logger.debug("reseed: adopted \(persisted.state.rawValue, privacy: .public)")
            return
        }
        if persisted.state == .inside, memory == .outside, let targetId = lastTargetId, persisted.targetId == targetId {
            eventsSubject.send(.departed(targetId: targetId))
        }
        store.save(state: memory, targetId: lastTargetId)
        logger.debug("reseed: kept in-memory \(memory.rawValue, privacy: .public)")
    }

    /// Feed from OS region transitions (background path).
    func onGeofenceTransition(targetId: String, state: ProximityState) {
        clearStaleStateIfTargetChanged(to: targetId)
        setState(state, targetId: targetId)
    }

    /// Feed from the foreground location stream. Computes the transition with hysteresis.
    func onLocation(_ sample: LocationSample, target: GeofenceTarget) {
        clearStaleStateIfTargetChanged(to: target.id)
        let distance = ProximityCalculator.distanceMeters(from: sample.coordinate, to: target)
        let next = ProximityCalculator.evaluate(
            current: proximitySubject.value,
            distanceMeters: distance,
            radiusMeters: target.radiusMeters,
            exitBufferMeters: exitBufferMeters
        )
        logger.debug("onLocation: distance=\(distance, privacy: .private)m -> \(next.rawValue, privacy: .public)")
        setState(next, targetId: target.id)
    }

    /// Clears proximity, for example when tracking stops or no target is registered. Emits
    /// `departed` if the state being cleared was `inside`: leaving a worksite by de-registering it is
    /// still a departure.
    func reset() {
        let previous = proximitySubject.value
        guard previous != .unknown else { return }
        let departedFrom = lastTargetId
        proximitySubject.send(.unknown)
        store.save(state: .unknown, targetId: departedFrom)
        logger.debug("reset: \(previous.rawValue, privacy: .public) -> unknown")
        if previous == .inside, let departedFrom {
            eventsSubject.send(.departed(targetId: departedFrom))
        }
    }

    /// When the watched target changes (the user switched active worksite), any prior state belonged
    /// to the OLD target and must not carry over. Otherwise evaluating the new target from a stale
    /// `inside` would emit a transition tagged with the NEW id (a `departed` for the worksite you
    /// just switched TO). Clearing to `unknown` lets the new target start from a clean slate.
    ///
    /// No event is emitted: clocking out of the previous worksite on a switch is handled explicitly
    /// by the switch flow, and emitting here would double-count.
    private func clearStaleStateIfTargetChanged(to newTargetId: String) {
        guard let oldTarget = lastTargetId, newTargetId != oldTarget else { return }
        if proximitySubject.value != .unknown {
            logger.debug("target changed; clearing stale proximity")
            proximitySubject.send(.unknown)
            store.save(state: .unknown, targetId: oldTarget)
        }
    }

    /// Read-modify-write over the state plus event emission. Synchronous end to end.
    private func setState(_ next: ProximityState, targetId: String) {
        let previous = proximitySubject.value
        guard next != previous else { return }
        proximitySubject.send(next)
        lastTargetId = targetId
        store.save(state: next, targetId: targetId)
        logger.debug("state: \(previous.rawValue, privacy: .public) -> \(next.rawValue, privacy: .public)")
        switch next {
        case .inside:
            eventsSubject.send(.arrived(targetId: targetId))
        case .outside:
            // Only a genuine inside -> outside move is a departure. Leaving unknown is not.
            if previous == .inside {
                eventsSubject.send(.departed(targetId: targetId))
            }
        case .unknown:
            break
        }
    }
}
