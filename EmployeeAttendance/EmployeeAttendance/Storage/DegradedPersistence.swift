import Foundation
import OSLog

/// The "degraded persistence" latch shared by every store that can start with an unreadable entry
/// (ADR 0002, M8).
///
/// A background relaunch can run while the device is locked from boot, when a file protected
/// `completeUntilFirstUserAuthentication` cannot be read. A store that sees that seeds empty state, keeps
/// working in memory, and must NOT write over the real data. This helper owns `canPersist`, the latch a
/// store checks before every write, and its two transitions: `load(_:forKey:from:logger:)` latches it when
/// the entry is unreadable, and `recover()` clears it.
///
/// It owns no subscription and no merge rule. `ProtectedDataReseeder` calls each store's `reseed()` in a
/// fixed order when protected data becomes available; the store reads, merges, and calls `recover()` on
/// success, or returns and stays degraded.
///
/// `recover()` is also what a deliberate `clearAll()` calls after removing the unreadable entry: deleting
/// everything leaves nothing to protect, so persistence is re-enabled.
///
/// Main-actor isolated. Nothing here suspends.
final class DegradedPersistence {
    private(set) var canPersist = true

    var isDegraded: Bool { !canPersist }

    init() {}

    /// Reads `key`, and latches degraded when it is unreadable.
    ///
    /// Returns the stored value, or `nil` if there is none or it cannot be decoded (the store logs and
    /// returns `nil` for a corrupt entry, which is safe to overwrite). If `SecureStore.load` THROWS, the
    /// entry may exist but cannot be read, so `canPersist` latches to false. The contract allows only
    /// `SecureStoreError.unavailable`, and latching on any thrown error is the safe reading of it.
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

    /// Turns persistence on. Safe to call when not degraded.
    func recover() {
        canPersist = true
    }
}
