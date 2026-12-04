import CoreLocation
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct LocationFeatureCoordinatorTests {
    private let always = LocationPermissionState(accessLevel: .always, isPrecise: true)
    private let whenInUse = LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)

    /// The coordinator over fakes at every seam, running on a task the harness owns.
    @MainActor private final class Harness {
        let permission: FakeLocationPermissionRepository
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        let session = FakeBackgroundLocationSession()
        let tracker = FakeLocationTracker()
        let state = FakeLocationStateRepository()
        let registrar = FakeGeofenceRegistrar()
        let proximity = FakeProximityUpdater()
        let activation = FakeAppActivationSignal()
        let coordinator: LocationFeatureCoordinator
        private var task: Task<Void, Never>?

        /// - Parameters:
        ///   - known: the proximity state the app already holds.
        ///   - knownTargetId: the target that state belongs to. Defaults to the active worksite.
        init(
            permission: LocationPermissionState,
            active: WorkLocation?,
            known: ProximityState = .unknown,
            knownTargetId: String? = nil
        ) {
            let known = known
            let knownTargetId = knownTargetId ?? active?.id
            self.permission = FakeLocationPermissionRepository(permission: permission)
            if let active { workLocations.registerWorkLocation(active) }
            let controller = LocationTrackingController(session: session, tracker: tracker, locationState: state)
            coordinator = LocationFeatureCoordinator(
                permissionRepository: self.permission,
                workLocationRepository: workLocations,
                trackingController: controller,
                registrar: registrar,
                locationState: state,
                proximityUpdater: proximity,
                activation: activation,
                currentProximity: { known },
                currentProximityTargetId: { knownTargetId }
            )
        }

        func start() {
            task = Task { [coordinator] in try? await coordinator.run() }
        }

        func stop() async {
            task?.cancel()
            await task?.value
        }
    }

    private func site(_ id: String) throws -> WorkLocation {
        try WorkLocation(id: id, name: id, latitude: 37, longitude: -122, radiusMeters: 100)
    }

    @Test func alwaysWithAWorksiteRegistersTheRegionAndStartsTheSession() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()

        #expect(await settle { h.registrar.registered?.id == "office" })
        #expect(h.session.isRunning)
        #expect(h.state.currentTrackingStatus == .foregroundOnly) // Not confirmed by the OS yet.
        await h.stop()
    }

    @Test func whenInUseClearsTheRegionAndRunsNoBackgroundSession() async throws {
        let h = Harness(permission: whenInUse, active: try site("office"))
        h.start()

        #expect(await settle { h.registrar.calls == [.clear] })
        #expect(h.registrar.registered == nil)
        #expect(h.session.startCount == 0)
        #expect(h.tracker.requestedConfigs.isEmpty)
        #expect(h.state.currentTrackingStatus == .foregroundOnly)
        await h.stop()
    }

    @Test func noWorksiteClearsTheRegionAndResetsProximity() async {
        let h = Harness(permission: always, active: nil)
        h.start()

        #expect(await settle { h.registrar.calls == [.clear] })
        #expect(h.session.startCount == 0)
        #expect(h.proximity.resetCount >= 1)
        #expect(h.state.currentTrackingStatus == .stopped)
        await h.stop()
    }

    @Test func aPermissionChangeReconciles() async throws {
        let h = Harness(permission: whenInUse, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.calls == [.clear] })

        h.permission.setPermission(always)

        #expect(await settle { h.registrar.registered?.id == "office" })
        #expect(h.session.isRunning)
        await h.stop()
    }

    @Test func aWorksiteChangeReRegistersExactlyOneTarget() async throws {
        let h = Harness(permission: always, active: try site("a"))
        h.start()
        #expect(await settle { h.registrar.registered?.id == "a" })

        h.workLocations.registerWorkLocation(try site("b"))
        h.workLocations.setActiveWorkLocation(id: "b")

        #expect(await settle { h.registrar.registered?.id == "b" })
        #expect(h.registrar.calls == [.register("a"), .register("b")])
        await h.stop()
    }

    @Test func downgradingFromAlwaysClearsTheRegionAndStopsTheSession() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.registered != nil && h.session.isRunning })

        h.permission.setPermission(whenInUse)

        #expect(await settle { h.registrar.registered == nil && !h.session.isRunning })
        #expect(h.registrar.calls.last == .clear)
        await h.stop()
    }

    @Test func removingTheActiveWorksiteClearsTheRegionAndResetsProximity() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.registered != nil })
        let resetsBefore = h.proximity.resetCount

        h.workLocations.removeWorkLocation(id: "office")

        #expect(await settle { h.registrar.registered == nil && !h.session.isRunning })
        #expect(h.proximity.resetCount > resetsBefore)
        await h.stop()
    }

    @Test func anUnchangedInputDoesNotReconcileAgain() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.registered != nil })

        h.permission.setPermission(always) // Equal value.
        await quiesce()

        #expect(h.registrar.calls == [.register("office")])
        await h.stop()
    }

    @Test func aNewInputCancelsTheReconcileInFlightAndTheNextOneRunsAfterIt() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.registrar.suspendsRegister = true
        h.start()
        #expect(await settle { h.registrar.isRegisterParked })

        h.permission.setPermission(whenInUse)
        // The new input must wait for the parked reconcile instead of interleaving with it.
        await quiesce()
        #expect(h.registrar.calls == [.register("office")])

        h.registrar.releaseRegister()

        #expect(await settle { h.registrar.calls == [.register("office"), .clear] })
        #expect(h.registrar.registerResumedCancelled)
        #expect(h.registrar.registered == nil)
        await h.stop()
    }

    @Test func aRegistrationFailureDegradesAndTheCoordinatorKeepsWorking() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.registrar.registerError = FakeGeofenceRegistrar.Failure()
        h.start()

        #expect(await settle { h.registrar.registerStartedCount == 1 })
        #expect(await settle { h.session.isRunning })
        #expect(h.registrar.registered == nil)

        // Still alive: foreground proximity keeps flowing, and a later reconcile still runs.
        let fix = LocationSample(latitude: 37, longitude: -122, horizontalAccuracyMeters: 5, timestamp: Date())
        h.state.publishLocation(fix)
        #expect(h.proximity.samples.last == fix)
        h.permission.setPermission(whenInUse)
        #expect(await settle { h.registrar.calls.last == .clear })
        await h.stop()
    }

    @Test func foregroundFixesAreEvaluatedAgainstTheActiveWorksite() async throws {
        let h = Harness(permission: whenInUse, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.calls == [.clear] })

        let fix = LocationSample(latitude: 37, longitude: -122, horizontalAccuracyMeters: 5, timestamp: Date())
        h.state.publishLocation(fix)

        #expect(h.proximity.samples.last == fix)
        #expect(h.proximity.targets.last?.id == "office")
        await h.stop()
    }

    @Test func runningTwiceStartsOnePipelineSet() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.registered != nil })

        try await h.coordinator.run() // Returns immediately.

        #expect(h.registrar.calls == [.register("office")])
        await h.stop()
    }

    @Test func cancellingTheTaskEndsRunAndStopsReconciling() async throws {
        let h = Harness(permission: whenInUse, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.calls == [.clear] })

        await h.stop()
        h.permission.setPermission(always)
        await quiesce()

        #expect(h.registrar.calls == [.clear])
    }

    @Test func renamingTheActiveWorksiteDoesNotReconcile() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.registered != nil })

        h.workLocations.registerWorkLocation(
            try WorkLocation(id: "office", name: "Renamed", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        await quiesce()

        #expect(h.registrar.calls == [.register("office")])
        await h.stop()
    }

    @Test func changingTheRadiusReRegisters() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.registrar.registered != nil })

        h.workLocations.registerWorkLocation(
            try WorkLocation(id: "office", name: "office", latitude: 37, longitude: -122, radiusMeters: 250)
        )

        #expect(await settle { h.registrar.registered?.radiusMeters == 250 })
        await h.stop()
    }

    @Test func theRegionIsSeededFromTheKnownProximityForTheSameTarget() async throws {
        let h = Harness(permission: always, active: try site("office"), known: .inside)
        h.start()
        #expect(await settle { h.registrar.registered != nil })
        #expect(h.registrar.registeredProximity == [.inside])

        // A different worksite must not inherit the old one's state.
        h.workLocations.registerWorkLocation(try site("depot"))
        h.workLocations.setActiveWorkLocation(id: "depot")

        #expect(await settle { h.registrar.registered?.id == "depot" })
        #expect(h.registrar.registeredProximity == [.inside, .unknown])
        await h.stop()
    }

    @Test func theFirstRegistrationOfARunIsSeededUnknownWhenTheStateBelongsToAnotherTarget() async throws {
        // Minor 1 and 6: the persisted `inside` was committed for "old-site", which is no longer active.
        let h = Harness(permission: always, active: try site("office"), known: .inside, knownTargetId: "old-site")
        h.start()

        #expect(await settle { h.registrar.registered?.id == "office" })
        #expect(h.registrar.registeredProximity == [.unknown])
        await h.stop()
    }

    @Test func noRecordedTargetSeedsUnknown() async throws {
        let h = Harness(permission: always, active: try site("office"), known: .outside)
        let noTarget = LocationFeatureCoordinator(
            permissionRepository: h.permission,
            workLocationRepository: h.workLocations,
            trackingController: LocationTrackingController(session: h.session, tracker: h.tracker, locationState: h.state),
            registrar: h.registrar,
            locationState: h.state,
            proximityUpdater: h.proximity,
            activation: h.activation,
            currentProximity: { .outside },
            currentProximityTargetId: { nil } // No target recorded.
        )
        let task = Task { try? await noTarget.run() }

        #expect(await settle { h.registrar.registered?.id == "office" })
        #expect(h.registrar.registeredProximity == [.unknown]) // No target id to match.
        task.cancel()
        await task.value
    }

    @Test func anActivationAfterAPermissionDropButBeforeTheReconcileDoesNoWork() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.session.isRunning })
        #expect(h.session.startCount == 1)

        h.permission.setPermission(whenInUse) // The reconcile for this has not run yet.
        h.activation.activate()

        #expect(h.session.startCount == 1) // A stale producer must not replace the session (Minor 4).
        #expect(await settle { !h.session.isRunning })
        await h.stop()
    }

    @Test func eachActivationRevalidatesAnUnconfirmedSession() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.session.isRunning })
        #expect(h.session.startCount == 1)

        h.activation.activate()
        #expect(h.session.startCount == 2) // Replaced, because the OS never confirmed it.

        h.session.confirm()
        h.activation.activate()
        #expect(h.session.startCount == 2) // Confirmed sessions are left alone.
        await h.stop()
    }

    @Test func activationDoesNothingAfterTheCoordinatorStops() async throws {
        let h = Harness(permission: always, active: try site("office"))
        h.start()
        #expect(await settle { h.session.isRunning })
        await h.stop()

        h.activation.activate()

        #expect(h.session.startCount == 1)
    }
}
