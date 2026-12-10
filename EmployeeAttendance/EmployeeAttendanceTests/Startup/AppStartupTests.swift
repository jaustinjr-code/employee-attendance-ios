import Foundation
import Testing
import UIKit
@testable import EmployeeAttendance

@MainActor
struct AppStartupTests {
    /// A task that runs a closure, for the long-running case.
    @MainActor private final class LoopTask: StartupTask {
        let name = "loop"
        private let operation: @MainActor () async -> Void
        init(operation: @escaping @MainActor () async -> Void) { self.operation = operation }
        func run() async throws { await operation() }
    }

    private struct Boom: Error {}

    @Test func foregroundWorkDoesNotRunAtLaunch() async {
        let gate = FakeForegroundGate()
        let gated = FakeStartupTask()
        let startup = AppStartup(foregroundGate: gate, launchTasks: [], foregroundTasks: [gated])

        startup.run()
        await startup.waitForStartedTasks()

        #expect(gated.startCount == 0)
        #expect(gate.pendingCount == 1)
    }

    @Test func foregroundWorkRunsOnceTheAppReachesTheForeground() async {
        let gate = FakeForegroundGate()
        let gated = FakeStartupTask()
        let startup = AppStartup(foregroundGate: gate, launchTasks: [], foregroundTasks: [gated])

        startup.run()
        gate.reachForeground()
        await startup.waitForStartedTasks()

        #expect(gated.startCount == 1)
    }

    @Test func launchWorkRunsWithoutWaitingForTheForeground() async {
        let gate = FakeForegroundGate()
        let immediate = FakeStartupTask()
        let startup = AppStartup(foregroundGate: gate, launchTasks: [immediate], foregroundTasks: [])

        startup.run()
        await startup.waitForStartedTasks()

        #expect(immediate.startCount == 1)
    }

    @Test func runningTwiceStartsEachTaskOnce() async {
        let gate = FakeForegroundGate()
        let immediate = FakeStartupTask()
        let gated = FakeStartupTask()
        let startup = AppStartup(foregroundGate: gate, launchTasks: [immediate], foregroundTasks: [gated])

        startup.run()
        startup.run()
        gate.reachForeground()
        await startup.waitForStartedTasks()

        #expect(immediate.startCount == 1)
        #expect(gated.startCount == 1)
        #expect(gate.pendingCount == 0)
    }

    @Test func aThrowingTaskIsContainedAndSiblingsStillRun() async {
        let gate = FakeForegroundGate()
        let failing = FakeStartupTask(name: "failing", error: Boom())
        let sibling = FakeStartupTask(name: "sibling")
        let startup = AppStartup(foregroundGate: gate, launchTasks: [failing, sibling], foregroundTasks: [])

        startup.run()
        await startup.waitForStartedTasks()

        #expect(failing.startCount == 1)
        #expect(sibling.startCount == 1)
    }

    @Test func stopCancelsLongRunningTasks() async {
        let gate = FakeForegroundGate()
        var observedCancellation = false
        let loop = LoopTask {
            while !Task.isCancelled { await Task.yield() }
            observedCancellation = true
        }
        let startup = AppStartup(foregroundGate: gate, launchTasks: [loop], foregroundTasks: [])

        startup.run()
        await Task.yield()
        let waiting = startup
        waiting.stop()
        // stop() drops the handles, so give the cancelled loop a chance to observe cancellation.
        var attempts = 0
        while !observedCancellation && attempts < 10_000 {
            attempts += 1
            await Task.yield()
        }

        #expect(observedCancellation)
    }
}

@MainActor
struct UIApplicationForegroundGateTests {
    private func makeGate(
        center: NotificationCenter, active: Bool = false
    ) -> UIApplicationForegroundGate {
        UIApplicationForegroundGate(notificationCenter: center, isApplicationActive: { active })
    }

    @Test func releasesOnFirstDidBecomeActiveAndOnlyOnce() async {
        let center = NotificationCenter()
        let gate = makeGate(center: center)
        var fired = 0

        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            gate.onFirstForeground {
                fired += 1
                done.resume()
            }
            #expect(fired == 0)
            center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        }
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await Task.yield()

        #expect(fired == 1)
    }

    @Test func runsImmediatelyWhenAlreadyActive() {
        let gate = makeGate(center: NotificationCenter(), active: true)
        var fired = 0
        gate.onFirstForeground { fired += 1 }
        #expect(fired == 1)
    }

    @Test func runsImmediatelyForRegistrationsAfterRelease() {
        let gate = makeGate(center: NotificationCenter(), active: true)
        gate.onFirstForeground {}
        var late = 0
        gate.onFirstForeground { late += 1 }
        #expect(late == 1)
    }

    @Test func doesNotReleaseWithoutTheNotification() async {
        let center = NotificationCenter()
        let gate = makeGate(center: center)
        var fired = 0
        gate.onFirstForeground { fired += 1 }
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        await Task.yield()
        #expect(fired == 0)
    }
}
