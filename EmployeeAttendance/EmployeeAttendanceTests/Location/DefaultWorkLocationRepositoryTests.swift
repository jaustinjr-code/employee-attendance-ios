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
}
