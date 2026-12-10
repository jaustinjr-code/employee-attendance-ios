import Foundation
@testable import EmployeeAttendance

/// A `ClockNotifier` that records what it is asked to post. Follows the contract: never throws.
@MainActor final class FakeClockNotifier: ClockNotifier {
    private(set) var posted: [ClockNotificationRequest] = []
    private(set) var registerCategoriesCount = 0
    private(set) var removeAllCount = 0

    func registerCategories() { registerCategoriesCount += 1 }

    func post(_ request: ClockNotificationRequest) async { posted.append(request) }

    func removeAll() async { removeAllCount += 1 }
}
