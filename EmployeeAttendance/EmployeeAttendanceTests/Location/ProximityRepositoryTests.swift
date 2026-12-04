import Combine
import CoreLocation
import Testing
@testable import EmployeeAttendance

@MainActor
struct ProximityRepositoryTests {
    @MainActor private final class EventLog {
        var events: [ProximityEvent] = []
        var cancellable: AnyCancellable?
        init(_ repo: ProximityRepository) {
            cancellable = repo.events.sink { [weak self] in self?.events.append($0) }
        }
    }

    @Test func enteringEmitsArrivedAndUpdatesState() {
        let repo = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(repo)

        repo.onGeofenceTransition(targetId: "t1", state: .inside)

        #expect(repo.currentProximity == .inside)
        #expect(log.events == [.arrived(targetId: "t1")])
    }

    @Test func insideThenOutsideEmitsDeparted() {
        let repo = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(repo)

        repo.onGeofenceTransition(targetId: "t1", state: .inside)
        repo.onGeofenceTransition(targetId: "t1", state: .outside)

        #expect(log.events == [.arrived(targetId: "t1"), .departed(targetId: "t1")])
    }

    @Test func repeatedSameStateDoesNotReEmit() {
        let repo = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(repo)

        repo.onGeofenceTransition(targetId: "t1", state: .inside)
        repo.onGeofenceTransition(targetId: "t1", state: .inside)

        #expect(log.events == [.arrived(targetId: "t1")])
    }

    @Test func unknownToOutsideEmitsNothing() {
        let repo = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(repo)

        repo.onGeofenceTransition(targetId: "t1", state: .outside)

        #expect(log.events.isEmpty)
        #expect(repo.currentProximity == .outside)
    }

    /// The relaunch case. Do not delete (testing playbook): the store says `inside`, a fresh
    /// repository is built, and an exit must still be a departure.
    @Test func exitAfterRelaunchSeededInsideStillEmitsDeparted() {
        let repo = ProximityRepository(store: FakeProximityStateStore(state: .inside, targetId: "t1"))
        let log = EventLog(repo)

        repo.onGeofenceTransition(targetId: "t1", state: .outside)

        #expect(log.events == [.departed(targetId: "t1")])
    }

    @Test func relaunchThroughRealSecureStoreRestoresInside() {
        let secure = InMemorySecureStore()
        let first = ProximityRepository(store: SecureProximityStateStore(store: secure))
        first.onGeofenceTransition(targetId: "t1", state: .inside)

        let second = ProximityRepository(store: SecureProximityStateStore(store: secure))
        let log = EventLog(second)
        #expect(second.currentProximity == .inside)
        second.onGeofenceTransition(targetId: "t1", state: .outside)

        #expect(log.events == [.departed(targetId: "t1")])
    }

    @Test func resetFromInsideEmitsDepartedAndClearsState() {
        let store = FakeProximityStateStore()
        let repo = ProximityRepository(store: store)
        let log = EventLog(repo)

        repo.onGeofenceTransition(targetId: "t1", state: .inside)
        repo.reset()

        #expect(repo.currentProximity == .unknown)
        #expect(log.events.contains(.departed(targetId: "t1")))
        #expect(store.state == .unknown)
    }

    @Test func resetFromNonInsideEmitsNothing() {
        let repo = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(repo)

        repo.onGeofenceTransition(targetId: "t1", state: .outside)
        repo.reset()

        #expect(log.events.isEmpty)
        #expect(repo.currentProximity == .unknown)
    }

    @Test func switchingTargetWhileInsideDoesNotEmitDepartedForNewTarget() {
        let repo = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(repo)

        repo.onGeofenceTransition(targetId: "A", state: .inside)
        repo.onGeofenceTransition(targetId: "B", state: .outside)

        #expect(log.events == [.arrived(targetId: "A")])
        #expect(repo.currentProximity == .outside)
    }

