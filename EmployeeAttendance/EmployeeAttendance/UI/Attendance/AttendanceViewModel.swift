import Combine
import Foundation
import Observation

/// Backs the attendance home screen. Derives `AttendanceUiState` from the attendance log and the
/// active worksite, and records manual clock events.
///
/// With no active worksite, the manual clock button records against the general timeclock, and the
/// status card reflects that same record (Android parity, F3).
@Observable
final class AttendanceViewModel {
    private(set) var uiState = AttendanceUiState()

    @ObservationIgnored private let attendanceRepository: any AttendanceRepository
    @ObservationIgnored private let workLocationRepository: any WorkLocationRepository
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let locale: Locale
    // Owned by this view model: the subscription ends when it is deallocated, so the repository
    // never keeps a screen alive. The sink holds `self` weakly.
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()

    static func make(_ container: AppContainer) -> AttendanceViewModel {
        AttendanceViewModel(
            attendanceRepository: container.attendanceRepository,
            workLocationRepository: container.workLocationRepository
        )
    }

    init(
        attendanceRepository: any AttendanceRepository,
        workLocationRepository: any WorkLocationRepository,
        now: @escaping () -> Date = { Date() },
        calendar: Calendar = .current,
        locale: Locale = .current
    ) {
        self.attendanceRepository = attendanceRepository
        self.workLocationRepository = workLocationRepository
        self.now = now
        self.calendar = calendar
        self.locale = locale
        uiState.todayDateName = todayDateName

        Publishers.CombineLatest(workLocationRepository.activeWorkLocation, attendanceRepository.attendance)
            .sink { [weak self] activeWorkLocation, attendance in
                self?.apply(activeId: activeWorkLocation?.id, attendance: attendance)
            }
            .store(in: &cancellables)
    }

    /// Today's date name, for example "Sunday, May 24".
    var todayDateName: String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).month(.abbreviated).day(.twoDigits)
        return now().formatted(style)
    }

    /// Re-reads the date, so a screen left open past midnight shows the new day.
    func refreshDate() {
        let name = todayDateName
        if uiState.todayDateName != name { uiState.todayDateName = name }
    }

    func onClockIn() {
        attendanceRepository.recordClockIn(locationId: manualClockId, source: .manual)
    }

    func onClockOut() {
        attendanceRepository.recordClockOut(locationId: manualClockId, source: .manual)
    }

    /// The active worksite, or the general timeclock when none is registered.
    private var manualClockId: String {
        workLocationRepository.currentActiveWorkLocation?.id ?? AttendanceLocationID.generalTimeclock
    }

    private func apply(activeId: String?, attendance: [String: LocationAttendance]) {
        let record = attendance[activeId ?? AttendanceLocationID.generalTimeclock]
        uiState.record = record ?? LocationAttendance()
    }
}
