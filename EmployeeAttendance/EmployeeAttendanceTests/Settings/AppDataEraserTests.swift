import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct AppDataEraserTests {
    /// The real repositories over one store, and the fakes at the platform seams.
    @MainActor private final class Rig {
        let store = InMemorySecureStore()
        let attendance: DefaultAttendanceRepository
        let workLocations: DefaultWorkLocationRepository
        let proximity: ProximityRepository
        let permission: DefaultLocationPermissionRepository
        let privacy: DefaultPrivacySettingsStore
        let clock: DefaultClockNotificationSettingsStore
        let locationState = FakeLocationStateRepository()
        let registrar = FakeGeofenceRegistrar()
        let notifier = FakeClockNotifier()
        let caches = FakeCacheCleaner()
        let eraser: DefaultAppDataEraser

        init() {
            attendance = DefaultAttendanceRepository(store: store)
            workLocations = DefaultWorkLocationRepository(store: store)
            proximity = ProximityRepository(store: SecureProximityStateStore(store: store))
            permission = DefaultLocationPermissionRepository(
                authorizer: FakeLocationAuthorizer(), notifications: FakeNotificationAuthorizer(), store: store
            )
            privacy = DefaultPrivacySettingsStore(store: store)
            clock = DefaultClockNotificationSettingsStore(store: store)
            eraser = DefaultAppDataEraser(
                attendance: attendance, workLocations: workLocations, proximity: proximity, permission: permission,
                privacySettings: privacy, clockSettings: clock, locationState: locationState,
                registrar: registrar, notifier: notifier,
                eraseGeneration: EraseGeneration(), caches: caches
            )
        }

        func populate() throws {
            workLocations.registerWorkLocation(try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100))
            attendance.recordClockIn(locationId: "office")
            proximity.onGeofenceTransition(targetId: "office", state: .inside)
            permission.dismissPrompt(.enableForeground)
            privacy.setReverseGeocodeEnabled(false)
            clock.setPreference(.silent)
        }
    }

    /// Entries that `eraseAll` deletes outright. Attendance and worksites are rewritten empty instead.
    private let removedKeys = [
        SecureProximityStateStore.key, DefaultPrivacySettingsStore.storeKey, DefaultClockNotificationSettingsStore.storeKey,
    ]

    @Test func eraseAllClearsEveryStoreTheRegionAndTheNotifications() async throws {
        let rig = Rig()
        try rig.populate()

        await rig.eraser.eraseAll()

        #expect(rig.attendance.currentAttendance.isEmpty)
        #expect(rig.workLocations.currentWorkLocations.isEmpty)
        #expect(rig.workLocations.currentActiveWorkLocation == nil)
        #expect(rig.proximity.currentProximity == .unknown)
        #expect(rig.proximity.currentProximityTargetId == nil)
        #expect(rig.permission.currentPromptState.dismissedPrompts.isEmpty)
        #expect(rig.privacy.currentReverseGeocodeEnabled)
        #expect(rig.clock.currentPreference == .notifyUndo)
        #expect(rig.locationState.clearAllCount == 1)
        #expect(rig.registrar.calls == [.clear])
        #expect(rig.notifier.removeAllCount == 1)
        #expect(rig.caches.clearCount == 1)
        for key in removedKeys {
            #expect(rig.store.rawData(forKey: key) == nil, "\(key) should be gone")
        }
        // A relaunch sees nothing.
        #expect(DefaultAttendanceRepository(store: rig.store).currentAttendance.isEmpty)
        #expect(DefaultWorkLocationRepository(store: rig.store).currentWorkLocations.isEmpty)
        #expect(ProximityRepository(store: SecureProximityStateStore(store: rig.store)).currentProximity == .unknown)
    }

    @Test func clearingProximityEmitsNoDepartedEvent() async throws {
        let rig = Rig()
        try rig.populate()
        var events: [ProximityEvent] = []
        let subscription = rig.proximity.events.sink { events.append($0) }

        await rig.eraser.eraseAll()

        #expect(events.isEmpty)
        subscription.cancel()
    }

    @Test func eraseAllKeepsHasRequestedAlways() async throws {
        let rig = Rig()
        rig.permission.requestWhenInUse()
        rig.permission.requestAlways() // Only valid from While Using; the fake authorizer pushes nothing.
        let before = rig.permission.currentPromptState.hasRequestedAlways

        await rig.eraser.eraseAll()

        #expect(rig.permission.currentPromptState.hasRequestedAlways == before)
    }

    @Test func eraseAllAdvancesTheGenerationQueuedWorkChecks() async throws {
        let generation = EraseGeneration()
        let eraser = DefaultAppDataEraser(
            attendance: FakeAttendanceRepository(), workLocations: DefaultWorkLocationRepository(store: InMemorySecureStore()),
            proximity: ProximityRepository(store: FakeProximityStateStore()), permission: FakeLocationPermissionRepository(),
            privacySettings: FakePrivacySettingsStore(), clockSettings: FakeClockNotificationSettingsStore(),
            locationState: FakeLocationStateRepository(), registrar: FakeGeofenceRegistrar(), notifier: FakeClockNotifier(),
            eraseGeneration: generation, caches: FakeCacheCleaner()
        )
        let before = generation.current

        await eraser.eraseAll()

        #expect(generation.current == before + 1)
    }

    @Test func theSystemCacheCleanerEmptiesTheCacheAndTheCachesDirectoryAndNeverThrows() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "caches-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory.appending(path: "nested"), withIntermediateDirectories: true)
        try Data([1]).write(to: directory.appending(path: "tile.bin"))
        try Data([2]).write(to: directory.appending(path: "nested/geocode.json"))
        defer { try? FileManager.default.removeItem(at: directory) }
        let urlCache = URLCache(memoryCapacity: 1_000_000, diskCapacity: 0)
        let request = URLRequest(url: URL(string: "https://example.invalid/tile")!)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Cache-Control": "max-age=600"])!
        urlCache.storeCachedResponse(CachedURLResponse(response: response, data: Data([1])), for: request)
        #expect(urlCache.cachedResponse(for: request) != nil)
        let cleaner = SystemCacheCleaner(urlCache: urlCache, cachesDirectory: directory)

        cleaner.clearAll()
        cleaner.clearAll() // Safe when there is nothing left.

        #expect(urlCache.cachedResponse(for: request) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
        #expect(FileManager.default.fileExists(atPath: directory.path)) // The directory itself stays.
    }

    @Test func eraseAllIsIdempotent() async throws {
        let rig = Rig()
        try rig.populate()
        await rig.eraser.eraseAll()
        await rig.eraser.eraseAll()
        #expect(rig.attendance.currentAttendance.isEmpty)
        #expect(rig.notifier.removeAllCount == 2)
    }

    @Test func aDegradedStoreIsClearedToo() async throws {
        let store = InMemorySecureStore()
        let everyKey = removedKeys + [DefaultAttendanceRepository.storeKey, DefaultWorkLocationRepository.storeKey]
        // Real data is on disk, but every entry is unreadable (a locked relaunch).
        for key in everyKey {
            store.setRawData(Data("{}".utf8), forKey: key)
            store.setUnavailable(true, forKey: key)
        }
        let attendance = DefaultAttendanceRepository(store: store)
        let workLocations = DefaultWorkLocationRepository(store: store)
        let proximity = ProximityRepository(store: SecureProximityStateStore(store: store))
        let privacy = DefaultPrivacySettingsStore(store: store)
        let clock = DefaultClockNotificationSettingsStore(store: store)
        let eraser = DefaultAppDataEraser(
            attendance: attendance, workLocations: workLocations, proximity: proximity,
            permission: FakeLocationPermissionRepository(), privacySettings: privacy, clockSettings: clock,
            locationState: FakeLocationStateRepository(), registrar: FakeGeofenceRegistrar(), notifier: FakeClockNotifier(),
            eraseGeneration: EraseGeneration(), caches: FakeCacheCleaner()
        )

        await eraser.eraseAll()

        for key in everyKey { store.setUnavailable(false, forKey: key) }
        for key in removedKeys { #expect(store.rawData(forKey: key) == nil) }
        #expect(DefaultAttendanceRepository(store: store).currentAttendance.isEmpty)
        #expect(DefaultWorkLocationRepository(store: store).currentWorkLocations.isEmpty)
        // And persistence works again.
        privacy.setReverseGeocodeEnabled(false)
        #expect(DefaultPrivacySettingsStore(store: store).currentReverseGeocodeEnabled == false)
    }

    @Test func proximityClearAllWorksWhileDegraded() {
        let store = InMemorySecureStore()
        store.setRawData(Data("{}".utf8), forKey: SecureProximityStateStore.key)
        store.setUnavailable(true, forKey: SecureProximityStateStore.key)
        let proximity = ProximityRepository(store: SecureProximityStateStore(store: store))

        proximity.clearAll()

        store.setUnavailable(false, forKey: SecureProximityStateStore.key)
        #expect(store.rawData(forKey: SecureProximityStateStore.key) == nil)
        proximity.onGeofenceTransition(targetId: "t", state: .inside) // Saves again.
        #expect(ProximityRepository(store: SecureProximityStateStore(store: store)).currentProximity == .inside)
    }
}
