import CoreLocation
import Foundation
import OSLog

/// An OS region transition for a registered target (parity G5, G6).
nonisolated enum GeofenceTransition: Sendable, Equatable {
    /// The user is inside the region. Also the initial report at registration when already inside (G6).
    case entered(targetId: String)
    case exited(targetId: String)

    var targetId: String {
        switch self {
        case let .entered(targetId), let .exited(targetId):
            targetId
        }
    }

    /// The proximity state this transition commits.
    var proximityState: ProximityState {
        switch self {
        case .entered: .inside
        case .exited: .outside
        }
    }
}

/// Why OS region monitoring could not be set up. The coordinator catches every error, so this only
/// shapes the log line.
nonisolated enum GeofenceRegistrationError: Error, Equatable {
    /// The device or the user's settings do not allow region monitoring.
    case monitoringUnavailable
}

extension CLMonitor.Event.State {
    /// Whether the OS has dropped the condition. `.unmonitored` exists from iOS 17.2, so on 17.0 and 17.1
    /// no record can be in that state.
    nonisolated var isUnmonitored: Bool {
        if #available(iOS 17.2, *) { self == .unmonitored } else { false }
    }
}

/// What `RegionMonitor.register` must do to leave exactly `target` monitored. Pure, so the idempotence
/// rule is unit-testable without `CLMonitor`.
nonisolated struct RegionRegistrationPlan: Sendable, Equatable {
    /// Geometry tolerance. A `CLMonitor` record can round-trip a `Double` with a tiny error, and a
    /// replace would reset the OS's belief about inside or outside (Minor 5).
    static let coordinateEpsilonDegrees = 1e-7
    static let radiusEpsilonMeters = 0.01

    /// A monitored condition's identity, geometry, and last known state.
    struct Existing: Sendable, Equatable {
        let id: String
        let latitude: Double
        let longitude: Double
        let radiusMeters: Double
        /// The state of the condition's last event. `.unmonitored` means the OS dropped the condition,
        /// so a same-geometry record is not actually watching and must be replaced (Minor 2).
        let state: CLMonitor.Event.State

        init(id: String, latitude: Double, longitude: Double, radiusMeters: Double, state: CLMonitor.Event.State = .unknown) {
            self.id = id
            self.latitude = latitude
            self.longitude = longitude
            self.radiusMeters = radiusMeters
            self.state = state
        }
    }

    /// Identifiers to remove before anything is added.
    let remove: [String]
    /// Whether `target` must be added. False when it is already monitored unchanged.
    let add: Bool

    static func plan(existing: [Existing], target: GeofenceTarget) -> RegionRegistrationPlan {
        var remove = existing.filter { $0.id != target.id }.map(\.id)
        let current = existing.first { $0.id == target.id }
        // A NaN (an unreadable condition) fails every comparison, so it is never unchanged.
        let unchanged = current.map {
            !$0.state.isUnmonitored
                && abs($0.latitude - target.latitude) <= coordinateEpsilonDegrees
                && abs($0.longitude - target.longitude) <= coordinateEpsilonDegrees
                && abs($0.radiusMeters - target.radiusMeters) <= radiusEpsilonMeters
        } ?? false
        if let current, !unchanged { remove.append(current.id) } // Geometry changed: replace it.
        return RegionRegistrationPlan(remove: remove, add: !unchanged)
    }
}

/// Seam over OS region registration, so the reconcile policy in `LocationFeatureCoordinator` and the
/// event delivery into `ProximityRepository` are unit-testable without `CLMonitor`.
///
/// Holds at most ONE region at any time (parity G8, overview section 8). Implemented by
/// `RegionMonitor` in production.
protocol GeofenceRegistrar: AnyObject {
    /// Makes this registrar monitor only `target` (G8). Idempotent: when `target` is already monitored
    /// with the same center and radius it is left alone, because re-adding it would reset the OS's
    /// belief about inside or outside and could swallow a pending departure. Anything else is removed.
    /// An already-inside user is reported through `events()` as `entered` (G6).
    /// - Parameter proximity: what the app currently believes about `target`. Seeds the OS state of a
    ///   freshly added region, so a user the app knows is inside does not get a spurious exit.
    /// - Throws: when the region cannot be monitored. The caller degrades to foreground proximity.
    func register(_ target: GeofenceTarget, proximity: ProximityState) async throws

    /// Removes every region. Safe to call when none is registered.
    func clear() async

