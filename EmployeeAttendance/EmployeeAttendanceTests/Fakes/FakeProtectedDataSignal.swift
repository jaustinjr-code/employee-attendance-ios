import Combine
import Foundation
@testable import EmployeeAttendance

/// A `ProtectedDataSignal` a test fires by hand, as the first unlock after boot would.
@MainActor final class FakeProtectedDataSignal: ProtectedDataSignal {
    private let subject = PassthroughSubject<Void, Never>()

    var protectedDataAvailable: AnyPublisher<Void, Never> { subject.eraseToAnyPublisher() }

    /// Number of live subscribers is not observable on a subject, so tests assert behavior instead.
    func fire() { subject.send() }
}
