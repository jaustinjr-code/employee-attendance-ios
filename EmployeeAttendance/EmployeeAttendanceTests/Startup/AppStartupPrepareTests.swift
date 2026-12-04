import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct AppStartupPrepareTests {
    @MainActor private final class Log {
        var entries: [String] = []
    }

    @MainActor private final class RecordingTask: StartupTask {
        let name: String
        private let log: Log
        init(_ name: String, _ log: Log) {
            self.name = name
            self.log = log
        }
        func prepare() { log.entries.append("prepare:\(name)") }
        func run() async throws { log.entries.append("run:\(name)") }
    }

    @Test func everyLaunchTaskIsPreparedBeforeAnyLaunchTaskRuns() async {
        let log = Log()
        let startup = AppStartup(
            foregroundGate: FakeForegroundGate(),
            launchTasks: [RecordingTask("a", log), RecordingTask("b", log), RecordingTask("c", log)],
            foregroundTasks: []
        )

        startup.run()
        await startup.waitForStartedTasks()

        #expect(log.entries == ["prepare:a", "prepare:b", "prepare:c", "run:a", "run:b", "run:c"])
    }

    @Test func foregroundTasksArePreparedWhenTheGateReleasesAndBeforeTheyRun() async {
        let log = Log()
        let gate = FakeForegroundGate()
        let startup = AppStartup(
            foregroundGate: gate,
            launchTasks: [RecordingTask("launch", log)],
            foregroundTasks: [RecordingTask("x", log), RecordingTask("y", log)]
        )

        startup.run()
        await startup.waitForStartedTasks()
        #expect(log.entries == ["prepare:launch", "run:launch"]) // Gated work is not touched yet.

        gate.reachForeground()
        await startup.waitForStartedTasks()

        #expect(log.entries.suffix(4) == ["prepare:x", "prepare:y", "run:x", "run:y"])
    }

    @Test func aTaskWithoutAPrepareStepStillRuns() async {
        let task = FakeStartupTask() // Uses the default no-op `prepare()`.
        let startup = AppStartup(foregroundGate: FakeForegroundGate(), launchTasks: [task], foregroundTasks: [])
        startup.run()
        await startup.waitForStartedTasks()
        #expect(task.startCount == 1)
    }
}