    @Test func committedTransitionIsPersisted() {
        let store = FakeProximityStateStore()
        let repo = ProximityRepository(store: store)

        repo.onGeofenceTransition(targetId: "t1", state: .inside)

        #expect(store.state == .inside)
        #expect(store.targetId == "t1")
    }

    @Test func publisherReplaysCurrentValueToLateSubscriber() {
        let repo = ProximityRepository(store: FakeProximityStateStore())
        repo.onGeofenceTransition(targetId: "t1", state: .inside)

        var seen: [ProximityState] = []
        let cancellable = repo.proximity.sink { seen.append($0) }
        withExtendedLifetime(cancellable) {}

        #expect(seen == [.inside])
    }

    @Test func eventsAreNotReplayedToLateSubscriber() {
        let repo = ProximityRepository(store: FakeProximityStateStore())
        repo.onGeofenceTransition(targetId: "t1", state: .inside)

        let log = EventLog(repo)

        #expect(log.events.isEmpty)
    }

    // MARK: Foreground path (real distance math)

    private func fix(_ latitude: Double, _ longitude: Double) -> LocationSample {
        LocationSample(latitude: latitude, longitude: longitude, horizontalAccuracyMeters: 5, timestamp: Date(timeIntervalSince1970: 0))
    }

    @Test func onLocationInsideRadiusArrivesAndLeavingBeyondBufferDeparts() throws {
        let target = try GeofenceTarget(id: "t1", latitude: 37.0, longitude: -122.0, radiusMeters: 100)
        let repo = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(repo)

        repo.onLocation(fix(37.0005, -122.0), target: target) // ~55 m
        repo.onLocation(fix(37.0012, -122.0), target: target) // ~133 m, in the band
        #expect(repo.currentProximity == .inside)
        repo.onLocation(fix(37.002, -122.0), target: target) // ~222 m

        #expect(repo.currentProximity == .outside)
        #expect(log.events == [.arrived(targetId: "t1"), .departed(targetId: "t1")])
    }

    @Test func onLocationForNewTargetClearsStaleState() throws {
        let a = try GeofenceTarget(id: "A", latitude: 37.0, longitude: -122.0, radiusMeters: 100)
        let b = try GeofenceTarget(id: "B", latitude: 38.0, longitude: -122.0, radiusMeters: 100)
        let repo = ProximityRepository(store: FakeProximityStateStore())
        let log = EventLog(repo)

        repo.onLocation(fix(37.0, -122.0), target: a)
        repo.onLocation(fix(37.0, -122.0), target: b)

        #expect(log.events == [.arrived(targetId: "A")])
        #expect(repo.currentProximity == .outside)
    }

    // MARK: Concurrency (adapted from Android's thread tests to main-actor isolation)

    @Test func concurrentIdenticalTransitionsSettleOnThatState() async {
        let store = FakeProximityStateStore()
        let repo = ProximityRepository(store: store)
        let log = EventLog(repo)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<50 {
                group.addTask {
                    for _ in 0..<100 {
                        await repo.onGeofenceTransition(targetId: "t1", state: .inside)
                    }
                }
            }
        }

