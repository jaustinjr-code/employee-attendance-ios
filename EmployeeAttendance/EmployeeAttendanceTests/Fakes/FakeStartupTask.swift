import Foundation
@testable import EmployeeAttendance

/// Counts starts. Optionally throws, to prove a failing task is contained.
@MainActor final class FakeStartupTask: StartupTask {
    let name: String
    private(set) var startCount = 0
    var error: (any Error)?

    init(name: String = "recording", error: (any Error)? = nil) {
        self.name = name
        self.error = error
    }

    func run() async throws {
        startCount += 1
        if let error { throw error }
    }
}
