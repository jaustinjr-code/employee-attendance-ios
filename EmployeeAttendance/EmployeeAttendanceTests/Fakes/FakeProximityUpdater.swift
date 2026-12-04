import Foundation
@testable import EmployeeAttendance

/// A `ProximityUpdater` that records what the coordinator feeds it.
@MainActor final class FakeProximityUpdater: ProximityUpdater {
    private(set) var samples: [LocationSample] = []
    private(set) var targets: [GeofenceTarget] = []
    private(set) var resetCount = 0

    func onLocation(_ sample: LocationSample, target: GeofenceTarget) {
        samples.append(sample)
        targets.append(target)
    }

    func reset() { resetCount += 1 }
}
