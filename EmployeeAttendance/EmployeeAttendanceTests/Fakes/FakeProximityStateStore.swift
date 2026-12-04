import Foundation
@testable import EmployeeAttendance

/// In-memory `ProximityStateStore` so tests can seed and inspect persistence.
@MainActor final class FakeProximityStateStore: ProximityStateStore {
    var state: ProximityState
    var targetId: String?

    init(state: ProximityState = .unknown, targetId: String? = nil) {
        self.state = state
        self.targetId = targetId
    }

    func load() -> ProximityState { state }
    func loadTargetId() -> String? { targetId }

    /// What `recoverIfDegraded()` returns once, to model a store that was unreadable and now is.
    var recoverable: PersistedProximity?
    private(set) var saveCount = 0

    /// Whether the store reports itself degraded at construction. Set before building the repository.
    var isDegraded = false

    private(set) var clearCount = 0

    func clear() {
        clearCount += 1
        state = .unknown
        targetId = nil
        isDegraded = false
    }

    func recoverIfDegraded() -> PersistedProximity? {
        defer { recoverable = nil }
        if recoverable != nil { isDegraded = false }
        return recoverable
    }

    func save(state: ProximityState, targetId: String?) {
        saveCount += 1
        self.state = state
        self.targetId = targetId
    }
}
