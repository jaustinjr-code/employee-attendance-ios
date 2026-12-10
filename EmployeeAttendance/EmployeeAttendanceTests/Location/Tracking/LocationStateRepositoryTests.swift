import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct LocationStateRepositoryTests {
    private let fix = LocationSample(latitude: 1, longitude: 2, horizontalAccuracyMeters: 5, timestamp: Date(timeIntervalSince1970: 1))

    @Test func startsEmptyAndStopped() {
        let repo = DefaultLocationStateRepository()
        #expect(repo.currentLatestLocation == nil)
        #expect(repo.currentTrackingStatus == .stopped)
    }

    @Test func publishUpdatesTheLatestFixAndReplaysToLateSubscribers() {
        let repo = DefaultLocationStateRepository()
        repo.publishLocation(fix)
        var seen: [LocationSample?] = []
        let cancellable = repo.latestLocation.sink { seen.append($0) }
        #expect(repo.currentLatestLocation == fix)
        #expect(seen == [fix])
        withExtendedLifetime(cancellable) {}
    }

    @Test func statusPublishesOnlyOnChange() {
        let repo = DefaultLocationStateRepository()
        var seen: [TrackingStatus] = []
        let cancellable = repo.trackingStatus.sink { seen.append($0) }
        repo.updateStatus(.foregroundOnly)
        repo.updateStatus(.foregroundOnly)
        repo.updateStatus(.backgroundActive)
        #expect(seen == [.stopped, .foregroundOnly, .backgroundActive])
        withExtendedLifetime(cancellable) {}
    }
}
