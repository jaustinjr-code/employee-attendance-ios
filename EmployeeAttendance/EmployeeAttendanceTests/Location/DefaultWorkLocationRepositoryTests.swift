import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct DefaultWorkLocationRepositoryTests {
    private func office(_ id: String, name: String? = nil) throws -> WorkLocation {
        try WorkLocation(id: id, name: name ?? id, latitude: 37, longitude: -122, radiusMeters: 100)
    }

    private func ids(_ repo: DefaultWorkLocationRepository) -> [String] {
        repo.currentWorkLocations.map(\.id)
    }

    @Test func registerPersistsAndBecomesActiveWhenNoneWasActive() throws {
        let store = InMemorySecureStore()
        let repo = DefaultWorkLocationRepository(store: store)

        repo.registerWorkLocation(try office("a"))

        #expect(repo.currentActiveWorkLocation?.id == "a")
        let reloaded = DefaultWorkLocationRepository(store: store)
        #expect(ids(reloaded) == ["a"])
        #expect(reloaded.currentActiveWorkLocation?.id == "a")
    }

    @Test func registeringSecondDoesNotStealActive() throws {
        let repo = DefaultWorkLocationRepository(store: InMemorySecureStore())
        repo.registerWorkLocation(try office("a"))
        repo.registerWorkLocation(try office("b"))
        #expect(repo.currentActiveWorkLocation?.id == "a")
        #expect(ids(repo) == ["a", "b"])
    }

    @Test func stateIsSeededFromTheStoreOnConstruction() throws {
        let store = InMemorySecureStore()
        let seed = DefaultWorkLocationRepository(store: store)
        seed.registerWorkLocation(try office("a"))
        seed.registerWorkLocation(try office("b"))
        seed.setActiveWorkLocation(id: "b")

        let repo = DefaultWorkLocationRepository(store: store)

        #expect(ids(repo) == ["a", "b"])
        #expect(repo.currentActiveWorkLocation?.id == "b")
    }

    @Test func setActiveUpdatesAndPersists() throws {
        let store = InMemorySecureStore()
        let repo = DefaultWorkLocationRepository(store: store)
        repo.registerWorkLocation(try office("a"))
        repo.registerWorkLocation(try office("b"))

        repo.setActiveWorkLocation(id: "b")

        #expect(repo.currentActiveWorkLocation?.id == "b")
        #expect(DefaultWorkLocationRepository(store: store).currentActiveWorkLocation?.id == "b")
    }

    @Test func setActiveWithUnknownIdIsNoOp() throws {
        let repo = DefaultWorkLocationRepository(store: InMemorySecureStore())
        repo.registerWorkLocation(try office("a"))
        repo.setActiveWorkLocation(id: "nope")
        #expect(repo.currentActiveWorkLocation?.id == "a")
    }

    @Test func removingActivePromotesAnother() throws {
        let repo = DefaultWorkLocationRepository(store: InMemorySecureStore())
        repo.registerWorkLocation(try office("a"))
        repo.registerWorkLocation(try office("b"))

        repo.removeWorkLocation(id: "a")

        #expect(ids(repo) == ["b"])
        #expect(repo.currentActiveWorkLocation?.id == "b")
    }

    @Test func removingNonActiveKeepsActive() throws {
        let repo = DefaultWorkLocationRepository(store: InMemorySecureStore())
        repo.registerWorkLocation(try office("a"))
        repo.registerWorkLocation(try office("b"))
        repo.removeWorkLocation(id: "b")
        #expect(repo.currentActiveWorkLocation?.id == "a")
    }

    @Test func removingLastClearsActive() throws {
        let store = InMemorySecureStore()
        let repo = DefaultWorkLocationRepository(store: store)
        repo.registerWorkLocation(try office("a"))

        repo.removeWorkLocation(id: "a")

        #expect(repo.currentWorkLocations.isEmpty)
        #expect(repo.currentActiveWorkLocation == nil)
        #expect(DefaultWorkLocationRepository(store: store).currentActiveWorkLocation == nil)
    }

    @Test func clearAllRemovesEverything() throws {
        let store = InMemorySecureStore()
        let repo = DefaultWorkLocationRepository(store: store)
        repo.registerWorkLocation(try office("a"))
        repo.registerWorkLocation(try office("b"))

        repo.clearAll()

        #expect(repo.currentWorkLocations.isEmpty)
        #expect(repo.currentActiveWorkLocation == nil)
        #expect(DefaultWorkLocationRepository(store: store).currentWorkLocations.isEmpty)
    }

    @Test func reRegisteringSameIdReplacesInPlaceAndSyncsActive() throws {
        let repo = DefaultWorkLocationRepository(store: InMemorySecureStore())
        repo.registerWorkLocation(try office("a", name: "Old"))
        repo.registerWorkLocation(try office("b"))

        repo.registerWorkLocation(try office("a", name: "New"))

        #expect(ids(repo) == ["a", "b"])
        #expect(repo.currentActiveWorkLocation?.name == "New")
    }

    @Test func corruptStoreSeedsEmptyRepositoryInsteadOfCrashing() {
        let store = InMemorySecureStore()
        store.setRawData(Data("not json".utf8), forKey: DefaultWorkLocationRepository.storeKey)
        let repo = DefaultWorkLocationRepository(store: store)
        #expect(repo.currentWorkLocations.isEmpty)
        #expect(repo.currentActiveWorkLocation == nil)
    }

    @Test func publishersReplayCurrentValue() throws {
        let repo = DefaultWorkLocationRepository(store: InMemorySecureStore())
        repo.registerWorkLocation(try office("a"))
        var seen: [String?] = []
        let cancellable = repo.activeWorkLocation.sink { seen.append($0?.id) }
        repo.registerWorkLocation(try office("b"))
        repo.setActiveWorkLocation(id: "b")
        withExtendedLifetime(cancellable) {}
        #expect(seen == ["a", "b"])
    }

    @Test func mutationsAreMirroredToRemoteAndFailuresAreContained() async throws {
        let remote = FakeWorkLocationRemoteDataSource()
        remote.shouldFail = true
        let repo = DefaultWorkLocationRepository(store: InMemorySecureStore(), remote: remote)

        repo.registerWorkLocation(try office("a"))
        repo.removeWorkLocation(id: "a")
        await repo.waitForRemoteSync()

        #expect(remote.pushed.map(\.id) == ["a"])
        #expect(remote.deletedIds == ["a"])
        #expect(repo.currentWorkLocations.isEmpty)
    }

    // MARK: Unreadable store

    private let key = DefaultWorkLocationRepository.storeKey

    private func makeDegraded(
        seed: [String] = ["a"],
        activeId: String? = nil
    ) throws -> (repo: DefaultWorkLocationRepository, store: InMemorySecureStore, signal: FakeProtectedDataSignal, original: Data) {
        let store = InMemorySecureStore()
        let seeding = DefaultWorkLocationRepository(store: store)
        for id in seed { seeding.registerWorkLocation(try office(id)) }
        if let activeId { seeding.setActiveWorkLocation(id: activeId) }
        let original = try #require(store.rawData(forKey: key))
        store.setUnavailable(true, forKey: key)
        let signal = FakeProtectedDataSignal()
        let repo = DefaultWorkLocationRepository(store: store)
        signal.drive(repo)
        return (repo, store, signal, original)
    }

    @Test func aRepositoryDoesNotOverwriteAnUnreadableEntry() throws {
        let (degraded, store, _, original) = try makeDegraded()
        #expect(degraded.currentWorkLocations.isEmpty) // degraded, did not crash

        degraded.registerWorkLocation(try office("b"))

        #expect(ids(degraded) == ["b"]) // works in memory
        #expect(store.rawData(forKey: key) == original) // real data survives
    }

    @Test func reseedWhileStillUnreadableChangesNothing() throws {
        let (degraded, store, signal, original) = try makeDegraded()
        degraded.registerWorkLocation(try office("b"))

        signal.fire()

        #expect(ids(degraded) == ["b"])
        #expect(store.rawData(forKey: key) == original)
    }

    @Test func reseedMergesStoredWorksitesWithOnesRegisteredWhileDegraded() throws {
        let (degraded, store, signal, _) = try makeDegraded(seed: ["a", "c"])
        degraded.registerWorkLocation(try office("b"))

        store.setUnavailable(false, forKey: key)
        signal.fire()

        #expect(ids(degraded) == ["a", "c", "b"]) // stored first, then in-memory
        #expect(DefaultWorkLocationRepository(store: store).currentWorkLocations.map(\.id) == ["a", "c", "b"]) // written back
    }

    @Test func reseedKeepsTheInMemoryEditWhenTheSameIdWasRegisteredWhileDegraded() throws {
        let (degraded, store, signal, _) = try makeDegraded(seed: ["a"])
        degraded.registerWorkLocation(try office("a", name: "Edited"))

        store.setUnavailable(false, forKey: key)
        signal.fire()

        #expect(degraded.currentWorkLocations.map(\.name) == ["Edited"])
    }

    @Test func reseedDoesNotResurrectAWorksiteRemovedWhileDegraded() throws {
        let (degraded, store, signal, _) = try makeDegraded(seed: ["a", "b"])
        degraded.registerWorkLocation(try office("b"))
        degraded.removeWorkLocation(id: "b")

        store.setUnavailable(false, forKey: key)
        signal.fire()

        #expect(ids(degraded) == ["a"])
    }

    @Test func reseedActiveIsTheInMemoryOneElseTheStoredOne() throws {
        let (untouched, store1, signal1, _) = try makeDegraded(seed: ["a", "b"], activeId: "b")
        store1.setUnavailable(false, forKey: key)
        signal1.fire()
        #expect(untouched.currentActiveWorkLocation?.id == "b") // stored active adopted

        let (edited, store2, signal2, _) = try makeDegraded(seed: ["a", "b"], activeId: "b")
        edited.registerWorkLocation(try office("z"))
        store2.setUnavailable(false, forKey: key)
        signal2.fire()
        #expect(edited.currentActiveWorkLocation?.id == "z") // the user's latest action wins
    }

    @Test func reseedPublishesTheMergedStateAndPersistsAgain() throws {
        let (degraded, store, signal, _) = try makeDegraded()
        var seen: [[String]] = []
        let cancellable = degraded.workLocations.sink { seen.append($0.map(\.id)) }
        store.setUnavailable(false, forKey: key)

        signal.fire()
        degraded.registerWorkLocation(try office("n")) // the latch was reset, so this persists

        #expect(seen.first == [] && seen.contains(["a"]))
        #expect(DefaultWorkLocationRepository(store: store).currentWorkLocations.map(\.id) == ["a", "n"])
        withExtendedLifetime(cancellable) {}
    }

    @Test func clearAllWhileDegradedRemovesTheUnreadableEntryAndPersistsAgain() throws {
        let (degraded, store, _, original) = try makeDegraded()
        degraded.registerWorkLocation(try office("b"))

        degraded.clearAll()

        #expect(store.rawData(forKey: key) != original)
        store.setUnavailable(false, forKey: key)
        #expect(DefaultWorkLocationRepository(store: store).currentWorkLocations.isEmpty) // "a" is gone for good
        degraded.registerWorkLocation(try office("c"))
        #expect(DefaultWorkLocationRepository(store: store).currentWorkLocations.map(\.id) == ["c"]) // persists again
    }
}
