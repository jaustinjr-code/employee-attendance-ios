import Foundation
import OSLog

/// Startup policy: decides WHEN each piece of app-lifetime coordination may begin.
///
/// The split is not cosmetic (overview section 8). Work that starts a background activity session or
/// requests authorization cannot run during launch, because a background relaunch has no scene. Work
/// that must observe events arriving with NO scene (a region event relaunching the app) cannot be
/// deferred to the foreground.
final class AppStartup {
    private let foregroundGate: any ForegroundGate
    private let launchTasks: [any StartupTask]
    private let foregroundTasks: [any StartupTask]
    private var running: [Task<Void, Never>] = []
    private var hasRun = false
    private let logger = AppLog.logger("AppStartup")

    /// - Parameters:
    ///   - launchTasks: safe at process launch, and must run even when no screen is ever shown
    ///     (the auto clock controller, the region monitor's event loop).
    ///   - foregroundTasks: start a background session or touch authorization, so they wait for the
    ///     first foreground (the location feature coordinator).
    init(
        foregroundGate: any ForegroundGate,
        launchTasks: [any StartupTask],
        foregroundTasks: [any StartupTask]
    ) {
        self.foregroundGate = foregroundGate
        self.launchTasks = launchTasks
        self.foregroundTasks = foregroundTasks
    }

    /// Runs the startup policy. Call once, from `application(_:didFinishLaunchingWithOptions:)`.
    /// Later calls are ignored.
    func run() {
        guard !hasRun else { return }
        hasRun = true
        logger.debug("run: \(self.launchTasks.count) launch, \(self.foregroundTasks.count) gated")
        launchTasks.forEach { $0.prepare() } // Every subscription exists before any task can run.
        launchTasks.forEach(start)
        foregroundGate.onFirstForeground { [weak self] in
            guard let self else { return }
            logger.debug("app reached foreground; releasing gated startup work")
            foregroundTasks.forEach { $0.prepare() }
            foregroundTasks.forEach(start)
        }
    }

    /// Cancels every running task. The app never calls this in production (tasks live as long as the
    /// process); tests and a future sign-out flow do.
    func stop() {
        running.forEach { $0.cancel() }
        running.removeAll()
    }

    /// Suspends until every task started so far has returned. Tasks that loop forever never return,
    /// so this is for tests with finite tasks.
    func waitForStartedTasks() async {
        for task in running {
            await task.value
        }
    }

    private func start(_ task: any StartupTask) {
        let logger = logger
        running.append(Task {
            do {
                try await task.run()
            } catch is CancellationError {
                // Normal shutdown.
            } catch {
                logger.error("startup task \(task.name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        })
    }
}
