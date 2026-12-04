import Combine
import Foundation
@testable import EmployeeAttendance

/// A `ProtectedDataSignal` a test fires by hand, as the first unlock after boot would.
@MainActor final class FakeProtectedDataSignal: ProtectedDataSignal {
    private let subject = PassthroughSubject<Void, Never>()

    /// How many subscriptions are live right now. A repository must hold one only while degraded (M8).
    private(set) var activeSubscriptionCount = 0

    var protectedDataAvailable: AnyPublisher<Void, Never> {
        subject
            .handleEvents(
                receiveSubscription: { [weak self] _ in self?.activeSubscriptionCount += 1 },
                receiveCancel: { [weak self] in self?.activeSubscriptionCount -= 1 }
            )
            .eraseToAnyPublisher()
    }

    func fire() { subject.send() }
}
