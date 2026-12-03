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
}
