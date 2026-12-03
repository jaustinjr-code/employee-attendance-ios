import Foundation
@testable import EmployeeAttendance

/// Records calls made by `DefaultWorkLocationRepository`'s remote mirror. A main-actor class, so no locking or `@unchecked Sendable` is needed.
@MainActor final class FakeWorkLocationRemoteDataSource: WorkLocationRemoteDataSource {
    private(set) var pushed: [WorkLocation] = []
    private(set) var deletedIds: [String] = []
    var shouldFail = false

    func fetchProvisionedWorkLocations() async throws -> [WorkLocation] { [] }

    func pushWorkLocation(_ location: WorkLocation) async throws {
        pushed.append(location)
        if shouldFail { throw FakeRemoteError() }
    }

    func deleteWorkLocation(id: String) async throws {
        deletedIds.append(id)
        if shouldFail { throw FakeRemoteError() }
    }
}
