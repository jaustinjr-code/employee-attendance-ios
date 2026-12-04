import Foundation
@testable import EmployeeAttendance

/// A `NotificationAuthorizer` that answers with a fixed result and counts requests.
@MainActor final class FakeNotificationAuthorizer: NotificationAuthorizer {
    var authorized: Bool
    /// What a request resolves to, and sets `authorized` to.
    var grantsOnRequest: Bool
    private(set) var requestCount = 0

    init(authorized: Bool = false, grantsOnRequest: Bool = true) {
        self.authorized = authorized
        self.grantsOnRequest = grantsOnRequest
    }

    func isAuthorized() async -> Bool { authorized }

    func requestAuthorization() async -> Bool {
        requestCount += 1
        if !authorized { authorized = grantsOnRequest }
        return authorized
    }
}
