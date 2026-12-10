import Foundation
import Testing
@testable import EmployeeAttendance

/// Through the real `DefaultAppContainer`: "delete all data" must drop a clock notification that was queued
/// before it, which only holds if the auto clock controller and the eraser share one `EraseGeneration`.
@MainActor
struct AppContainerEraseTests {
    private final class RecordingCacheCleaner: CacheCleaner {
        private(set) var clearCount = 0
        func clearAll() { clearCount += 1 }
    }

    private func makeContainer(notifier: FakeClockNotifier, caches: RecordingCacheCleaner) -> DefaultAppContainer {
        DefaultAppContainer(
            secureStore: InMemorySecureStore(),
            makeLocationAuthorizer: { FakeLocationAuthorizer() },
            makeNotificationAuthorizer: { FakeNotificationAuthorizer() },
            makeLocationTracker: { FakeLocationTracker() },
            makeSignificantLocationMonitor: { FakeSignificantLocationMonitor() },
            makeGeofenceRegistrar: { FakeGeofenceRegistrar() },
            makeForegroundGate: { FakeForegroundGate() },
            makeProtectedDataSignal: { FakeProtectedDataSignal() },
            makeClockNotifier: { notifier },
            makeCacheCleaner: { caches }
        )
    }

    private func arrive(at container: DefaultAppContainer) throws {
        container.workLocationRepository.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        container.proximityRepository.onGeofenceTransition(targetId: "office", state: .inside)
    }

    @Test func anArrivalPostsANotificationWhenNothingIsErased() async throws {
        let notifier = FakeClockNotifier()
        let container = makeContainer(notifier: notifier, caches: RecordingCacheCleaner())
        let startup = container.makeAppStartup()
        startup.run()
        try arrive(at: container)
        await settle { !notifier.posted.isEmpty }
        #expect(notifier.posted.count == 1) // The control: the erase test below is meaningful.
        startup.stop()
    }

    @Test func aNotificationQueuedBeforeDeleteAllDataIsDropped() async throws {
        let notifier = FakeClockNotifier()
        let caches = RecordingCacheCleaner()
        let container = makeContainer(notifier: notifier, caches: caches)
        let startup = container.makeAppStartup()
        startup.run()
        try arrive(at: container) // Queues the post; it has not run yet.
        await container.appDataEraser.eraseAll()
        await quiesce()
        #expect(notifier.posted.isEmpty)
        #expect(caches.clearCount == 1) // The injected cleaner ran, never the system one.
        startup.stop()
    }
}
