import Foundation
@testable import EmployeeAttendance

@MainActor final class FakeAttendanceRemoteDataSource: AttendanceRemoteDataSource {
    private(set) var pushed: [AttendanceEvent] = []
    private(set) var deleted: [AttendanceEvent] = []
    var shouldFail = false

    func push(_ event: AttendanceEvent) async throws {
        pushed.append(event)
        if shouldFail { throw FakeRemoteError() }
    }

    func delete(_ event: AttendanceEvent) async throws {
        deleted.append(event)
        if shouldFail { throw FakeRemoteError() }
    }
}
