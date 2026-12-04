import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct LocationTrackingControllerTests {
    private let always = LocationPermissionState(accessLevel: .always, isPrecise: true)
    private let whenInUse = LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)
    private let none = LocationPermissionState.notDetermined
    private let fix = LocationSample(latitude: 1, longitude: 2, horizontalAccuracyMeters: 5, timestamp: Date(timeIntervalSince1970: 1))

    private func make() -> (LocationTrackingController, FakeBackgroundLocationSession, FakeLocationTracker, FakeLocationStateRepository) {
        let session = FakeBackgroundLocationSession()
        let tracker = FakeLocationTracker()
        let state = FakeLocationStateRepository()
        return (LocationTrackingController(session: session, tracker: tracker, locationState: state), session, tracker, state)
    }

    /// Lets the stream-draining task run.
    private func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    @Test func alwaysWithWorksiteStartsSessionAndStreamButDoesNotClaimBackgroundActive() {
        let (controller, session, tracker, state) = make()

        let producer = controller.sync(permission: always, hasActiveWorksite: true)

        #expect(producer == .background)
        #expect(session.isRunning)
        #expect(tracker.requestedConfigs == [.background])
        #expect(state.currentTrackingStatus == .foregroundOnly) // not confirmed yet (T5)
        #expect(!state.statusUpdates.contains(.backgroundActive))
    }

    @Test func onlyTheSessionsConfirmationSetsBackgroundActive() {
        let (controller, session, _, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)

        session.confirm()
        #expect(state.currentTrackingStatus == .backgroundActive)

        controller.sync(permission: always, hasActiveWorksite: true) // a re-sync keeps it
        #expect(state.currentTrackingStatus == .backgroundActive)

        session.suspend()
        #expect(state.currentTrackingStatus == .foregroundOnly)
    }

    @Test func fixesFromTheBackgroundStreamArePublished() async {
        let (controller, _, tracker, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)

        tracker.emit(fix)
        await settle()

        #expect(state.currentLatestLocation == fix)
    }

    @Test func repeatedSyncDoesNotOpenASecondStream() {
        let (controller, _, tracker, _) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        controller.sync(permission: always, hasActiveWorksite: true)
        #expect(tracker.requestedConfigs.count == 1)
    }

    @Test func whenInUseRunsNothingAndReportsForegroundOnly() {
        let (controller, session, tracker, state) = make()

        let producer = controller.sync(permission: whenInUse, hasActiveWorksite: true)

        #expect(producer == .foreground)
        #expect(!session.isRunning)
        #expect(tracker.requestedConfigs.isEmpty) // the foreground collector supplies fixes, not us
        #expect(state.currentTrackingStatus == .foregroundOnly)
    }

    @Test(arguments: [(LocationAccessLevel.none, true), (.always, false), (.whenInUse, false)])
    func noGrantOrNoWorksiteIsStopped(access: LocationAccessLevel, worksite: Bool) {
        let (controller, session, tracker, state) = make()
        let permission = LocationPermissionState(accessLevel: access)

        let producer = controller.sync(permission: permission, hasActiveWorksite: worksite)

        #expect(producer == .none)
        #expect(!session.isRunning)
        #expect(tracker.requestedConfigs.isEmpty)
        #expect(state.currentTrackingStatus == .stopped)
    }

    @Test func downgradingToWhenInUseEndsTheSessionAndTheStream() async {
        let (controller, session, tracker, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        session.confirm()

        controller.sync(permission: whenInUse, hasActiveWorksite: true)
        await settle()

        #expect(!session.isRunning)
        #expect(tracker.openStreamCount == 0)
        #expect(state.currentTrackingStatus == .foregroundOnly)
    }

    @Test func aConfirmationArrivingAfterLeavingTheBackgroundProducerIsIgnored() {
        let (controller, session, _, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        controller.sync(permission: none, hasActiveWorksite: true)

        session.confirm()

        #expect(state.currentTrackingStatus == .stopped)
    }

    @Test func stopEndsEverythingRegardlessOfPermission() async {
        let (controller, session, tracker, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        session.confirm()

        controller.stop()
        await settle()

        #expect(!session.isRunning)
        #expect(tracker.openStreamCount == 0)
        #expect(state.currentTrackingStatus == .stopped)
    }

    @Test func resyncAfterStopRestartsAndNeedsANewConfirmation() {
        let (controller, session, _, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        session.confirm()
        controller.stop()

        controller.sync(permission: always, hasActiveWorksite: true)

        #expect(state.currentTrackingStatus == .foregroundOnly)
    }

    @Test func revalidateReplacesAnUnconfirmedSession() {
        let (controller, session, tracker, state) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        session.suspend() // the session reported false: created before the app was in direct use
        #expect(session.startCount == 1)

        controller.revalidate()

        #expect(session.startCount == 2)
        #expect(session.stopCount >= 1)
        #expect(session.isRunning)
        #expect(tracker.requestedConfigs.count == 1) // the stream is kept
        #expect(state.currentTrackingStatus == .foregroundOnly)
        session.confirm()
        #expect(state.currentTrackingStatus == .backgroundActive)
    }

    @Test func revalidateLeavesAConfirmedSessionAndOtherProducersAlone() {
        let (controller, session, _, _) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        session.confirm()
        controller.revalidate()
        #expect(session.startCount == 1)

        controller.sync(permission: whenInUse, hasActiveWorksite: true)
        let starts = session.startCount
        controller.revalidate()
        #expect(session.startCount == starts)
    }

    @Test func aStreamThatEndedIsReopenedByTheNextSync() async {
        let (controller, _, tracker, _) = make()
        controller.sync(permission: always, hasActiveWorksite: true)

        tracker.finish()
        await settle()
        controller.sync(permission: always, hasActiveWorksite: true)

        #expect(tracker.requestedConfigs.count == 2)
        #expect(tracker.openStreamCount == 1)
    }

    @Test func aStreamThatEndedIsReopenedByTheNextRevalidate() async {
        let (controller, session, tracker, _) = make()
        controller.sync(permission: always, hasActiveWorksite: true)
        session.confirm() // Only the stream is gone; the session is healthy.
        tracker.finish()
        await settle()

        controller.revalidate()

        #expect(tracker.requestedConfigs.count == 2)
        #expect(tracker.openStreamCount == 1)
        #expect(session.startCount == 1) // The confirmed session was left alone.
    }

    @Test func theControllerDoesNotLeak() async {
        let session = FakeBackgroundLocationSession()
        let tracker = FakeLocationTracker()
        weak var weakController: LocationTrackingController?
        do {
            let controller = LocationTrackingController(session: session, tracker: tracker, locationState: FakeLocationStateRepository())
            controller.sync(permission: always, hasActiveWorksite: true)
            weakController = controller
        }
        await settle()
        #expect(weakController == nil)
        #expect(tracker.openStreamCount == 0)
    }
}
