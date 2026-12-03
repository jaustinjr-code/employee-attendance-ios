import Foundation
@testable import EmployeeAttendance

/// A `ForegroundGate` that never fires unless a test explicitly releases it.
@MainActor final class FakeForegroundGate: ForegroundGate {
    private var actions: [@MainActor () -> Void] = []
    var pendingCount: Int { actions.count }

    func onFirstForeground(_ action: @escaping @MainActor () -> Void) {
        actions.append(action)
    }

    func reachForeground() {
        let pending = actions
        actions.removeAll()
        pending.forEach { $0() }
    }
}
