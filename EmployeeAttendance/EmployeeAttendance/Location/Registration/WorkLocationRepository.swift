import Combine
import Foundation
import OSLog

/// Source of the user's registered worksites and which one is active for tracking.
///
/// ### Single active location
/// Exactly one worksite is active at a time. `LocationFeatureCoordinator` registers a region only for
/// that one, matching the proximity engine's single-active-target assumption (overview section 8).
/// Several may be registered, but only one is watched.
protocol WorkLocationRepository: AnyObject {
    /// All registered worksites, in registration order. Replays the current value.
    var workLocations: AnyPublisher<[WorkLocation], Never> { get }
    var currentWorkLocations: [WorkLocation] { get }

    /// The worksite being tracked, or `nil` if none is registered. Replays the current value.
    var activeWorkLocation: AnyPublisher<WorkLocation?, Never> { get }
    var currentActiveWorkLocation: WorkLocation? { get }

    /// Selects which registered worksite is active. No-op if `id` is unknown.
    func setActiveWorkLocation(id: String)

    /// Registers a worksite, replacing any with the same id. Becomes active if none was active.
    func registerWorkLocation(_ location: WorkLocation)

    /// Removes a worksite. If it was active, the first remaining one becomes active.
    func removeWorkLocation(id: String)

    /// Removes every worksite and clears the active selection. Backs "delete all data".
    func clearAll()
}

/// Persistent `WorkLocationRepository` over a `SecureStore`, with a best-effort remote mirror.
///
/// The store is the source of truth: state is seeded from it at construction and every mutation
/// writes back, so registrations survive relaunch. Every mutation is a synchronous read-modify-write
/// on the main actor with no `await`, so callers cannot interleave (the Swift form of `@Synchronized`).
final class DefaultWorkLocationRepository: WorkLocationRepository {
    /// On-disk shape. Carries a schema version from day one (ADR 0002).
    private struct Stored: Codable {
        var schemaVersion = 1
        var locations: [WorkLocation]
        var activeId: String?
    }

    static let storeKey = "work_locations"

    var workLocations: AnyPublisher<[WorkLocation], Never> { workLocationsSubject.eraseToAnyPublisher() }
    var currentWorkLocations: [WorkLocation] { workLocationsSubject.value }
    var activeWorkLocation: AnyPublisher<WorkLocation?, Never> { activeSubject.eraseToAnyPublisher() }
    var currentActiveWorkLocation: WorkLocation? { activeSubject.value }

    private let store: any SecureStore
    private let remote: any WorkLocationRemoteDataSource
    private let mirror = BestEffortMirror(label: "WorkLocation")
    private let workLocationsSubject: CurrentValueSubject<[WorkLocation], Never>
    private let activeSubject: CurrentValueSubject<WorkLocation?, Never>
    private let logger = AppLog.logger("WorkLocationRepository")
    /// False when the stored worksites could not be read. Writing then would overwrite real data, so
    /// the repository degrades to in-memory only.
    private var canPersist = true

    init(store: any SecureStore, remote: any WorkLocationRemoteDataSource = StubWorkLocationRemoteDataSource()) {
        self.store = store
        self.remote = remote
        // A corrupt payload loads as nil (SecureStore contract) and seeds an empty repository. An
        // unavailable one also seeds empty, but must never be written over.
        let stored: Stored?
        do {
            stored = try store.load(Stored.self, forKey: Self.storeKey)
        } catch {
            logger.error("stored worksites unavailable; running in memory without persisting")
            stored = nil
            canPersist = false
        }
        let locations = stored?.locations ?? []
        // Guard against a dangling active id: fall back to the first stored worksite.
        let active = locations.first { $0.id == stored?.activeId } ?? locations.first
        workLocationsSubject = CurrentValueSubject(locations)
        activeSubject = CurrentValueSubject(active)
        logger.debug("init: loaded \(locations.count) location(s)")
    }

    func setActiveWorkLocation(id: String) {
        guard let target = workLocationsSubject.value.first(where: { $0.id == id }) else {
            logger.warning("setActiveWorkLocation: unknown id; ignoring")
            return
        }
        activeSubject.send(target)
        persist()
    }

    func registerWorkLocation(_ location: WorkLocation) {
        var locations = workLocationsSubject.value
        if let index = locations.firstIndex(where: { $0.id == location.id }) {
            locations[index] = location
        } else {
            locations.append(location)
        }
        workLocationsSubject.send(locations)
        if activeSubject.value == nil || activeSubject.value?.id == location.id {
            // Becomes active when none was, and keeps the active reference in sync when the active
            // worksite is edited.
            activeSubject.send(location)
        }
        persist()
        let remote = remote
        mirror.enqueue { try await remote.pushWorkLocation(location) }
    }

    func removeWorkLocation(id: String) {
        let locations = workLocationsSubject.value.filter { $0.id != id }
        workLocationsSubject.send(locations)
        if activeSubject.value?.id == id {
            activeSubject.send(locations.first)
        }
        persist()
        let remote = remote
        mirror.enqueue { try await remote.deleteWorkLocation(id: id) }
    }

    func clearAll() {
        workLocationsSubject.send([])
        activeSubject.send(nil)
        persist()
    }

    /// Suspends until queued remote mirroring has run. For tests.
    func waitForRemoteSync() async {
        await mirror.waitUntilIdle()
    }

    private func persist() {
        guard canPersist else { return }
        store.save(
            Stored(locations: workLocationsSubject.value, activeId: activeSubject.value?.id),
            forKey: Self.storeKey
        )
    }
}
