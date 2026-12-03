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

    func save(state: ProximityState, targetId: String?) {
        self.state = state
        self.targetId = targetId
    }
}
