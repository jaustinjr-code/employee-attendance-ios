import Foundation
@testable import EmployeeAttendance

/// A `BackgroundLocationSession` the OS never confirms on its own: a test calls `confirm()` or
/// `suspend()` to model the system's answer.
@MainActor final class FakeBackgroundLocationSession: BackgroundLocationSession {
    var onActiveChange: (@MainActor (Bool) -> Void)?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var isRunning = false

    func start() {
        startCount += 1
        isRunning = true
    }

    func stop() {
        stopCount += 1
        isRunning = false
    }

    /// The OS confirms the session is active.
    func confirm() { onActiveChange?(true) }

    /// The OS suspends or ends the session.
    func suspend() { onActiveChange?(false) }
}
