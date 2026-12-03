import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct AttendanceViewModelTests {
    private static let noon = Date(timeIntervalSince1970: 1_716_552_000) // Fri 2024-05-24 12:00 UTC
    private static let general = AttendanceLocationID.generalTimeclock

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func makeViewModel(
        attendance: [String: LocationAttendance] = [:],
        worksites: [WorkLocation] = []
    ) -> (AttendanceViewModel, FakeAttendanceRepository, DefaultWorkLocationRepository) {
        let fake = FakeAttendanceRepository(attendance: attendance)
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        worksites.forEach(workLocations.registerWorkLocation)
        let viewModel = AttendanceViewModel(
            attendanceRepository: fake,
            workLocationRepository: workLocations,
            now: { Self.noon },
            calendar: Self.utc,
            locale: Locale(identifier: "en_US")
        )
        return (viewModel, fake, workLocations)
    }

    private func office() throws -> WorkLocation {
        try WorkLocation(id: "office", name: "Office", latitude: 37.7749, longitude: -122.4194, radiusMeters: 150)
    }

    @Test func todayDateNameUsesInjectedClockAndLocale() {
        let (viewModel, _, _) = makeViewModel()
        #expect(viewModel.todayDateName == "Friday, May 24")
        #expect(viewModel.uiState.todayDateName == "Friday, May 24")
    }

    @Test func refreshDateCrossesMidnight() {
        @MainActor final class Clock { var now = AttendanceViewModelTests.noon }
        let clock = Clock()
        let viewModel = AttendanceViewModel(
            attendanceRepository: FakeAttendanceRepository(),
            workLocationRepository: DefaultWorkLocationRepository(store: InMemorySecureStore()),
            now: { clock.now },
            calendar: Self.utc,
            locale: Locale(identifier: "en_US")
        )
        #expect(viewModel.uiState.todayDateName == "Friday, May 24")
        clock.now = Self.noon.addingTimeInterval(13 * 3600) // 01:00 UTC on the 25th
        #expect(viewModel.uiState.todayDateName == "Friday, May 24")
        viewModel.refreshDate()
        #expect(viewModel.uiState.todayDateName == "Saturday, May 25")
    }

    @Test func startsIdleWithNoStatus() {
        let (viewModel, _, _) = makeViewModel()
        #expect(!viewModel.uiState.isClockedIn)
        #expect(viewModel.uiState.status == nil)
    }

    @Test func clockInWithNoWorksiteRecordsManualAgainstGeneralTimeclock() {
        let (viewModel, fake, _) = makeViewModel()
        viewModel.onClockIn()
        #expect(fake.recordedClockIns == [.init(locationId: Self.general, source: .manual, date: nil)])
        #expect(fake.recordedClockOuts.isEmpty)
    }

    @Test func clockOutWithNoWorksiteRecordsManualAgainstGeneralTimeclock() {
        let (viewModel, fake, _) = makeViewModel()
        viewModel.onClockOut()
        #expect(fake.recordedClockOuts == [.init(locationId: Self.general, source: .manual, date: nil)])
    }

    @Test func clockInWithActiveWorksiteRecordsAgainstIt() throws {
        let (viewModel, fake, _) = makeViewModel(worksites: [try office()])
        viewModel.onClockIn()
        #expect(fake.recordedClockIns.map(\.locationId) == ["office"])
    }

    @Test func showsClockedInStatusFromGeneralRecord() {
        let (viewModel, _, _) = makeViewModel(attendance: [Self.general: .init(lastClockIn: Self.noon)])
        #expect(viewModel.uiState.isClockedIn)
        #expect(viewModel.uiState.status == .clockedIn(at: Self.noon))
    }

    @Test func manualClockOutShowsButAutomaticDoesNot() {
        let out = Self.noon.addingTimeInterval(3600)
        let manual = LocationAttendance(lastClockIn: Self.noon, lastClockOut: out, lastClockOutManual: true)
        let auto = LocationAttendance(lastClockIn: Self.noon, lastClockOut: out, lastClockOutManual: false)
        #expect(makeViewModel(attendance: [Self.general: manual]).0.uiState.status == .clockedOut(at: out))
        #expect(makeViewModel(attendance: [Self.general: auto]).0.uiState.status == nil)
    }

    @Test func laterClockInResetsClockOutStatus() {
        let out = Self.noon.addingTimeInterval(3600)
        let again = LocationAttendance(
            lastClockIn: out.addingTimeInterval(60), lastClockOut: out, lastClockOutManual: true
        )
        let (viewModel, _, _) = makeViewModel(attendance: [Self.general: again])
        #expect(viewModel.uiState.status == .clockedIn(at: out.addingTimeInterval(60)))
    }

    @Test func followsRepositoryUpdates() {
        let (viewModel, fake, _) = makeViewModel()
        fake.setAttendance([Self.general: .init(lastClockIn: Self.noon)])
        #expect(viewModel.uiState.isClockedIn)
        fake.setAttendance([:])
        #expect(!viewModel.uiState.isClockedIn)
    }

    @Test func statusTracksTheActiveWorksiteRecord() throws {
        let site = try office()
        let (viewModel, _, _) = makeViewModel(
            attendance: [Self.general: .init(lastClockIn: Self.noon)],
            worksites: [site]
        )
        // The general record is not the active record, so the card is idle.
        #expect(!viewModel.uiState.isClockedIn)
    }

    @Test func releasesViewModelWhenDropped() {
        let fake = FakeAttendanceRepository()
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        weak var weakViewModel: AttendanceViewModel?
        do {
            let viewModel = AttendanceViewModel(attendanceRepository: fake, workLocationRepository: workLocations)
            weakViewModel = viewModel
        }
        #expect(weakViewModel == nil)
    }
}
