import Combine
import Foundation
import OSLog

/// The "degraded persistence" latch shared by every repository that can start with an unreadable
/// store entry (ADR 0002, M8).
///
/// A background relaunch can run while the device is locked from boot, when a file protected
/// `completeUntilFirstUserAuthentication` cannot be read. A repository that sees that seeds empty
/// state, keeps working in memory, and must NOT write over the real data. This helper owns:
///
/// - `canPersist`, the latch a repository checks before every write;
/// - the subscription to `ProtectedDataSignal`, held only while degraded;
/// - the transitions: `load(_:forKey:from:logger:)` latches degraded, `watchIfDegraded(onRecover:)` (or
///   `watch(onRecover:)` for an owner whose latch lives elsewhere) subscribes, and `recover()` undoes both.
///
/// It owns no merge rule. Each repository keeps its own `reseed()`: it reads the store, and on success
/// merges and calls `recover()`; on failure it returns and stays degraded.
///
/// `recover()` is also what a deliberate `clearAll()` calls after removing the unreadable entry:
/// deleting everything leaves nothing to protect, so persistence is re-enabled.
///
/// Main-actor isolated. Nothing here suspends.
final class DegradedPersistence {
    private let protectedData: any ProtectedDataSignal
    /// Held only while degraded. Cancelled by `recover()` and by `deinit`.
    private var subscription: AnyCancellable?
    private(set) var canPersist = true

    var isDegraded: Bool { !canPersist }

    init(protectedData: any ProtectedDataSignal) {
        self.protectedData = protectedData
    }

    /// Reads `key`, and latches degraded when it is unreadable.
    ///
    /// Returns the stored value, or `nil` if there is none, it cannot be decoded, or the entry is
    /// `unavailable`. Only the last case latches `canPersist` to false. It does NOT subscribe: a
    /// repository's `init` cannot capture `self` weakly until every property is set, so it calls
    /// `watchIfDegraded(onRecover:)` as its last step.
    func load<Value: Decodable>(
        _ type: Value.Type,
        forKey key: String,
        from store: any SecureStore,
        logger: Logger
    ) -> Value? {
        do {
            return try store.load(type, forKey: key)
        } catch {
            logger.error("stored value unavailable; running in memory without persisting")
            canPersist = false
            return nil
        }
    }

    /// Subscribes to the signal if (and only if) `load` found the entry unreadable. Call it last in `init`.
    func watchIfDegraded(onRecover: @escaping @MainActor () -> Void) {
        guard isDegraded else { return }
        watch(onRecover: onRecover)
    }

    /// Subscribes to the signal without touching the `canPersist` latch, for an owner whose write-skip
    /// latch lives elsewhere (`SecureProximityStateStore`). `recover()` drops the subscription.
    func watch(onRecover: @escaping @MainActor () -> Void) {
        subscription = protectedData.protectedDataAvailable.sink { onRecover() }
    }

    /// Turns persistence on and drops the subscription. Safe to call when not degraded.
    func recover() {
        canPersist = true
        subscription = nil
    }
}
