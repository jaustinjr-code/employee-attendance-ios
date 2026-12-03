import Foundation
import OSLog

/// The launch task that keeps region events flowing into `ProximityRepository`.
///
/// It must run at launch, not behind the foreground gate: a region event can relaunch the app with no
/// scene, and the event reaches us only if the monitor was reopened and its `events` awaited during
/// that launch (overview section 8, parity A6). The registrar reopens its monitor when `events()` is
/// first iterated.
///
/// Each transition is committed on the main actor with no `await` between reading and writing proximity
/// state (`onGeofenceTransition` is synchronous).
final class GeofenceEventRelay: StartupTask {
    let name = "GeofenceEventRelay"

    private let registrar: any GeofenceRegistrar
    private let proximity: ProximityRepository
    private let logger = AppLog.logger("GeofenceEventRelay")

    init(registrar: any GeofenceRegistrar, proximity: ProximityRepository) {
        self.registrar = registrar
        self.proximity = proximity
    }

    /// Runs until cancelled (the stream ends when the monitor does). `AppStartup` owns the task.
    func run() async throws {
        for await transition in registrar.events() {
            proximity.onGeofenceTransition(targetId: transition.targetId, state: transition.proximityState)
        }
        if !Task.isCancelled {
            // The monitor ended on its own: no further region event can arrive until relaunch.
            logger.warning("region event stream ended; region transitions are no longer delivered")
        }
    }
}
