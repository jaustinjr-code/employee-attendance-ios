import Foundation

/// The "Remote" half of the Local + Remote pair behind `WorkLocationRepository` (parity W9). It is
/// the seam for a future backend that mirrors worksite changes. Add a fetch method when provisioning is
/// designed; nothing needs one today. The repository depends on this protocol so a real
/// backend client drops in without touching the repository or its consumers.
protocol WorkLocationRemoteDataSource: Sendable {
    /// Pushes a locally registered worksite. A no-op until a backend exists.
    func pushWorkLocation(_ location: WorkLocation) async throws

    /// Tells the backend a worksite was removed. A no-op until a backend exists.
    func deleteWorkLocation(id: String) async throws
}

/// No-op remote used while the app is local-only.
struct StubWorkLocationRemoteDataSource: WorkLocationRemoteDataSource {
    func pushWorkLocation(_ location: WorkLocation) async throws {}
    func deleteWorkLocation(id: String) async throws {}
}
