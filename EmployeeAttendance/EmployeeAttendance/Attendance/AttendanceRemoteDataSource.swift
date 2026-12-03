import Foundation

/// The "Remote" half of the pair behind `AttendanceRepository`: the seam for syncing attendance to a
/// backend. A no-op today.
protocol AttendanceRemoteDataSource: Sendable {
    func push(_ event: AttendanceEvent) async throws
    func delete(_ event: AttendanceEvent) async throws
}

/// No-op remote used while attendance is stored locally only.
struct StubAttendanceRemoteDataSource: AttendanceRemoteDataSource {
    func push(_ event: AttendanceEvent) async throws {}
    func delete(_ event: AttendanceEvent) async throws {}
}
