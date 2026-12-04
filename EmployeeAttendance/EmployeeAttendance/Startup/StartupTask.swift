import Foundation

/// A piece of app-lifetime coordination, started once by `AppStartup`.
///
/// `run()` may be long-lived (an event loop that ends only when cancelled) or may set up
/// subscriptions and return. `AppStartup` owns the `Task` that runs it and cancels it on `stop()`.
///
/// A task should catch and log its own errors and degrade the feature. As a backstop, `AppStartup`
/// also catches whatever escapes, so one failing task never takes down its siblings or the process
/// (the iOS counterpart of Android's `CoroutineExceptionHandler` rule, issue #49).
protocol StartupTask: AnyObject {
    /// A short name for logs.
    var name: String { get }

    /// Synchronous setup that must happen before ANY task's `run()` can start, such as subscribing to a
    /// non-replaying stream. `AppStartup` calls it on every task of a group before creating the first
    /// `Task` of that group, so array order cannot matter. Default: nothing.
    func prepare()

    func run() async throws
}

extension StartupTask {
    func prepare() {}
}

/// A `StartupTask` built from a closure, for wiring in `DefaultAppContainer` and for tests.
final class ClosureStartupTask: StartupTask {
    let name: String
    private let operation: @MainActor () async throws -> Void

    init(name: String, operation: @escaping @MainActor () async throws -> Void) {
        self.name = name
        self.operation = operation
    }

    func run() async throws {
        try await operation()
    }
}
