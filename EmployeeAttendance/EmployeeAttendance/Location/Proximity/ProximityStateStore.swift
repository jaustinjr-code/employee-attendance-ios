import Foundation
import OSLog

/// Persists the last known proximity state so it survives process death.
///
/// This matters for background region monitoring: iOS terminates a suspended app and relaunches it
/// just to deliver a region event. Without persistence the in-memory state would be `unknown` at
/// that moment, and an exit after the user was inside would be indistinguishable from "was never
/// inside", swallowing the departure (parity G4, overview section 1).
protocol ProximityStateStore: AnyObject {
    /// The persisted state, or `.unknown` if none was saved.
    func load() -> ProximityState

    /// The target id the persisted state belongs to, or `nil` if none.
    func loadTargetId() -> String?

    /// Persists the current state and its target id.
    func save(state: ProximityState, targetId: String?)
}

/// `ProximityStateStore` over a `SecureStore`.
final class SecureProximityStateStore: ProximityStateStore {
    /// On-disk shape. Carries a schema version from day one (ADR 0002).
    private struct Stored: Codable {
        var schemaVersion = 1
        var state: ProximityState
        var targetId: String?
    }

    static let key = "proximity_state"

    private let store: any SecureStore
    private let logger = AppLog.logger("SecureProximityStateStore")
    /// False once a read found the entry unavailable. Saving then would overwrite a persisted
    /// `inside` and lose the departure (parity G4), so saves are skipped.
    private var canPersist = true

    init(store: any SecureStore) {
        self.store = store
    }

    func load() -> ProximityState {
        read()?.state ?? .unknown
    }

    func loadTargetId() -> String? {
        read()?.targetId
    }

    func save(state: ProximityState, targetId: String?) {
        guard canPersist else { return }
        store.save(Stored(state: state, targetId: targetId), forKey: Self.key)
    }

    private func read() -> Stored? {
        do {
            let stored = try store.load(Stored.self, forKey: Self.key)
            // A later successful read (protected data became available) re-enables saving.
            canPersist = true
            return stored
        } catch {
            logger.error("proximity state unavailable; not persisting over it")
            canPersist = false
            return nil
        }
    }
}
