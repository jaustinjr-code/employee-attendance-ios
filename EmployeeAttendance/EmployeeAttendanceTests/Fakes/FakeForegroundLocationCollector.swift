import Foundation
@testable import EmployeeAttendance

/// A `ForegroundLocationCollector` that only records calls.
@MainActor final class FakeForegroundLocationCollector: ForegroundLocationCollector {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var isCollecting = false

    func start() {
        startCount += 1
        isCollecting = true
    }

    func stop() {
        stopCount += 1
        isCollecting = false
    }
}
