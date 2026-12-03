import Combine
import Foundation
@testable import EmployeeAttendance

/// An `AppActivationSignal` a test fires by hand.
@MainActor final class FakeAppActivationSignal: AppActivationSignal {
    private let subject = PassthroughSubject<Void, Never>()
    var didBecomeActive: AnyPublisher<Void, Never> { subject.eraseToAnyPublisher() }
    func activate() { subject.send() }
}
