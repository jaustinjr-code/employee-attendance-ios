import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct GeofenceEventRelayTests {
    @MainActor private final class EventLog {
        var events: [ProximityEvent] = []
        var cancellable: AnyCancellable?
        init(_ repo: ProximityRepository) {
            cancellable = repo.events.sink { [weak self] in self?.events.append($0) }
        }
    }

    private func makeRelay() -> (FakeGeofenceRegistrar, ProximityRepository, EventLog, GeofenceEventRelay) {
        let registrar = FakeGeofenceRegistrar()
        let proximity = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(proximity)
        return (registrar, proximity, log, GeofenceEventRelay(registrar: registrar, proximity: proximity))
    }

    @Test func transitionsMapToProximityStates() {
        #expect(GeofenceTransition.entered(targetId: "a").proximityState == .inside)
        #expect(GeofenceTransition.exited(targetId: "a").proximityState == .outside)
        #expect(GeofenceTransition.entered(targetId: "a").targetId == "a")
        #expect(GeofenceTransition.exited(targetId: "b").targetId == "b")
    }

    @Test func enterAndExitReachProximityRepositoryWithTheirTargetId() async throws {
        let (registrar, proximity, log, relay) = makeRelay()
        registrar.emit(.entered(targetId: "office"))
        registrar.emit(.exited(targetId: "office"))
        registrar.finishEvents()

        try await relay.run()

        #expect(log.events == [.arrived(targetId: "office"), .departed(targetId: "office")])
        #expect(proximity.currentProximity == .outside)
    }

    /// G6: the initial `.satisfied` the monitor reports for an already-inside user is an enter.
    @Test func anInitialEnterCountsAsInside() async throws {
        let (registrar, proximity, log, relay) = makeRelay()
        registrar.emit(.entered(targetId: "office"))
        registrar.finishEvents()

        try await relay.run()

        #expect(proximity.currentProximity == .inside)
        #expect(log.events == [.arrived(targetId: "office")])
    }

    @Test func aDeliveryForANewTargetDoesNotCarryTheOldTargetsState() async throws {
        let (registrar, _, log, relay) = makeRelay()
        registrar.emit(.entered(targetId: "office"))
        registrar.emit(.entered(targetId: "depot"))
        registrar.finishEvents()

        try await relay.run()

        #expect(log.events.last == .arrived(targetId: "depot"))
    }

    @Test func cancellingTheTaskStopsTheRelay() async {
        let (registrar, proximity, _, relay) = makeRelay()
        let task = Task { try await relay.run() }
        task.cancel()
        registrar.emit(.entered(targetId: "office")) // Possibly delivered before cancellation is seen.
        registrar.finishEvents()
        _ = try? await task.value
        // The loop ended either way; what matters is that `run()` returned and did not hang.
        #expect([ProximityState.unknown, .inside].contains(proximity.currentProximity))
    }
}
