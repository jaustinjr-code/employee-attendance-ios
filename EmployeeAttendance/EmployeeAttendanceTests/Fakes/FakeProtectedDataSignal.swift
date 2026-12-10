import Combine
import Foundation
@testable import EmployeeAttendance

/// A `ProtectedDataSignal` a test fires by hand, as the first unlock after boot would.
@MainActor final class FakeProtectedDataSignal: ProtectedDataSignal {
    private let subject = PassthroughSubject<Void, Never>()
    private var reseeder: ProtectedDataReseeder?

    /// How many subscriptions are live right now. There is exactly one while a reseeder is driven (M8).
    private(set) var activeSubscriptionCount = 0

    var protectedDataAvailable: AnyPublisher<Void, Never> {
        subject
            .handleEvents(
                receiveSubscription: { [weak self] _ in self?.activeSubscriptionCount += 1 },
                receiveCancel: { [weak self] in self?.activeSubscriptionCount -= 1 }
            )
            .eraseToAnyPublisher()
    }

    /// Reseeds `items`, in order, on every `fire()`, through a real `ProtectedDataReseeder` this fake keeps.
    func drive(_ items: any Reseedable...) {
        reseeder = ProtectedDataReseeder(signal: self, reseedables: items)
    }

    func fire() { subject.send() }
}
