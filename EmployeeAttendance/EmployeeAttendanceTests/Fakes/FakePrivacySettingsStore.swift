import Combine
import Foundation
@testable import EmployeeAttendance

/// An in-memory `PrivacySettingsStore` that follows the protocol's contract: default `true`, publishes
/// only on change, `clearAll()` restores the default.
@MainActor final class FakePrivacySettingsStore: PrivacySettingsStore {
    var reverseGeocodeEnabled: AnyPublisher<Bool, Never> { subject.eraseToAnyPublisher() }
    var currentReverseGeocodeEnabled: Bool { subject.value }
    private(set) var clearAllCount = 0
    private let subject: CurrentValueSubject<Bool, Never>

    init(reverseGeocodeEnabled: Bool = true) {
        subject = CurrentValueSubject(reverseGeocodeEnabled)
    }

    func setReverseGeocodeEnabled(_ enabled: Bool) {
        if enabled != subject.value { subject.send(enabled) }
    }

    func clearAll() {
        clearAllCount += 1
        setReverseGeocodeEnabled(true)
    }
}