    /// Opens the underlying monitor (under its fixed name) and delivers its transitions until the
    /// consumer stops iterating. Call it during launch: after a background relaunch for a region event
    /// the event is delivered only to a monitor that has been reopened (overview section 8, A6).
    /// Intended for a single consumer.
    func events() -> AsyncStream<GeofenceTransition>
}

/// `GeofenceRegistrar` over `CLMonitor` (ADR 0003).
///
/// `CLMonitor` is its own actor. This class awaits its `events` from a task owned by the returned
/// stream's consumer, and the consumer commits each transition on the main actor.
final class RegionMonitor: GeofenceRegistrar {
    /// The fixed monitor name. Conditions persist under it across launches, and reopening it is what
    /// lets a relaunch deliver a pending event.
    static let monitorName = "work_location_region"

    private let logger = AppLog.logger("RegionMonitor")
    private let isMonitoringAvailable: () -> Bool
    /// One shared open: `CLMonitor` allows a single live instance per name, and a second open would
    /// invalidate the first. Lazy and synchronous, so two callers can never both create it.
    private lazy var opening = Task { await CLMonitor(Self.monitorName) }

    /// - Parameter isMonitoringAvailable: whether the device supports region monitoring right now.
    init(
        isMonitoringAvailable: @escaping () -> Bool = {
            CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)
        }
    ) {
        self.isMonitoringAvailable = isMonitoringAvailable
    }

    func register(_ target: GeofenceTarget, proximity: ProximityState) async throws {
        guard isMonitoringAvailable() else {
            logger.warning("region monitoring unavailable")
            throw GeofenceRegistrationError.monitoringUnavailable
        }
        let monitor = await opening.value
        // Conditions persist across launches, so this also sees what a previous launch registered.
        var existing: [RegionRegistrationPlan.Existing] = []
        for identifier in await monitor.identifiers {
            guard let record = await monitor.record(for: identifier),
                  let circle = record.condition as? CLMonitor.CircularGeographicCondition else {
                existing.append(.init(id: identifier, latitude: .nan, longitude: .nan, radiusMeters: .nan))
                continue // Not a circle we created: never equal to a target, so it is removed.
            }
            existing.append(.init(
                id: identifier,
                latitude: circle.center.latitude,
                longitude: circle.center.longitude,
                radiusMeters: circle.radius,
                state: record.lastEvent.state
            ))
        }
        let plan = RegionRegistrationPlan.plan(existing: existing, target: target)
        for identifier in plan.remove {
            await monitor.remove(identifier)
        }
        guard plan.add else {
            logger.debug("region \(target.id, privacy: .private) already monitored; left untouched")
            return
        }
        let condition = CLMonitor.CircularGeographicCondition(
            center: CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude),
            radius: target.radiusMeters
        )
        // Seed from what the app believes. If that is wrong the monitor corrects it with an event (G6).
        await monitor.add(condition, identifier: target.id, assuming: proximity == .inside ? .satisfied : .unsatisfied)
        logger.debug("registered region \(target.id, privacy: .private) at \(target.latitude, privacy: .private),\(target.longitude, privacy: .private) r=\(target.radiusMeters, privacy: .private)m")
    }

    func clear() async {
        await removeAll(from: await opening.value)
        logger.debug("cleared regions")
    }

    func events() -> AsyncStream<GeofenceTransition> {
        let (stream, continuation) = AsyncStream.makeStream(of: GeofenceTransition.self)
        let logger = logger
        let opening = opening
        // Owned by the stream: cancelled when the consumer stops iterating (`onTermination`).
        let pump = Task {
            let monitor = await opening.value
            do {
                for try await event in await monitor.events {
                    switch event.state {
                    case .satisfied:
                        continuation.yield(.entered(targetId: event.identifier))
                    case .unsatisfied:
                        continuation.yield(.exited(targetId: event.identifier))
                    case .unmonitored:
                        logger.warning("region \(event.identifier, privacy: .private) is not being monitored")
                    default:
                        break // `.unknown`: no information yet.
                    }
                }
            } catch is CancellationError {
                logger.debug("region events cancelled")
            } catch {
                logger.error("region events ended: \(error.localizedDescription, privacy: .public)")
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in pump.cancel() }
        return stream
    }

    /// Removes every condition under the monitor's name, including ones persisted by a previous
    /// launch, so exactly one can exist after the next `add` (G8).
    private func removeAll(from monitor: CLMonitor) async {
        for identifier in await monitor.identifiers {
            await monitor.remove(identifier)
        }
    }
}
