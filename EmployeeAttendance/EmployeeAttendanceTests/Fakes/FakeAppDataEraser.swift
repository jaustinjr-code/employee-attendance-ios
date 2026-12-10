import Foundation
@testable import EmployeeAttendance

/// An `AppDataEraser` that only counts calls.
@MainActor final class FakeAppDataEraser: AppDataEraser {
    private(set) var eraseCount = 0
    func eraseAll() async { eraseCount += 1 }
}
