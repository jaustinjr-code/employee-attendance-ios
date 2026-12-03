import Foundation
import OSLog

/// Runs best-effort remote work (mirroring a mutation to a future backend) in order, off the caller's
/// path, and swallows failures after logging them. This is the Swift form of Android's
/// `ioScope.launch { runCatching { remote.push(...) } }`.
///
/// One long-lived worker task drains an ordered queue, so the mirror owns its task: it is cancelled
/// when the mirror is released, and there are no fire-and-forget `Task`s scattered through repositories.
final class BestEffortMirror {
    typealias Operation = @MainActor @Sendable () async throws -> Void

    private let continuation: AsyncStream<Operation>.Continuation
    private let worker: Task<Void, Never>

    init(label: String) {
        let logger = AppLog.logger("Mirror.\(label)")
        let (stream, continuation) = AsyncStream<Operation>.makeStream()
        self.continuation = continuation
        self.worker = Task {
            for await operation in stream {
                do {
                    try await operation()
                } catch {
                    logger.warning("remote mirror failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    deinit {
        continuation.finish()
        worker.cancel()
    }

    func enqueue(_ operation: @escaping Operation) {
        continuation.yield(operation)
    }

    /// Suspends until everything enqueued before this call has run. For tests.
    func waitUntilIdle() async {
        await withCheckedContinuation { (idle: CheckedContinuation<Void, Never>) in
            enqueue { idle.resume() }
        }
    }
}
