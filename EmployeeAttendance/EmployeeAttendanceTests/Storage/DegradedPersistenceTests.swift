import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct DegradedPersistenceTests {
    private let logger = AppLog.logger("DegradedPersistenceTests")

    @Test func startsHealthy() {
        let degraded = DegradedPersistence()
        #expect(degraded.canPersist)
        #expect(!degraded.isDegraded)
    }

    @Test func aHealthyLoadReturnsTheValueAndStaysHealthy() {
        let degraded = DegradedPersistence()
        let store = InMemorySecureStore()
        store.save(5, forKey: "k")

        #expect(degraded.load(Int.self, forKey: "k", from: store, logger: logger) == 5)
        #expect(degraded.load(Int.self, forKey: "absent", from: store, logger: logger) == nil)

        #expect(degraded.canPersist)
    }

    @Test func aCorruptEntryLoadsNilAndStaysHealthy() {
        let degraded = DegradedPersistence()
        let store = InMemorySecureStore()
        store.setRawData(Data("not json".utf8), forKey: "k")
        #expect(degraded.load(Int.self, forKey: "k", from: store, logger: logger) == nil)
        #expect(degraded.canPersist)
    }

    @Test func anUnreadableLoadLatchesDegraded() {
        let degraded = DegradedPersistence()
        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: "k")

        #expect(degraded.load(Int.self, forKey: "k", from: store, logger: logger) == nil)

        #expect(!degraded.canPersist)
        #expect(degraded.isDegraded)
    }

    @Test func recoveringReEnablesPersistence() {
        let degraded = DegradedPersistence()
        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: "k")
        _ = degraded.load(Int.self, forKey: "k", from: store, logger: logger)

        degraded.recover()

        #expect(degraded.canPersist)
    }

    @Test func recoveringWhenHealthyIsHarmless() {
        let degraded = DegradedPersistence()
        degraded.recover()
        #expect(degraded.canPersist)
    }

    // MARK: Repositories

    @Test func proximityExposesTheTargetItsStateBelongsTo() {
        let repo = ProximityRepository(store: FakeProximityStateStore(state: .inside, targetId: "office"))
        #expect(repo.currentProximityTargetId == "office")

        repo.onGeofenceTransition(targetId: "depot", state: .outside)
        #expect(repo.currentProximityTargetId == "depot")
        #expect(ProximityRepository(store: FakeProximityStateStore()).currentProximityTargetId == nil)
    }

    @Test func aDegradedRepositoryRecoversThroughTheReseederAndThenPersists() throws {
        let store = InMemorySecureStore()
        let key = DefaultWorkLocationRepository.storeKey
        let seeding = DefaultWorkLocationRepository(store: store)
        seeding.registerWorkLocation(try WorkLocation(id: "a", name: "a", latitude: 1, longitude: 2, radiusMeters: 100))
        store.setUnavailable(true, forKey: key)
        let signal = FakeProtectedDataSignal()
        let repo = DefaultWorkLocationRepository(store: store)
        signal.drive(repo)
        #expect(repo.currentWorkLocations.isEmpty)

        store.setUnavailable(false, forKey: key)
        signal.fire()

        #expect(repo.currentWorkLocations.map(\.id) == ["a"])
    }
}
