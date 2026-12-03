import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct ForegroundLocationCollectorTests {
    private let fix = LocationSample(latitude: 1, longitude: 2, horizontalAccuracyMeters: 5, timestamp: Date(timeIntervalSince1970: 1))

    private func make(proximity: ProximityState = .unknown) -> (DefaultForegroundLocationCollector, FakeLocationTracker, FakeLocationStateRepository, CurrentValueSubject<ProximityState, Never>) {
        let tracker = FakeLocationTracker()
        let state = FakeLocationStateRepository()
        let subject = CurrentValueSubject<ProximityState, Never>(proximity)
        let collector = DefaultForegroundLocationCollector(tracker: tracker, locationState: state, proximity: subject.eraseToAnyPublisher())
        return (collector, tracker, state, subject)
    }

    private func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    @Test func startOpensOneStreamWithTheCadenceForTheCurrentProximity() {
        let (collector, tracker, _, _) = make(proximity: .inside)
        collector.start()
        #expect(collector.isCollecting)
        #expect(tracker.requestedConfigs.map(\.priority) == [.balanced])
        #expect(tracker.requestedConfigs.map(\.minimumIntervalSeconds) == [0]) // the collector filters
    }

    @Test func startIsIdempotent() {
        let (collector, tracker, _, _) = make()
        collector.start()
        collector.start()
        #expect(tracker.requestedConfigs.count == 1)
    }

    @Test func fixesArePublished() async {
        let (collector, tracker, state, _) = make()
        collector.start()
        tracker.emit(fix)
        await settle()
        #expect(state.currentLatestLocation == fix)
    }

    @Test func aChangeOfAccuracyTierSwapsTheStreamAndNeverHoldsTwoOpen() async {
        let (collector, tracker, _, proximity) = make(proximity: .unknown)
        collector.start()

        proximity.send(.inside)
        await settle()

        #expect(tracker.requestedConfigs.map(\.priority) == [.highAccuracy, .balanced])
        #expect(tracker.openStreamCount == 1)
    }

    @Test func aChangeOnlyOfIntervalSwapsTheFilterWithoutReopening() async {
        let (collector, tracker, state, proximity) = make(proximity: .inside)
        collector.start()

        proximity.send(.outside) // balanced and lowPower share one live configuration
        await settle()

        #expect(tracker.requestedConfigs.count == 1)
        // The new, longer interval applies in place: the first fix passes, a fix 40 s later does not.
        tracker.emit(fix)
        tracker.emit(LocationSample(latitude: 1, longitude: 2, horizontalAccuracyMeters: 5, timestamp: fix.timestamp.addingTimeInterval(40)))
        await settle()
        #expect(state.published.count == 1)
    }

    @Test func aStreamThatEndedIsReopenedByTheNextStart() async {
        let (collector, tracker, _, _) = make()
        collector.start()

        tracker.finish()
        await settle()
        collector.start()

        #expect(tracker.requestedConfigs.count == 2)
    }

    @Test func stopClosesTheStreamAndIgnoresLaterProximityChanges() async {
        let (collector, tracker, _, proximity) = make()
        collector.start()

        collector.stop()
        proximity.send(.inside)
        await settle()

        #expect(!collector.isCollecting)
        #expect(tracker.openStreamCount == 0)
        #expect(tracker.requestedConfigs.count == 1)
    }

    @Test func canRestartAfterStop() {
        let (collector, tracker, _, _) = make()
        collector.start()
        collector.stop()
        collector.start()
        #expect(tracker.requestedConfigs.count == 2)
    }

    @Test func theCollectorDoesNotLeak() async {
        let tracker = FakeLocationTracker()
        let subject = CurrentValueSubject<ProximityState, Never>(.unknown)
        weak var weakCollector: DefaultForegroundLocationCollector?
        do {
            let collector = DefaultForegroundLocationCollector(tracker: tracker, locationState: FakeLocationStateRepository(), proximity: subject.eraseToAnyPublisher())
            collector.start()
            weakCollector = collector
        }
        await settle()
        #expect(weakCollector == nil)
        #expect(tracker.openStreamCount == 0)
    }
}
