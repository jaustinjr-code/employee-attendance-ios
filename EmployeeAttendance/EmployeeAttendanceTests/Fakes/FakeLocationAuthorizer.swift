import Foundation
@testable import EmployeeAttendance

/// A `LocationAuthorizer` whose state a test sets directly. It records requests and, like the real
/// one, pushes nothing on its own: a test calls `simulateChange(_:)` to model the system's answer.
@MainActor final class FakeLocationAuthorizer: LocationAuthorizer {
    var currentState: LocationPermissionState
    var onChange: (@MainActor (LocationPermissionState) -> Void)?
    private(set) var whenInUseRequestCount = 0
    private(set) var alwaysRequestCount = 0

    init(state: LocationPermissionState = .notDetermined) {
        currentState = state
    }

    func requestWhenInUse() { whenInUseRequestCount += 1 }
    func requestAlways() { alwaysRequestCount += 1 }

    /// Changes the state and fires the push handler, as `locationManagerDidChangeAuthorization` does.
    func simulateChange(_ state: LocationPermissionState) {
        currentState = state
        onChange?(state)
    }

    /// Changes the state WITHOUT a push, as when the user changed it in Settings while suspended.
    func setSilently(_ state: LocationPermissionState) {
        currentState = state
    }
}
