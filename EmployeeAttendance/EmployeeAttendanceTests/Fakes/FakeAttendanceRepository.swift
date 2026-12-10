import Combine
import Foundation
@testable import EmployeeAttendance

/// A scriptable `AttendanceRepository` for view model tests. Call `setAttendance(_:)` to drive the stream,
/// and read the `recorded...` arrays to assert what the code under test asked for. Mutating calls do
/// not change state on their own, so a test controls exactly what the view model observes.
@MainActor final class FakeAttendanceRepository: AttendanceRepository {
    struct Recorded: Equatable {
        let locationId: String
        let source: ClockSource
        let date: Date?
    }

    private let subject: CurrentValueSubject<[String: LocationAttendance], Never>

    private(set) var recordedClockIns: [Recorded] = []
    private(set) var recordedClockOuts: [Recorded] = []
    private(set) var undoneLocationIds: [String] = []
    private(set) var clearAllCount = 0

    init(attendance: [String: LocationAttendance] = [:]) {
        subject = CurrentValueSubject(attendance)
    }

    /// Publishes a new derived state to subscribers, like the real repository does after a mutation.
    func setAttendance(_ attendance: [String: LocationAttendance]) {
        subject.send(attendance)
    }

    // MARK: AttendanceRepository

    var attendance: AnyPublisher<[String: LocationAttendance], Never> { subject.eraseToAnyPublisher() }

    var currentAttendance: [String: LocationAttendance] { subject.value }

    func recordClockIn(locationId: String, source: ClockSource, at date: Date?) {
        recordedClockIns.append(Recorded(locationId: locationId, source: source, date: date))
    }

    func recordClockOut(locationId: String, source: ClockSource, at date: Date?) {
        recordedClockOuts.append(Recorded(locationId: locationId, source: source, date: date))
    }

    func undoLast(locationId: String) {
        undoneLocationIds.append(locationId)
    }

    func clearAll() {
        clearAllCount += 1
    }
}
