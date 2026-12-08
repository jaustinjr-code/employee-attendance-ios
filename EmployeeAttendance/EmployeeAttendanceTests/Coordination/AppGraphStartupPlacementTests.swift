import Foundation
import Testing
@testable import EmployeeAttendance

/// Launch versus foreground placement, checked through the real graph's `makeAppStartup()` with a
/// manual gate (overview section 8, parity A6).
@MainActor
struct AppGraphStartupPlacementTests {
    @Test func theRegionMonitorOpensAtLaunchAndTheCoordinatorWaitsForTheForeground() async throws {
        let gate = FakeForegroundGate()
        let registrar = FakeGeofenceRegistrar()
        let monitor = FakeSignificantLocationMonitor()
        let authorizer = FakeLocationAuthorizer(state: LocationPermissionState(accessLevel: .always, isPrecise: true))
        let container = DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { authorizer },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { monitor },
            makeGeofenceRegistrar: { registrar },
            makeForegroundGate: { gate }
        )
        container.workLocationRepository.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        let startup = container.makeAppStartup()

        startup.run()

        // Launch: the region events are being awaited and significant-change is re-armed, but no region
        // work (the gated coordinator) has run.
        #expect(await settle { registrar.eventsRequestCount == 1 })
        await quiesce()
        #expect(registrar.calls.isEmpty)
        #expect(monitor.isRunning) // Re-armed at launch by `TrackingLaunchTask`.

        gate.reachForeground()

