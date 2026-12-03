import Foundation

/// The "Remote" half of the Local + Remote pair behind `WorkLocationRepository` (parity W9). It is
/// the seam for a future where an employer provisions worksites centrally and the app syncs them
/// down. Intentionally unused by the UI today, but the repository depends on this protocol so a real
/// backend client drops in without touching the repository or its consumers.
protocol WorkLocationRemoteDataSource: Sendable {
    /// Fetches server-provisioned worksites. Empty while there is no backend.
    func fetchProvisionedWorkLocations() async throws -> [WorkLocation]

    /// Pushes a locally registered worksite. A no-op until a backend exists.
    func pushWorkLocation(_ location: WorkLocation) async throws

    /// Tells the backend a worksite was removed. A no-op until a backend exists.
    func deleteWorkLocation(id: String) async throws
}

/// No-op remote used while the app is local-only.
struct StubWorkLocationRemoteDataSource: WorkLocationRemoteDataSource {
    func fetchProvisionedWorkLocations() async throws -> [WorkLocation] { [] }
    func pushWorkLocation(_ location: WorkLocation) async throws {}
    func deleteWorkLocation(id: String) async throws {}
}
