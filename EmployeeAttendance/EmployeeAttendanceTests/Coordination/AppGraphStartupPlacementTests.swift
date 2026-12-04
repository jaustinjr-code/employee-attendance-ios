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
        let session = FakeBackgroundLocationSession()
        let authorizer = FakeLocationAuthorizer(state: LocationPermissionState(accessLevel: .always, isPrecise: true))
        let container = DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { authorizer },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeBackgroundSession: { session },
            makeGeofenceRegistrar: { registrar },
            makeForegroundGate: { gate }
        )
        container.workLocationRepository.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        let startup = container.makeAppStartup()

        startup.run()

        // Launch: the monitor's events are being awaited, but nothing gated has run.
        #expect(await settle { registrar.eventsRequestCount == 1 })
        await quiesce()
        #expect(registrar.calls.isEmpty)
        #expect(session.startCount == 0)

        gate.reachForeground()

        #expect(await settle { registrar.registered?.id == "office" })
        #expect(session.isRunning)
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
            makeBackgroundSession: { FakeBackgroundLocationSession() },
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

    /// The launch order matters: `ProximityRepository.events` does not replay, so the auto clock
    /// controller must subscribe before the relay can deliver a region event that was waiting when the
    /// app relaunched. The fake delivers the exit inside `events()`, the relay's first act, which is the
    /// earliest possible moment, and the gate is never released. With the order `[relay, controller]`
    /// the relay's first slice runs before the controller subscribes and the departure is lost.
    @Test func anExitDeliveredAtTheRelaysFirstOpportunityIsClockedOutBecauseTheControllerSubscribesFirst() async throws {
        let gate = FakeForegroundGate()
        let registrar = FakeGeofenceRegistrar()
        let container = DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { FakeLocationAuthorizer() },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeBackgroundSession: { FakeBackgroundLocationSession() },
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
            makeBackgroundSession: { FakeBackgroundLocationSession() },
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
}