        #expect(await settle { registrar.registered?.id == "office" })
        #expect(monitor.isRunning)
        startup.stop()
    }

    @Test func aRegionTransitionReachesProximityWithNoForegroundAtAll() async throws {
        let gate = FakeForegroundGate()
        let registrar = FakeGeofenceRegistrar()
        let container = DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { FakeLocationAuthorizer() },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { FakeSignificantLocationMonitor() },
            makeGeofenceRegistrar: { registrar },
            makeForegroundGate: { gate }
        )
        let startup = container.makeAppStartup()
        startup.run()
        #expect(await settle { registrar.eventsRequestCount == 1 })

        registrar.emit(.entered(targetId: "office"))

        #expect(await settle { container.proximityRepository.currentProximity == .inside })
        startup.stop()
    }

    /// `ProximityRepository.events` does not replay, so the auto clock controller must be subscribed before
    /// the relay can deliver a region event that was waiting when the app relaunched. `AppStartup` calls
    /// `prepare()` (the subscription) on every launch task before creating any `Task`, so the array order
    /// does not matter. The fake delivers the exit inside `events()`, the relay's first act and the
    /// earliest possible moment, and the gate is never released.
    @Test func anExitDeliveredAtTheRelaysFirstOpportunityIsClockedOutBecauseTheControllerSubscribesFirst() async throws {
        let gate = FakeForegroundGate()
        let registrar = FakeGeofenceRegistrar()
        let container = DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { FakeLocationAuthorizer() },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { FakeSignificantLocationMonitor() },
            makeGeofenceRegistrar: { registrar },
            makeForegroundGate: { gate },
            makeClockNotifier: { FakeClockNotifier() }
        )
        container.workLocationRepository.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        // The persisted state says inside (nobody is listening yet, so no event is lost here).
        container.proximityRepository.onGeofenceTransition(targetId: "office", state: .inside)
        let proximity = container.proximityRepository
        registrar.onEventsRequested = { proximity.onGeofenceTransition(targetId: "office", state: .outside) }
        let startup = container.makeAppStartup()

        startup.run()

        #expect(await settle { container.attendanceRepository.currentAttendance["office"]?.lastClockOut != nil })
        #expect(gate.pendingCount == 1) // Never released.
        startup.stop()
    }

    /// After a reboot, a region event relaunches the app before first unlock: worksites, proximity, and
    /// the clock preference are all unreadable. The exit is committed with no event (unknown to outside).
    /// On unlock the stores must reseed in a fixed order (worksites, clock settings, ..., proximity
    /// LAST), or proximity emits `departed` while the worksite is still unknown and the clock-out is
    /// dropped, or is handled with the default preference instead of the stored one.
    @Test func aDepartureRecoveredByTheReseedAfterUnlockIsClockedOutWithTheStoredPreference() async throws {
        let store = InMemorySecureStore()
        // What was on disk before the reboot: an office, inside it, and the Silent preference.
        DefaultWorkLocationRepository(store: store).registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        ProximityRepository(store: SecureProximityStateStore(store: store))
            .onGeofenceTransition(targetId: "office", state: .inside)
        DefaultClockNotificationSettingsStore(store: store).setPreference(.silent)
        let locked = [
            DefaultWorkLocationRepository.storeKey, SecureProximityStateStore.key,
            DefaultClockNotificationSettingsStore.storeKey,
        ]
        for key in locked { store.setUnavailable(true, forKey: key) }

        let gate = FakeForegroundGate()
        let registrar = FakeGeofenceRegistrar()
        let signal = FakeProtectedDataSignal()
        let notifier = FakeClockNotifier()
        let container = DefaultAppContainer(
            secureStore: store,
            makeLocationAuthorizer: { FakeLocationAuthorizer() },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { FakeSignificantLocationMonitor() },
            makeGeofenceRegistrar: { registrar },
            makeForegroundGate: { gate },
            makeProtectedDataSignal: { signal },
            makeClockNotifier: { notifier }
        )
        let startup = container.makeAppStartup()
        startup.run()
        #expect(await settle { registrar.eventsRequestCount == 1 })

        registrar.emit(.exited(targetId: "office")) // Locked: unknown to outside, no event.
        #expect(await settle { container.proximityRepository.currentProximity == .outside })
        #expect(container.attendanceRepository.currentAttendance["office"]?.lastClockOut == nil)

        for key in locked { store.setUnavailable(false, forKey: key) }
        signal.fire() // First unlock.

        #expect(container.attendanceRepository.currentAttendance["office"]?.lastClockOut != nil)
        await quiesce()
        #expect(notifier.posted.isEmpty) // Silent, the stored preference, not the notifyUndo default.
        startup.stop()
    }

    /// Guards the reseeder list: if a store that can degrade is missing from it, it stays degraded after
    /// unlock and silently never writes again. Every key is unreadable at launch, the signal fires, and
    /// then every store is written through the real graph and must reach disk.
    @Test func everyStoreRecoversAndPersistsAfterUnlock() async throws {
        let store = InMemorySecureStore()
        let sentinel = Data("{}".utf8)
        let keys = [
            DefaultAttendanceRepository.storeKey, DefaultWorkLocationRepository.storeKey, SecureProximityStateStore.key,
            DefaultLocationPermissionRepository.storeKey, DefaultPrivacySettingsStore.storeKey,
            DefaultClockNotificationSettingsStore.storeKey,
        ]
        for key in keys {
            store.setRawData(sentinel, forKey: key)
            store.setUnavailable(true, forKey: key)
        }
        let signal = FakeProtectedDataSignal()
        let container = DefaultAppContainer(
            secureStore: store,
            makeLocationAuthorizer: { FakeLocationAuthorizer() },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { FakeSignificantLocationMonitor() },
            makeGeofenceRegistrar: { FakeGeofenceRegistrar() },
            makeForegroundGate: { FakeForegroundGate() },
            makeProtectedDataSignal: { signal },
            makeClockNotifier: { FakeClockNotifier() }
        )
        _ = container.makeAppStartup() // Builds the reseeder.
        for key in keys { store.setUnavailable(false, forKey: key) }

        signal.fire()

        container.attendanceRepository.recordClockIn(locationId: "office")
        container.workLocationRepository.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        container.proximityRepository.onGeofenceTransition(targetId: "office", state: .inside)
        container.locationPermissionRepository.dismissPrompt(.enableForeground)
        container.privacySettingsStore.setReverseGeocodeEnabled(false)
        container.clockNotificationSettingsStore.setPreference(.silent)

        for key in keys {
            #expect(store.rawData(forKey: key) != sentinel, "\(key) is still degraded: add it to the reseeder")
        }
    }

    /// A significant-change relaunch has no scene, so the gate is never released. The monitor must still be
    /// started, or iOS drops the fix it relaunched the app for. Only the monitor: the region is not touched
    /// (a locked-boot launch would see no worksites and clear it).
    @Test func significantChangeMonitoringStartsAtLaunchWithTheGateNeverReleased() async throws {
        let gate = FakeForegroundGate()
        let registrar = FakeGeofenceRegistrar()
        let monitor = FakeSignificantLocationMonitor()
        let container = DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { FakeLocationAuthorizer(state: LocationPermissionState(accessLevel: .always, isPrecise: true)) },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { monitor },
            makeGeofenceRegistrar: { registrar },
            makeForegroundGate: { gate },
            makeClockNotifier: { FakeClockNotifier() },
            makeCacheCleaner: { FakeCacheCleaner() }
        )
        container.workLocationRepository.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        let startup = container.makeAppStartup()

        startup.run()

        #expect(await settle { monitor.isRunning })
        #expect(gate.pendingCount == 1) // Never released.
        await quiesce()
        #expect(registrar.calls.isEmpty) // No region work without a foreground.
        startup.stop()
    }

    private func trackingContainer(store: InMemorySecureStore, signal: FakeProtectedDataSignal, monitor: FakeSignificantLocationMonitor) -> DefaultAppContainer {
        DefaultAppContainer(
            secureStore: store,
            makeLocationAuthorizer: { FakeLocationAuthorizer(state: LocationPermissionState(accessLevel: .always, isPrecise: true)) },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { monitor },
            makeGeofenceRegistrar: { FakeGeofenceRegistrar() },
            makeForegroundGate: { FakeForegroundGate() },
            makeProtectedDataSignal: { signal },
            makeClockNotifier: { FakeClockNotifier() },
            makeCacheCleaner: { FakeCacheCleaner() }
        )
    }

    @Test func alwaysWithNoWorksiteAndAReadableStoreDoesNotStartMonitoring() async {
        let monitor = FakeSignificantLocationMonitor()
        let container = trackingContainer(store: InMemorySecureStore(), signal: FakeProtectedDataSignal(), monitor: monitor)
        let startup = container.makeAppStartup()

        startup.run()
        await quiesce()

        #expect(monitor.startCalls == 0) // Otherwise every ~500 m move would relaunch the app for nothing.
        startup.stop()
    }

    @Test func aDegradedStoreStartsMonitoringThenStopsWhenTheReseedFindsNoWorksite() async throws {
        let store = InMemorySecureStore()
        store.setUnavailable(true, forKey: DefaultWorkLocationRepository.storeKey)
        let signal = FakeProtectedDataSignal()
        let monitor = FakeSignificantLocationMonitor()
        let container = trackingContainer(store: store, signal: signal, monitor: monitor)
        let startup = container.makeAppStartup()
        startup.run()
        #expect(await settle { monitor.isRunning }) // Unreadable: assume there may be a worksite.
        await quiesce() // Lets the launch task's long-lived subscription start.

        store.setUnavailable(false, forKey: DefaultWorkLocationRepository.storeKey)
        signal.fire() // First unlock: the store is readable and empty.

        #expect(!monitor.isRunning) // The gate was never released.
        startup.stop()
    }

    @Test func aDegradedStoreKeepsMonitoringWhenTheReseedFindsAWorksite() async throws {
        let store = InMemorySecureStore()
        DefaultWorkLocationRepository(store: store).registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        store.setUnavailable(true, forKey: DefaultWorkLocationRepository.storeKey)
        let signal = FakeProtectedDataSignal()
        let monitor = FakeSignificantLocationMonitor()
        let container = trackingContainer(store: store, signal: signal, monitor: monitor)
        let startup = container.makeAppStartup()
        startup.run()
        #expect(await settle { monitor.isRunning })
        await quiesce()

        store.setUnavailable(false, forKey: DefaultWorkLocationRepository.storeKey)
        signal.fire()

        #expect(monitor.isRunning)
        #expect(container.workLocationRepository.currentActiveWorkLocation?.id == "office")
        startup.stop()
    }

    @Test func withoutAlwaysNothingStartsAtLaunch() async throws {
        let monitor = FakeSignificantLocationMonitor()
        let container = DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { FakeLocationAuthorizer(state: LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)) },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { monitor },
            makeGeofenceRegistrar: { FakeGeofenceRegistrar() },
            makeForegroundGate: { FakeForegroundGate() },
            makeClockNotifier: { FakeClockNotifier() },
            makeCacheCleaner: { FakeCacheCleaner() }
        )
        let startup = container.makeAppStartup()
        startup.run()
        await quiesce()
        #expect(monitor.startCalls == 0)
        startup.stop()
    }

    /// "Delete all data" must beat a notification that was queued just before it, through the real graph's
    /// shared `EraseGeneration`.
    @Test func aNotificationQueuedBeforeDeleteAllDataIsNeverPosted() async throws {
        let notifier = FakeClockNotifier()
        let container = DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { FakeLocationAuthorizer() },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { FakeSignificantLocationMonitor() },
            makeGeofenceRegistrar: { FakeGeofenceRegistrar() },
            makeForegroundGate: { FakeForegroundGate() },
            makeClockNotifier: { notifier },
            makeCacheCleaner: { FakeCacheCleaner() }
        )
        container.workLocationRepository.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        let startup = container.makeAppStartup()
        startup.run()
        await quiesce() // The controller is subscribed and idle.

        container.proximityRepository.onGeofenceTransition(targetId: "office", state: .inside) // Queues a post.
        await container.appDataEraser.eraseAll() // Runs to its first suspension, advancing the generation first.
        await quiesce()
        #expect(notifier.posted.isEmpty)

        container.proximityRepository.onGeofenceTransition(targetId: "office", state: .outside)
        container.workLocationRepository.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        container.proximityRepository.onGeofenceTransition(targetId: "office", state: .inside)
        await quiesce()
        #expect(notifier.posted.count == 1) // After the erase, posting works again.
        startup.stop()
    }
}