        #expect(repo.currentProximity == .inside)
        #expect(store.state == repo.currentProximity)
        #expect(log.events == [.arrived(targetId: "t1")])
    }

    @Test func concurrentMixedTransitionsNeverCorruptState() async {
        let store = FakeProximityStateStore()
        let repo = ProximityRepository(store: store)
        let log = EventLog(repo)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    for i in 0..<200 {
                        await repo.onGeofenceTransition(targetId: "t1", state: i % 2 == 0 ? .inside : .outside)
                    }
                }
            }
        }

        #expect([.inside, .outside].contains(repo.currentProximity))
        #expect(store.state == repo.currentProximity)
        // Events must strictly alternate, starting with arrived: no double-emit, none dropped.
        for (index, event) in log.events.enumerated() {
            let expected: ProximityEvent = index % 2 == 0 ? .arrived(targetId: "t1") : .departed(targetId: "t1")
            #expect(event == expected)
        }
    }

    // MARK: Re-seed after an unreadable store

    private func makeDegraded() throws -> (repo: ProximityRepository, store: InMemorySecureStore, signal: FakeProtectedDataSignal, original: Data) {
        let store = InMemorySecureStore()
        let seeding = ProximityRepository(store: SecureProximityStateStore(store: store))
        seeding.onGeofenceTransition(targetId: "t1", state: .inside)
        let original = try #require(store.rawData(forKey: SecureProximityStateStore.key))
        store.setUnavailable(true, forKey: SecureProximityStateStore.key)
        let signal = FakeProtectedDataSignal()
        let repo = ProximityRepository(store: SecureProximityStateStore(store: store))
        signal.drive(repo)
        return (repo, store, signal, original)
    }

    @Test func proximityStateIsNotOverwrittenWhenUnreadable() throws {
        let (degraded, store, _, original) = try makeDegraded()

        degraded.onGeofenceTransition(targetId: "t1", state: .outside)

        #expect(store.rawData(forKey: SecureProximityStateStore.key) == original)
    }

    @Test func reseedWithNothingCommittedAdoptsStoredInsideSilentlySoTheNextExitDeparts() throws {
        let (degraded, store, signal, _) = try makeDegraded()
        let log = EventLog(degraded)
        #expect(degraded.currentProximity == .unknown)

        store.setUnavailable(false, forKey: SecureProximityStateStore.key)
        signal.fire()

        #expect(degraded.currentProximity == .inside)
        #expect(log.events.isEmpty) // adopting is not an arrival
        degraded.onGeofenceTransition(targetId: "t1", state: .outside)
        #expect(log.events == [.departed(targetId: "t1")])
    }

    @Test func reseedAfterAnExitCommittedWhileDegradedEmitsTheMissedDeparture() throws {
        let (degraded, store, signal, _) = try makeDegraded()
        let log = EventLog(degraded)
        degraded.onGeofenceTransition(targetId: "t1", state: .outside) // unknown -> outside: no event

        store.setUnavailable(false, forKey: SecureProximityStateStore.key)
        signal.fire()

        #expect(log.events == [.departed(targetId: "t1")]) // disk said inside, the user has left
        #expect(degraded.currentProximity == .outside)
        let reloaded = ProximityRepository(store: SecureProximityStateStore(store: store))
        #expect(reloaded.currentProximity == .outside) // in-memory state was written back
    }

    @Test func reseedKeepsInMemoryInsideAndEmitsNothingExtra() throws {
        let (degraded, store, signal, _) = try makeDegraded()
        let log = EventLog(degraded)
        degraded.onGeofenceTransition(targetId: "t1", state: .inside)

        store.setUnavailable(false, forKey: SecureProximityStateStore.key)
        signal.fire()

        #expect(log.events == [.arrived(targetId: "t1")])
        #expect(degraded.currentProximity == .inside)
    }

    @Test func reseedWhileStillUnreadableChangesNothing() throws {
        let (degraded, store, signal, original) = try makeDegraded()
        degraded.onGeofenceTransition(targetId: "t1", state: .outside)

        signal.fire()

        #expect(degraded.currentProximity == .outside)
        #expect(store.rawData(forKey: SecureProximityStateStore.key) == original)
    }

    @Test func reseedResetsTheLatchSoLaterTransitionsPersist() throws {
        let (degraded, store, signal, _) = try makeDegraded()
        store.setUnavailable(false, forKey: SecureProximityStateStore.key)
        signal.fire()

        degraded.onGeofenceTransition(targetId: "t1", state: .outside)

        #expect(ProximityRepository(store: SecureProximityStateStore(store: store)).currentProximity == .outside)
    }

    @Test func reseedIsANoOpForAHealthyStore() {
        let store = FakeProximityStateStore(state: .inside, targetId: "t1")
        let signal = FakeProtectedDataSignal()
        let repo = ProximityRepository(store: store)
        signal.drive(repo)

        signal.fire()

        #expect(repo.currentProximity == .inside)
        #expect(store.saveCount == 0)
    }
}
