import Foundation
@testable import EmployeeAttendance

/// A `SignificantLocationMonitor` a test drives by hand. Follows the contract: `start()` is idempotent
/// and reports whether monitoring runs, and `deliver(_:)` reaches `onLocation` only while running.
@MainActor final class FakeSignificantLocationMonitor: SignificantLocationMonitor {
    var onLocation: (@MainActor (LocationSample) -> Void)?
    /// What `start()` reports. False models a device without significant-change support.
    var canStart = true
    private(set) var isRunning = false
    /// Calls to `start()`, including repeats.
    private(set) var startCalls = 0
    private(set) var stopCalls = 0

    @discardableResult
    func start() -> Bool {
        startCalls += 1
        isRunning = canStart
        return canStart
    }

    func stop() {
        stopCalls += 1
        isRunning = false
    }

    /// Delivers a fix as the system would, but only while running.
    func deliver(_ sample: LocationSample) {
        guard isRunning else { return }
        onLocation?(sample)
    }
}
