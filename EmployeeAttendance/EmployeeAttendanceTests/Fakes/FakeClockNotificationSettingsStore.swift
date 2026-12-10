import Combine
import Foundation
@testable import EmployeeAttendance

/// An in-memory `ClockNotificationSettingsStore`: default `notifyUndo`, publishes only on change,
/// `clearAll()` restores the default.
@MainActor final class FakeClockNotificationSettingsStore: ClockNotificationSettingsStore {
    var preference: AnyPublisher<ClockNotificationPreference, Never> { subject.eraseToAnyPublisher() }
    var currentPreference: ClockNotificationPreference { subject.value }
    private(set) var clearAllCount = 0
    private let subject: CurrentValueSubject<ClockNotificationPreference, Never>

    init(preference: ClockNotificationPreference = .default) {
        subject = CurrentValueSubject(preference)
    }

    func setPreference(_ preference: ClockNotificationPreference) {
        if preference != subject.value { subject.send(preference) }
    }

    func clearAll() {
        clearAllCount += 1
        setPreference(.default)
    }
}
