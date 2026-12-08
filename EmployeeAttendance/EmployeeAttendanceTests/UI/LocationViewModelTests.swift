import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct LocationViewModelTests {
    private static let noon = Date(timeIntervalSince1970: 1_716_552_000)

    private struct Rig {
        let viewModel: LocationViewModel
        let collector: FakeForegroundLocationCollector
        let permission: FakeLocationPermissionRepository
        let workLocations: DefaultWorkLocationRepository
        let locationState: FakeLocationStateRepository
        let attendance: FakeAttendanceRepository
        let proximity: CurrentValueSubject<ProximityState, Never>
    }

    private func makeRig(
        access: LocationAccessLevel = .none,
        isPrecise: Bool = true,
        worksites: [WorkLocation] = [],
        attendance: [String: LocationAttendance] = [:]
    ) -> Rig {
        let permission = FakeLocationPermissionRepository(
            permission: LocationPermissionState(accessLevel: access, isPrecise: isPrecise)
        )
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        worksites.forEach(workLocations.registerWorkLocation)
        let collector = FakeForegroundLocationCollector()
        let locationState = FakeLocationStateRepository()
        let attendanceRepository = FakeAttendanceRepository(attendance: attendance)
        let proximity = CurrentValueSubject<ProximityState, Never>(.unknown)
        let viewModel = LocationViewModel(
            workLocationRepository: workLocations,
            permissionRepository: permission,
            locationState: locationState,
            attendanceRepository: attendanceRepository,
            proximity: proximity.eraseToAnyPublisher(),
            collector: collector
        )
        return Rig(
            viewModel: viewModel, collector: collector, permission: permission, workLocations: workLocations,
            locationState: locationState, attendance: attendanceRepository, proximity: proximity
        )
    }

    private func office(id: String = "office", latitude: Double = 37.7749, longitude: Double = -122.4194) throws -> WorkLocation {
        try WorkLocation(id: id, name: "Office", address: "1 Main St", latitude: latitude, longitude: longitude, radiusMeters: 150)
    }

    private func fix(latitude: Double = 37.7749, longitude: Double = -122.4194) -> LocationSample {
        LocationSample(latitude: latitude, longitude: longitude, horizontalAccuracyMeters: 10, timestamp: Self.noon)
    }

    // MARK: isSetUp (F4) and canShowMap (W10)

    @Test func isSetUpNeedsAccessAndAWorksite() throws {
        #expect(!makeRig().viewModel.uiState.isSetUp)
        #expect(!makeRig(access: .always).viewModel.uiState.isSetUp)
        #expect(!makeRig(access: .none, worksites: [try office()]).viewModel.uiState.isSetUp)
        #expect(makeRig(access: .whenInUse, worksites: [try office()]).viewModel.uiState.isSetUp)
        #expect(makeRig(access: .always, worksites: [try office()]).viewModel.uiState.isSetUp)
    }

    @Test func isSetUpFollowsPermissionAndWorksiteChanges() throws {
        let rig = makeRig()
        rig.workLocations.registerWorkLocation(try office())
        #expect(!rig.viewModel.uiState.isSetUp)
        rig.permission.setPermission(LocationPermissionState(accessLevel: .whenInUse, isPrecise: true))
        #expect(rig.viewModel.uiState.isSetUp)
        rig.workLocations.removeWorkLocation(id: "office")
        #expect(!rig.viewModel.uiState.isSetUp)
    }

    @Test func mapShowsOnlyWithAlwaysAndAWorksite() throws {
        #expect(makeRig(access: .always, worksites: [try office()]).viewModel.uiState.canShowMap)
        #expect(!makeRig(access: .whenInUse, worksites: [try office()]).viewModel.uiState.canShowMap)
        #expect(!makeRig(access: .always).viewModel.uiState.canShowMap)
        #expect(!makeRig(access: .none, worksites: [try office()]).viewModel.uiState.canShowMap)
    }

    @Test func approximateOnlyNeedsGrantedButNotPrecise() {
        #expect(makeRig(access: .always, isPrecise: false).viewModel.uiState.isApproximateOnly)
        #expect(!makeRig(access: .always, isPrecise: true).viewModel.uiState.isApproximateOnly)
        #expect(!makeRig(access: .none, isPrecise: false).viewModel.uiState.isApproximateOnly)
    }

    // MARK: foreground collector (T1, N2)

    @Test func collectorStartsOnlyForTheForegroundProducer() throws {
        let rig = makeRig(access: .whenInUse, worksites: [try office()])
        #expect(rig.collector.startCount == 1)
        #expect(rig.collector.isCollecting)
    }

    @Test func underAlwaysTheCollectorRunsAlongsideSignificantChangeWhileTheSceneIsActive() throws {
        let rig = makeRig(access: .always, worksites: [try office()])
        #expect(rig.collector.startCount == 1)
        #expect(rig.collector.isCollecting)
    }

    @Test func theCollectorStopsWhenTheSceneIsNotActiveAndRestartsWhenItIs() throws {
        for access in [LocationAccessLevel.whenInUse, .always] {
            let rig = makeRig(access: access, worksites: [try office()])
            #expect(rig.collector.isCollecting)
            rig.viewModel.onSceneBecameInactive()
            #expect(!rig.collector.isCollecting)
            rig.viewModel.onSceneBecameActive()
            #expect(rig.collector.isCollecting)
        }
    }

    @Test func aChangeWhileTheSceneIsInactiveDoesNotStartTheCollector() throws {
        let rig = makeRig(access: .whenInUse)
        rig.viewModel.onSceneBecameInactive()
        rig.workLocations.registerWorkLocation(try office())
        #expect(!rig.collector.isCollecting)
        rig.viewModel.onSceneBecameActive()
        #expect(rig.collector.isCollecting)
    }

    @Test func collectorDoesNotRunWithoutAWorksiteOrAccess() throws {
        #expect(makeRig(access: .whenInUse).collector.startCount == 0)
        #expect(makeRig(access: .none, worksites: [try office()]).collector.startCount == 0)
    }

    @Test func collectorStartsWhenAWorksiteIsRegisteredAndStopsWhenItIsRemoved() throws {
        let rig = makeRig(access: .whenInUse)
        rig.workLocations.registerWorkLocation(try office())
        #expect(rig.collector.isCollecting)
        rig.workLocations.removeWorkLocation(id: "office")
        #expect(!rig.collector.isCollecting)
    }

    @Test func changingBetweenWhileUsingAndAlwaysKeepsTheOneCollectorRunning() throws {
        let rig = makeRig(access: .whenInUse, worksites: [try office()])
        #expect(rig.collector.isCollecting)
        rig.permission.setPermission(LocationPermissionState(accessLevel: .always, isPrecise: true))
        #expect(rig.collector.isCollecting)
        rig.permission.setPermission(LocationPermissionState(accessLevel: .whenInUse, isPrecise: true))
        #expect(rig.collector.isCollecting)
    }

    @Test func losingAccessStopsTheCollector() throws {
        let rig = makeRig(access: .whenInUse, worksites: [try office()])
        rig.permission.setPermission(LocationPermissionState(accessLevel: .none, requiresSettings: true))
        #expect(!rig.collector.isCollecting)
    }

    @Test func fixesAndProximityChangesDoNotRestartTheCollector() throws {
        let rig = makeRig(access: .whenInUse, worksites: [try office()])
        rig.locationState.publishLocation(fix())
        rig.proximity.send(.inside)
        rig.locationState.updateStatus(.foregroundOnly)
        #expect(rig.collector.startCount == 1)
        #expect(rig.collector.stopCount == 0)
    }

    @Test func becomingActiveAgainReopensAStreamThatEnded() throws {
        let rig = makeRig(access: .whenInUse, worksites: [try office()])
        rig.viewModel.onSceneBecameActive()
        #expect(rig.collector.startCount == 2) // `start()` itself ignores an open stream.
        let always = makeRig(access: .always, worksites: [try office()])
        always.viewModel.onSceneBecameActive()
        #expect(always.collector.startCount == 2)
    }

    @Test func droppingTheViewModelStopsTheCollector() throws {
        let collector = FakeForegroundLocationCollector()
        weak var weakViewModel: LocationViewModel?
        do {
            let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
            workLocations.registerWorkLocation(try office())
            let viewModel = LocationViewModel(
                workLocationRepository: workLocations,
                permissionRepository: FakeLocationPermissionRepository(
                    permission: LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)
                ),
                locationState: FakeLocationStateRepository(),
                attendanceRepository: FakeAttendanceRepository(),
                proximity: Just(ProximityState.unknown).eraseToAnyPublisher(),
                collector: collector
            )
            weakViewModel = viewModel
            #expect(collector.isCollecting)
        }
        #expect(weakViewModel == nil)
        #expect(!collector.isCollecting)
    }

    // MARK: tracking display (M4)

    @Test func trackingDisplayDoesNotDependOnTheBackgroundSessionConfirming() throws {
        let rig = makeRig(access: .always, worksites: [try office()])
        // The iOS 18 session may never confirm (M4), so an Always user is shown the same thing in both.
        rig.locationState.updateStatus(.foregroundOnly)
        let unconfirmed = rig.viewModel.uiState.trackingDisplay
        rig.locationState.updateStatus(.backgroundActive)
        let confirmed = rig.viewModel.uiState.trackingDisplay
        #expect(unconfirmed == .on)
        #expect(confirmed == .on)
    }

    @Test func trackingDisplayByProducer() throws {
        #expect(makeRig(access: .whenInUse, worksites: [try office()]).viewModel.uiState.trackingDisplay == .whileAppOpen)
        #expect(makeRig(access: .always, worksites: [try office()]).viewModel.uiState.trackingDisplay == .on)
        #expect(makeRig(access: .always).viewModel.uiState.trackingDisplay == .off)
        #expect(makeRig(access: .none, worksites: [try office()]).viewModel.uiState.trackingDisplay == .off)
    }

    // MARK: proximity, fix, and distance

    @Test func mirrorsProximityFixAndStatus() throws {
        let rig = makeRig(access: .always, worksites: [try office()])
        rig.proximity.send(.inside)
        rig.locationState.publishLocation(fix())
        rig.locationState.updateStatus(.backgroundActive)
        #expect(rig.viewModel.uiState.proximity == .inside)
        #expect(rig.viewModel.uiState.latestLocation == fix())
        #expect(rig.viewModel.uiState.trackingStatus == .backgroundActive)
    }

    @Test func distanceIsFromTheLatestFixToTheWorksite() throws {
        let rig = makeRig(access: .always, worksites: [try office()])
        #expect(rig.viewModel.uiState.distanceMeters == nil)
        rig.locationState.publishLocation(fix())
        #expect(try #require(rig.viewModel.uiState.distanceMeters) < 1)
        // 0.01 degrees of latitude is about 1.1 km.
        rig.locationState.publishLocation(fix(latitude: 37.7849))
        let distance = try #require(rig.viewModel.uiState.distanceMeters)
        #expect(distance > 1_000 && distance < 1_200)
    }

    @Test func noDistanceWithoutAWorksite() {
        let rig = makeRig(access: .always)
        rig.locationState.publishLocation(fix())
        #expect(rig.viewModel.uiState.distanceMeters == nil)
    }

    // MARK: the detail screen's clock rows

    @Test func recordFollowsTheActiveWorksite() throws {
        let rig = makeRig(
            access: .always,
            worksites: [try office()],
            attendance: ["office": .init(lastClockIn: Self.noon), "other": .init(lastClockIn: Self.noon.addingTimeInterval(5))]
        )
        #expect(rig.viewModel.uiState.record.lastClockIn == Self.noon)
        rig.attendance.setAttendance([:])
        #expect(rig.viewModel.uiState.record == LocationAttendance())
    }

    @Test func detailClockOutShowsAnySourceOnlyWhenNewerThanTheClockIn() {
        let out = Self.noon.addingTimeInterval(3600)
        var state = LocationUiState()
        state.record = LocationAttendance(lastClockIn: Self.noon, lastClockOut: out, lastClockOutManual: false)
        #expect(state.detailClockOut == out) // Automatic clock-outs show on the detail screen.
        state.record = LocationAttendance(lastClockIn: out.addingTimeInterval(60), lastClockOut: out)
        #expect(state.detailClockOut == nil) // A later clock-in hides the stale clock-out.
        state.record = LocationAttendance(lastClockOut: out)
        #expect(state.detailClockOut == out)
        state.record = LocationAttendance()
        #expect(state.detailClockOut == nil)
    }

    // MARK: lifetime

    @Test func releasesViewModelWhenDropped() {
        weak var weakViewModel: LocationViewModel?
        do {
            let rig = makeRig(access: .always)
            weakViewModel = rig.viewModel
        }
        #expect(weakViewModel == nil)
    }
}
