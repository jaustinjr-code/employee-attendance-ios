import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct LocationTrackingControllerTests {
    private let always = LocationPermissionState(accessLevel: .always, isPrecise: true)
    private let whenInUse = LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)
    private let none = LocationPermissionState.notDetermined
    private let fix = LocationSample(latitude: 1, longitude: 2, horizontalAccuracyMeters: 5, timestamp: Date(timeIntervalSince1970: 1))

    private func make() -> (LocationTrackingController, FakeSignificantLocationMonitor, FakeLocationStateRepository) {
        let monitor = FakeSignificantLocationMonitor()
        let state = FakeLocationStateRepository()
        return (LocationTrackingController(monitor: monitor, locationState: state), monitor, state)
    }

    @Test func alwaysWithWorksiteStartsMonitoringAndReportsBackgroundActive() {
        let (controller, monitor, state) = make()

        let producer = controller.sync(permission: always, hasActiveWorksite: true)

        #expect(producer == .background)
        #expect(monitor.isRunning)
        #expect(state.currentTrackingStatus == .backgroundActive)
    }

    @Test func aDeviceThatCannotMonitorReportsForegroundOnly() {
        let (controller, monitor, state) = make()
        monitor.canStart = false

        controller.sync(permission: always, hasActiveWorksite: true)

        #expect(!monitor.isRunning)
        #expect(state.currentTrackingStatus == .foregroundOnly) // Never claims a state the OS did not give.
    }

    @Test func fixesFromMonitoringArePublished() {
        let (controller, monitor, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)

        monitor.deliver(fix)

        #expect(state.currentLatestLocation == fix)
    }

    @Test func repeatedSyncActsOnlyOnTransitions() {
        let (controller, monitor, _) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        controller.sync(permission: always, hasActiveWorksite: true)
        #expect(monitor.isRunning)
        #expect(monitor.stopCalls == 0)
    }

    @Test func whenInUseRunsNothingAndReportsForegroundOnly() {
        let (controller, monitor, state) = make()

        let producer = controller.sync(permission: whenInUse, hasActiveWorksite: true)

        #expect(producer == .foreground)
        #expect(!monitor.isRunning) // The foreground collector supplies fixes, not us.
        #expect(state.currentTrackingStatus == .foregroundOnly)
    }

    @Test(arguments: [(LocationAccessLevel.none, true), (.always, false), (.whenInUse, false)])
    func noGrantOrNoWorksiteIsStopped(access: LocationAccessLevel, worksite: Bool) {
        let (controller, monitor, state) = make()

        let producer = controller.sync(permission: LocationPermissionState(accessLevel: access), hasActiveWorksite: worksite)

        #expect(producer == .none)
        #expect(!monitor.isRunning)
        #expect(state.currentTrackingStatus == .stopped)
    }

    @Test func monitoringNeverStartsWithoutAlwaysAndAWorksite() {
        let (controller, monitor, _) = make()
        controller.sync(permission: whenInUse, hasActiveWorksite: true)
        controller.sync(permission: none, hasActiveWorksite: true)
        controller.sync(permission: always, hasActiveWorksite: false)
        #expect(monitor.startCalls == 0)
    }

    @Test func downgradingToWhenInUseStopsMonitoring() {
        let (controller, monitor, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)

        controller.sync(permission: whenInUse, hasActiveWorksite: true)

        #expect(!monitor.isRunning)
        #expect(state.currentTrackingStatus == .foregroundOnly)
    }

    @Test func removingTheWorksiteStopsMonitoring() {
        let (controller, monitor, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        controller.sync(permission: always, hasActiveWorksite: false)
        #expect(!monitor.isRunning)
        #expect(state.currentTrackingStatus == .stopped)
    }

    @Test func aFixArrivingAfterLeavingTheBackgroundProducerIsIgnored() {
        let (controller, monitor, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        controller.sync(permission: none, hasActiveWorksite: true)

        monitor.onLocation?(fix) // A stale callback that was already in flight.

        #expect(state.currentLatestLocation == nil)
    }

    @Test func stopEndsEverythingRegardlessOfPermission() {
        let (controller, monitor, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)

        controller.stop()

        #expect(!monitor.isRunning)
        #expect(state.currentTrackingStatus == .stopped)
    }

    @Test func monitoringCanRestartAfterStopping() {
        let (controller, monitor, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        controller.sync(permission: none, hasActiveWorksite: true)
        controller.sync(permission: always, hasActiveWorksite: true)
        #expect(monitor.isRunning)
        #expect(state.currentTrackingStatus == .backgroundActive)
    }

    @Test func theControllerDoesNotLeak() {
        let monitor = FakeSignificantLocationMonitor()
        weak var weakController: LocationTrackingController?
        do {
            let controller = LocationTrackingController(monitor: monitor, locationState: FakeLocationStateRepository())
            controller.sync(permission: always, hasActiveWorksite: true)
            weakController = controller
        }
        #expect(weakController == nil)
    }
}
