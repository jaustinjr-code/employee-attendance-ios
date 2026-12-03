import CoreLocation
import Foundation
import Testing
@testable import EmployeeAttendance

struct LocationRequestConfigTests {
    private func sample(at seconds: TimeInterval) -> LocationSample {
        LocationSample(latitude: 0, longitude: 0, horizontalAccuracyMeters: 5, timestamp: Date(timeIntervalSince1970: seconds))
    }

    @Test(arguments: [-1.0, Double.nan, Double.infinity])
    func invalidIntervalIsRejected(interval: Double) {
        #expect(throws: LocationRequestConfigError.self) {
            try LocationRequestConfig(priority: .balanced, minimumIntervalSeconds: interval)
        }
    }

    @Test func zeroIntervalIsAllowed() throws {
        #expect(try LocationRequestConfig(priority: .balanced, minimumIntervalSeconds: 0).minimumIntervalSeconds == 0)
    }

    @Test func backgroundIsLowerPowerThanTheForegroundPolicy() {
        let acquiring = LocationPowerPolicy.foregroundConfig(proximity: .unknown)
        #expect(LocationRequestConfig.background.minimumIntervalSeconds > acquiring.minimumIntervalSeconds)
        #expect(LocationRequestConfig.background.priority == .lowPower)
    }

    @Test func priorityMapsToLiveConfiguration() {
        #expect(LocationPriority.highAccuracy.liveConfiguration == .otherNavigation)
        #expect(LocationPriority.balanced.liveConfiguration == .default)
        #expect(LocationPriority.lowPower.liveConfiguration == .default)
    }

    @Test func filterDropsFixesInsideTheIntervalAndKeepsLaterOnes() {
        var filter = MinimumIntervalFilter(intervalSeconds: 30)
        let results = [0, 10, 29.9, 30, 45, 60].map { filter.accept(sample(at: $0)) }
        // 45 is measured from the last ACCEPTED fix (30), not from the last offered one.
        #expect(results == [true, false, false, true, false, true])
    }

    @Test func zeroIntervalFilterAcceptsEverything() {
        var filter = MinimumIntervalFilter(intervalSeconds: 0)
        let results = [0, 0].map { filter.accept(sample(at: $0)) }
        #expect(results == [true, true])
    }
}
