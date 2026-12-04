import Testing
@testable import EmployeeAttendance

@MainActor
struct DegradedPersistenceTests {
    private func make() -> (DegradedPersistence, FakeProtectedDataSignal) {
        let signal = FakeProtectedDataSignal()
        return (DegradedPersistence(protectedData: signal), signal)
    }

    /// Puts `degraded` into the degraded state the way a repository does: an unreadable load, then watch.
    private func enter(_ degraded: DegradedPersistence, onRecover: @escaping @MainActor () -> Void) {
        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: "k")
        let value = degraded.load(Int.self, forKey: "k", from: store, logger: AppLog.logger("DegradedPersistenceTests"))
        #expect(value == nil)
        degraded.watchIfDegraded(onRecover: onRecover)
    }

    @Test func aHealthyLoadReturnsTheValueAndStaysHealthy() throws {
        let (degraded, signal) = make()
        let store = InMemorySecureStore()
        store.save(5, forKey: "k")
        let logger = AppLog.logger("DegradedPersistenceTests")

        #expect(degraded.load(Int.self, forKey: "k", from: store, logger: logger) == 5)
        #expect(degraded.load(Int.self, forKey: "absent", from: store, logger: logger) == nil)
        degraded.watchIfDegraded {}

        #expect(degraded.canPersist)
        #expect(signal.activeSubscriptionCount == 0)
    }

    @Test func watchSubscribesWithoutChangingTheLatch() {
        let (degraded, signal) = make()
        degraded.watch {}
        #expect(degraded.canPersist)
        #expect(signal.activeSubscriptionCount == 1)
        degraded.recover()
        #expect(signal.activeSubscriptionCount == 0)
    }

    @Test func startsHealthyWithNoSubscription() {
        let (degraded, signal) = make()
        #expect(degraded.canPersist)
        #expect(!degraded.isDegraded)
        #expect(signal.activeSubscriptionCount == 0)
    }

    @Test func anUnreadableLoadTurnsPersistenceOffAndWatchSubscribes() {
        let (degraded, signal) = make()
        enter(degraded) {}
        #expect(!degraded.canPersist)
        #expect(degraded.isDegraded)
        #expect(signal.activeSubscriptionCount == 1)
    }

    @Test func theSignalCallsTheCallbackEachTimeUntilRecovery() {
        let (degraded, signal) = make()
        var calls = 0
        enter(degraded) { calls += 1 }

        signal.fire()
        signal.fire()
        #expect(calls == 2) // Still degraded, so a failed re-seed gets another chance.

        degraded.recover()
        signal.fire()
        #expect(calls == 2)
    }

    @Test func recoveringReEnablesPersistenceAndDropsTheSubscription() {
        let (degraded, signal) = make()
        enter(degraded) {}
        degraded.recover()
        #expect(degraded.canPersist)
        #expect(signal.activeSubscriptionCount == 0)
    }

    @Test func recoveringWhenHealthyIsHarmless() {
        let (degraded, signal) = make()
        degraded.recover()
        #expect(degraded.canPersist)
        #expect(signal.activeSubscriptionCount == 0)
    }

    @Test func watchingTwiceKeepsOneSubscriptionAndTheLatestCallback() {
        let (degraded, signal) = make()
        var first = 0
        var second = 0
        enter(degraded) { first += 1 }
        degraded.watchIfDegraded { second += 1 }

        signal.fire()

        #expect(signal.activeSubscriptionCount == 1)
        #expect(first == 0)
        #expect(second == 1)
    }

    @Test func recoveringInsideTheCallbackIsSafe() {
        let (degraded, signal) = make()
        enter(degraded) { [degraded] in degraded.recover() }
        signal.fire()
        #expect(degraded.canPersist)
        #expect(signal.activeSubscriptionCount == 0)
    }

    @Test func releasingTheHelperCancelsTheSubscription() {
        let signal = FakeProtectedDataSignal()
        do {
            let degraded = DegradedPersistence(protectedData: signal)
            enter(degraded) {}
            #expect(signal.activeSubscriptionCount == 1)
        }
        #expect(signal.activeSubscriptionCount == 0)
    }

    // MARK: Each repository holds the subscription only while degraded

    @Test func attendanceSubscribesOnlyWhileDegraded() {
        let signal = FakeProtectedDataSignal()
        let healthy = DefaultAttendanceRepository(store: InMemorySecureStore(), protectedData: signal)
        #expect(signal.activeSubscriptionCount == 0)
        _ = healthy

        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: DefaultAttendanceRepository.storeKey)
        let degraded = DefaultAttendanceRepository(store: store, protectedData: signal)
        #expect(signal.activeSubscriptionCount == 1)

        store.setUnavailable(false, forKey: DefaultAttendanceRepository.storeKey)
        signal.fire()
        #expect(signal.activeSubscriptionCount == 0)
        _ = degraded
    }

    @Test func workLocationsSubscribeOnlyWhileDegraded() {
        let signal = FakeProtectedDataSignal()
        let healthy = DefaultWorkLocationRepository(store: InMemorySecureStore(), protectedData: signal)
        #expect(signal.activeSubscriptionCount == 0)
        _ = healthy

        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: DefaultWorkLocationRepository.storeKey)
        let degraded = DefaultWorkLocationRepository(store: store, protectedData: signal)
        #expect(signal.activeSubscriptionCount == 1)

        store.setUnavailable(false, forKey: DefaultWorkLocationRepository.storeKey)
        signal.fire()
        #expect(signal.activeSubscriptionCount == 0)
        _ = degraded
    }

    @Test func permissionSubscribesOnlyWhileDegraded() {
        let signal = FakeProtectedDataSignal()
        let healthy = DefaultLocationPermissionRepository(
            authorizer: FakeLocationAuthorizer(), notifications: FakeNotificationAuthorizer(),
            store: InMemorySecureStore(), protectedData: signal
        )
        #expect(signal.activeSubscriptionCount == 0)
        _ = healthy

        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: DefaultLocationPermissionRepository.storeKey)
        let degraded = DefaultLocationPermissionRepository(
            authorizer: FakeLocationAuthorizer(), notifications: FakeNotificationAuthorizer(),
            store: store, protectedData: signal
        )
        #expect(signal.activeSubscriptionCount == 1)

        store.setUnavailable(false, forKey: DefaultLocationPermissionRepository.storeKey)
        signal.fire()
        #expect(signal.activeSubscriptionCount == 0)
        _ = degraded
    }

    @Test func proximitySubscribesOnlyWhileDegraded() {
        let signal = FakeProtectedDataSignal()
        let healthy = ProximityRepository(store: SecureProximityStateStore(store: InMemorySecureStore()), protectedData: signal)
        #expect(signal.activeSubscriptionCount == 0)
        _ = healthy

        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: SecureProximityStateStore.key)
        let degraded = ProximityRepository(store: SecureProximityStateStore(store: store), protectedData: signal)
        #expect(signal.activeSubscriptionCount == 1)

        signal.fire() // Still unreadable: stays subscribed for the next chance.
        #expect(signal.activeSubscriptionCount == 1)

        store.setUnavailable(false, forKey: SecureProximityStateStore.key)
        signal.fire()
        #expect(signal.activeSubscriptionCount == 0)
        _ = degraded
    }

    @Test func proximityExposesTheTargetItsStateBelongsTo() {
        let repo = ProximityRepository(store: FakeProximityStateStore(state: .inside, targetId: "office"))
        #expect(repo.currentProximityTargetId == "office")

        repo.onGeofenceTransition(targetId: "depot", state: .outside)
        #expect(repo.currentProximityTargetId == "depot")
        #expect(ProximityRepository(store: FakeProximityStateStore()).currentProximityTargetId == nil)
    }

    @Test func aClearAllWhileDegradedRecoversAndStopsListening() throws {
        let signal = FakeProtectedDataSignal()
        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: DefaultWorkLocationRepository.storeKey)
        let repo = DefaultWorkLocationRepository(store: store, protectedData: signal)
        #expect(signal.activeSubscriptionCount == 1)

        repo.clearAll()

        #expect(signal.activeSubscriptionCount == 0)
    }
}
