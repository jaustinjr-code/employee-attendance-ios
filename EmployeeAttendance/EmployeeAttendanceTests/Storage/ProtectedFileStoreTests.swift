import Foundation
import Testing
@testable import EmployeeAttendance

#if targetEnvironment(simulator)
private nonisolated let runningOnSimulator = true
#else
private nonisolated let runningOnSimulator = false
#endif

@MainActor
struct ProtectedFileStoreTests {
    private struct Sample: Codable, Equatable {
        var schemaVersion = 1
        var name: String
        var when: Date
    }

    private func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "ProtectedFileStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private let sample = Sample(name: "office", when: Date(timeIntervalSince1970: 1_700_000_000))

    @Test func saveThenLoadRoundTripsBeforeAndAfterFlush() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProtectedFileStore(directory: directory)

        store.save(sample, forKey: "k")
        #expect(try store.load(Sample.self, forKey: "k") == sample) // read-your-writes, before flush
        await store.flush()
        #expect(try store.load(Sample.self, forKey: "k") == sample)
    }

    @Test func aNewStoreOnTheSameDirectoryReadsPersistedData() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = ProtectedFileStore(directory: directory)
        first.save(sample, forKey: "k")
        await first.flush()

        let second = ProtectedFileStore(directory: directory)

        #expect(try second.load(Sample.self, forKey: "k") == sample)
    }

    @Test func fileAndDirectoryAreExcludedFromBackup() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProtectedFileStore(directory: directory)

        store.save(sample, forKey: "k")
        await store.flush()

        let file = directory.appending(path: "k.json")
        #expect(FileManager.default.fileExists(atPath: file.path))
        let fileValues = try file.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(fileValues.isExcludedFromBackup == true)
        let directoryValues = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(directoryValues.isExcludedFromBackup == true)
    }

    /// The simulator never reports a data protection class back from disk, so the guard that works
    /// everywhere is on the constants every write goes through.
    @Test func writeOptionsRequireProtectionAndAtomicity() {
        #expect(ProtectedFileStore.writeOptions.contains(.completeFileProtectionUntilFirstUserAuthentication))
        #expect(ProtectedFileStore.writeOptions.contains(.atomic))
    }

    @Test func directoryAttributesRequireTheSameProtectionClass() {
        let protection = ProtectedFileStore.directoryAttributes[.protectionKey] as? FileProtectionType
        #expect(protection == .completeUntilFirstUserAuthentication)
    }

    /// Device only: confirms the OS applied the class the constants ask for. Shows as skipped on the
    /// simulator rather than passing without asserting.
    @Test(.enabled(if: !runningOnSimulator, "the simulator does not report a protection class"))
    func onDiskFileHasTheProtectionClass() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProtectedFileStore(directory: directory)
        store.save(sample, forKey: "k")
        await store.flush()

        let attributes = try FileManager.default.attributesOfItem(atPath: directory.appending(path: "k.json").path)
        #expect(attributes[.protectionKey] as? FileProtectionType == .completeUntilFirstUserAuthentication)
    }

    @Test func anUnreadableEntryThrowsUnavailableAndIsNotCachedAsAbsent() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // A directory where the value file should be: it exists but cannot be read as data.
        try FileManager.default.createDirectory(
            at: directory.appending(path: "k.json"), withIntermediateDirectories: true
        )
        let store = ProtectedFileStore(directory: directory)

        #expect(throws: SecureStoreError.unavailable(key: "k")) { try store.load(Sample.self, forKey: "k") }
        // Still unavailable on the next read: the failure was not remembered as "absent".
        #expect(throws: SecureStoreError.unavailable(key: "k")) { try store.load(Sample.self, forKey: "k") }
    }

    @Test func aRepositoryDoesNotOverwriteAnUnreadableEntry() throws {
        let store = InMemorySecureStore()
        let seed = DefaultWorkLocationRepository(store: store)
        seed.registerWorkLocation(try WorkLocation(id: "a", name: "A", latitude: 1, longitude: 2, radiusMeters: 150))
        let original = try #require(store.rawData(forKey: DefaultWorkLocationRepository.storeKey))

        store.setUnavailable(true, forKey: DefaultWorkLocationRepository.storeKey)
        let degraded = DefaultWorkLocationRepository(store: store)
        #expect(degraded.currentWorkLocations.isEmpty) // degraded, did not crash
        degraded.registerWorkLocation(try WorkLocation(id: "b", name: "B", latitude: 1, longitude: 2, radiusMeters: 150))

        #expect(degraded.currentWorkLocations.map(\.id) == ["b"]) // works in memory
        #expect(store.rawData(forKey: DefaultWorkLocationRepository.storeKey) == original) // real data survives
    }

    @Test func anAttendanceLogIsNotOverwrittenWhenUnreadable() throws {
        let store = InMemorySecureStore()
        DefaultAttendanceRepository(store: store).recordClockIn(
            locationId: "a", source: .manual, at: Date(timeIntervalSince1970: 1)
        )
        let original = try #require(store.rawData(forKey: DefaultAttendanceRepository.storeKey))

        store.setUnavailable(true, forKey: DefaultAttendanceRepository.storeKey)
        let degraded = DefaultAttendanceRepository(store: store)
        degraded.recordClockIn(locationId: "b", source: .manual, at: Date(timeIntervalSince1970: 2))

        #expect(store.rawData(forKey: DefaultAttendanceRepository.storeKey) == original)
    }

    @Test func proximityStateIsNotOverwrittenWhenUnreadable() throws {
        let store = InMemorySecureStore()
        let first = ProximityRepository(store: SecureProximityStateStore(store: store))
        first.onGeofenceTransition(targetId: "t1", state: .inside)
        let original = try #require(store.rawData(forKey: SecureProximityStateStore.key))

        store.setUnavailable(true, forKey: SecureProximityStateStore.key)
        let degraded = ProximityRepository(store: SecureProximityStateStore(store: store))
        degraded.onGeofenceTransition(targetId: "t1", state: .outside)

        #expect(store.rawData(forKey: SecureProximityStateStore.key) == original)
    }

    @Test func removeDeletesTheFileAndTheValue() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProtectedFileStore(directory: directory)
        store.save(sample, forKey: "k")
        await store.flush()

        store.remove(forKey: "k")
        #expect(try store.load(Sample.self, forKey: "k") == nil)
        await store.flush()

        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "k.json").path))
        #expect(try ProtectedFileStore(directory: directory).load(Sample.self, forKey: "k") == nil)
    }

    @Test func removeAllDeletesEverythingAndLaterWritesStillWork() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProtectedFileStore(directory: directory)
        store.save(sample, forKey: "a")
        store.save(sample, forKey: "b")
        await store.flush()

        store.removeAll()
        #expect(try store.load(Sample.self, forKey: "a") == nil) // not read back from a stale file
        store.save(sample, forKey: "c")
        await store.flush()

        let fresh = ProtectedFileStore(directory: directory)
        #expect(try fresh.load(Sample.self, forKey: "a") == nil)
        #expect(try fresh.load(Sample.self, forKey: "b") == nil)
        #expect(try fresh.load(Sample.self, forKey: "c") == sample)
    }

    @Test func missingKeyLoadsNil() throws {
        let directory = makeDirectory()
        #expect(try ProtectedFileStore(directory: directory).load(Sample.self, forKey: "nope") == nil)
    }

    @Test func corruptFileLoadsNilInsteadOfCrashing() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: directory.appending(path: "k.json"))

        #expect(try ProtectedFileStore(directory: directory).load(Sample.self, forKey: "k") == nil)
    }

    @Test func overwriteKeepsTheLastValueInOrder() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProtectedFileStore(directory: directory)
        for index in 0..<50 {
            store.save(Sample(name: "v\(index)", when: sample.when), forKey: "k")
        }
        await store.flush()

        #expect(try ProtectedFileStore(directory: directory).load(Sample.self, forKey: "k")?.name == "v49")
    }

    @Test func repositoriesSurviveRelaunchOnRealFiles() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ProtectedFileStore(directory: directory)
        let repo = DefaultWorkLocationRepository(store: store)
        repo.registerWorkLocation(
            try WorkLocation(id: "a", name: "A", latitude: 1, longitude: 2, radiusMeters: 150)
        )
        await store.flush()

        let reloaded = DefaultWorkLocationRepository(store: ProtectedFileStore(directory: directory))

        #expect(reloaded.currentActiveWorkLocation?.id == "a")
    }

    @Test func inMemoryStoreRoundTripsAndRejectsCorruptData() throws {
        let store = InMemorySecureStore()
        store.save(sample, forKey: "k")
        #expect(try store.load(Sample.self, forKey: "k") == sample)
        store.setRawData(Data("x".utf8), forKey: "bad")
        #expect(try store.load(Sample.self, forKey: "bad") == nil)
        store.removeAll()
        #expect(try store.load(Sample.self, forKey: "k") == nil)
    }
}
