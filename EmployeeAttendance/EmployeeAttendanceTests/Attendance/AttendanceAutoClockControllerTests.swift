import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct AttendanceAutoClockControllerTests {
    private let when = Date(timeIntervalSince1970: 1_700_000_000)

    @MainActor private final class Harness {
        let events = PassthroughSubject<ProximityEvent, Never>()
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        let attendance = FakeAttendanceRepository()
        let notifier = FakeClockNotifier()
        let settings: FakeClockNotificationSettingsStore
        let controller: AttendanceAutoClockController
        private var task: Task<Void, Never>?

        let erase = EraseGeneration()

        init(preference: ClockNotificationPreference, at date: Date, sites: [String] = ["office"]) throws {
            settings = FakeClockNotificationSettingsStore(preference: preference)
            for id in sites {
                workLocations.registerWorkLocation(
                    try WorkLocation(id: id, name: "Site \(id)", latitude: 37, longitude: -122, radiusMeters: 100)
                )
            }
            controller = AttendanceAutoClockController(
                events: events.eraseToAnyPublisher(),
                workLocationRepository: workLocations,
                attendanceRepository: attendance,
                notifier: notifier,
                settings: settings,
                now: { date },
                eraseGeneration: erase
            )
        }

        func start() async {
            task = Task { [controller] in try? await controller.run() }
            await quiesce() // The subscription is made in the first slice of `run()`.
        }

        func stop() async {
            task?.cancel()
            await task?.value
        }
    }

    @Test func silentRecordsBothEventsAndPostsNothing() async throws {
        let h = try Harness(preference: .silent, at: when)
        await h.start()

        h.events.send(.arrived(targetId: "office"))
        h.events.send(.departed(targetId: "office"))
        await h.controller.waitForNotifications()

        #expect(h.attendance.recordedClockIns == [.init(locationId: "office", source: .auto, date: when)])
        #expect(h.attendance.recordedClockOuts == [.init(locationId: "office", source: .auto, date: when)])
        #expect(h.notifier.posted.isEmpty)
        await h.stop()
    }

    @Test func notifyUndoRecordsThenPostsARecordedCardWithUndo() async throws {
        let h = try Harness(preference: .notifyUndo, at: when)
        await h.start()

        h.events.send(.arrived(targetId: "office"))
        h.events.send(.departed(targetId: "office"))
        await h.controller.waitForNotifications()

        #expect(h.attendance.recordedClockIns.count == 1)
        #expect(h.attendance.recordedClockOuts.count == 1)
        #expect(h.notifier.posted.map(\.kind) == [.recorded(withUndo: true), .recorded(withUndo: true)])
        #expect(h.notifier.posted.map(\.payload.type) == [.clockIn, .clockOut])
        #expect(h.notifier.posted.first?.payload == ClockNotificationPayload(locationId: "office", type: .clockIn, timestamp: when, source: .auto))
        #expect(h.notifier.posted.first?.worksiteName == "Site office")
        await h.stop()
    }

    @Test func confirmPostsARequestAndRecordsNothing() async throws {
        let h = try Harness(preference: .confirm, at: when)
        await h.start()

        h.events.send(.arrived(targetId: "office"))
        h.events.send(.departed(targetId: "office"))
        await h.controller.waitForNotifications()

        #expect(h.attendance.recordedClockIns.isEmpty)
        #expect(h.attendance.recordedClockOuts.isEmpty)
        #expect(h.notifier.posted.map(\.kind) == [.confirm, .confirm])
        await h.stop()
    }

    @Test func thePreferenceIsReadOnEveryEvent() async throws {
        let h = try Harness(preference: .confirm, at: when)
        await h.start()

        h.events.send(.arrived(targetId: "office"))
        #expect(h.attendance.recordedClockIns.isEmpty)

        h.settings.setPreference(.silent) // Applies to the very next event, no restart.
        h.events.send(.arrived(targetId: "office"))
        #expect(h.attendance.recordedClockIns.count == 1)

        h.settings.setPreference(.notifyUndo)
        h.events.send(.departed(targetId: "office"))
        await h.controller.waitForNotifications()
        #expect(h.attendance.recordedClockOuts.count == 1)
        #expect(h.notifier.posted.map(\.kind) == [.confirm, .recorded(withUndo: true)])
        await h.stop()
    }

    @Test func anUnknownTargetIsIgnored() async throws {
        let h = try Harness(preference: .silent, at: when)
        await h.start()

        h.events.send(.arrived(targetId: "elsewhere"))
        await h.controller.waitForNotifications()

        #expect(h.attendance.recordedClockIns.isEmpty)
        #expect(h.notifier.posted.isEmpty)
        await h.stop()
    }

    @Test func aRegisteredButInactiveWorksiteIsStillRecorded() async throws {
        let h = try Harness(preference: .silent, at: when, sites: ["a", "b"]) // "a" is active.
        await h.start()

        h.events.send(.departed(targetId: "b"))

        #expect(h.attendance.recordedClockOuts.map(\.locationId) == ["b"])
        await h.stop()
    }

    @Test func duplicateEventsAreNotFilteredHere() async throws {
        // As on Android. `ProximityRepository` already emits only on a state change.
        let h = try Harness(preference: .silent, at: when)
        await h.start()

        h.events.send(.arrived(targetId: "office"))
        h.events.send(.arrived(targetId: "office"))

        #expect(h.attendance.recordedClockIns.count == 2)
        await h.stop()
    }

    @Test func eventsAfterTheTaskIsCancelledAreIgnored() async throws {
        let h = try Harness(preference: .silent, at: when)
        await h.start()
        await h.stop()

        h.events.send(.arrived(targetId: "office"))

        #expect(h.attendance.recordedClockIns.isEmpty)
    }

    @Test func aNotificationQueuedBeforeAnEraseIsDroppedAndOneAfterIsPosted() async throws {
        let h = try Harness(preference: .notifyUndo, at: when)
        await h.start()

        h.events.send(.arrived(targetId: "office")) // Queued, not yet posted.
        h.erase.advance() // "Delete all data" runs before the post gets its turn.
        await h.controller.waitForNotifications()
        #expect(h.notifier.posted.isEmpty)

        h.events.send(.departed(targetId: "office")) // After the erase: new data, posted normally.
        await h.controller.waitForNotifications()
        #expect(h.notifier.posted.map(\.payload.type) == [.clockOut])
        await h.stop()
    }

    @Test func prepareSubscribesBeforeRunSoNoEventIsMissed() throws {
        let h = try Harness(preference: .silent, at: when)

        h.controller.prepare() // No task has run yet.
        h.events.send(.arrived(targetId: "office"))

        #expect(h.attendance.recordedClockIns.count == 1)
    }

    @Test func prepareIsIdempotent() throws {
        let h = try Harness(preference: .silent, at: when)
        h.controller.prepare()
        h.controller.prepare()

        h.events.send(.arrived(targetId: "office"))

        #expect(h.attendance.recordedClockIns.count == 1)
    }

    @Test func runningTwiceSubscribesOnce() async throws {
        let h = try Harness(preference: .silent, at: when)
        await h.start()
        try await h.controller.run() // Returns immediately.

        h.events.send(.arrived(targetId: "office"))

        #expect(h.attendance.recordedClockIns.count == 1)
        await h.stop()
    }

    @Test func aRelaunchWithNoSceneStillRecordsTheDeparture() async throws {
        // The persisted state says inside, as after a terminate. The gate is never released.
        let gate = FakeForegroundGate()
        let proximity = ProximityRepository(store: FakeProximityStateStore(state: .inside, targetId: "office"))
        let attendance = FakeAttendanceRepository()
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        workLocations.registerWorkLocation(
            try WorkLocation(id: "office", name: "Office", latitude: 37, longitude: -122, radiusMeters: 100)
        )
        let controller = AttendanceAutoClockController(
            events: proximity.events,
            workLocationRepository: workLocations,
            attendanceRepository: attendance,
            notifier: FakeClockNotifier(),
            settings: FakeClockNotificationSettingsStore(preference: .silent),
            now: { when },
            eraseGeneration: EraseGeneration()
        )
        let startup = AppStartup(foregroundGate: gate, launchTasks: [controller], foregroundTasks: [])

        startup.run()
        await quiesce()
        proximity.onGeofenceTransition(targetId: "office", state: .outside) // The relaunch event.

        #expect(attendance.recordedClockOuts == [.init(locationId: "office", source: .auto, date: when)])
        #expect(gate.pendingCount == 1) // Never released: no UI was needed.
        startup.stop()
    }

    @Test func theControllerDoesNotLeak() async throws {
        weak var weakController: AttendanceAutoClockController?
        do {
            let h = try Harness(preference: .silent, at: when)
            await h.start()
            weakController = h.controller
            await h.stop()
        }
        await quiesce()
        #expect(weakController == nil)
    }
}
