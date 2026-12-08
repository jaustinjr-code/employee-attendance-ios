import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct WorksitesViewModelTests {
    private static let noon = Date(timeIntervalSince1970: 1_716_552_000)

    private func site(_ id: String, name: String) throws -> WorkLocation {
        try WorkLocation(id: id, name: name, latitude: 37.7749, longitude: -122.4194, radiusMeters: 150)
    }

    private func makeViewModel(
        attendance: [String: LocationAttendance] = [:]
    ) throws -> (WorksitesViewModel, DefaultWorkLocationRepository, FakeAttendanceRepository) {
        let (viewModel, workLocations, attendance, _) = try makeViewModelWithNotifier(attendance: attendance)
        return (viewModel, workLocations, attendance)
    }

    private func makeViewModelWithNotifier(
        attendance: [String: LocationAttendance] = [:]
    ) throws -> (WorksitesViewModel, DefaultWorkLocationRepository, FakeAttendanceRepository, FakeClockNotifier) {
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        workLocations.registerWorkLocation(try site("a", name: "Alpha"))
        workLocations.registerWorkLocation(try site("b", name: "Beta"))
        let attendanceRepository = FakeAttendanceRepository(attendance: attendance)
        let notifier = FakeClockNotifier()
        let viewModel = WorksitesViewModel(
            workLocationRepository: workLocations, attendanceRepository: attendanceRepository,
            notifier: notifier, now: { Self.noon }
        )
        return (viewModel, workLocations, attendanceRepository, notifier)
    }

    // MARK: list (W1)

    @Test func listsWorksitesWithTheActiveOneMarked() throws {
        let (viewModel, _, _) = try makeViewModel()
        #expect(viewModel.uiState.worksites.map(\.id) == ["a", "b"])
        #expect(viewModel.uiState.activeId == "a")
        #expect(viewModel.uiState.activeWorksite?.name == "Alpha")
    }

    @Test func setActiveSwitchesAtOnceWhenNotClockedIn() throws {
        let (viewModel, workLocations, _) = try makeViewModel()
        viewModel.onSetActive(id: "b")
        #expect(workLocations.currentActiveWorkLocation?.id == "b")
        #expect(viewModel.uiState.activeId == "b")
        #expect(viewModel.uiState.pendingSwitch == nil)
    }

    @Test func setActiveOfTheActiveWorksiteDoesNothing() throws {
        let (viewModel, _, _) = try makeViewModel(attendance: ["a": .init(lastClockIn: Self.noon)])
        viewModel.onSetActive(id: "a")
        #expect(viewModel.uiState.pendingSwitch == nil)
    }

    @Test func removeOnlyAsksAndChangesNothing() throws {
        let (viewModel, workLocations, _) = try makeViewModel()
        viewModel.onRemove(id: "a")
        #expect(viewModel.uiState.pendingRemoval == .init(id: "a", name: "Alpha"))
        #expect(workLocations.currentWorkLocations.count == 2)
    }

    @Test func cancellingTheRemovalKeepsTheWorksite() throws {
        let (viewModel, workLocations, _) = try makeViewModel()
        viewModel.onRemove(id: "a")
        viewModel.onDismissRemove()
        #expect(viewModel.uiState.pendingRemoval == nil)
        #expect(workLocations.currentWorkLocations.count == 2)
    }

    @Test func removingAnUnknownWorksiteAsksNothing() throws {
        let (viewModel, _, _) = try makeViewModel()
        viewModel.onRemove(id: "zzz")
        #expect(viewModel.uiState.pendingRemoval == nil)
    }

    @Test func confirmingTheRemovalDropsTheWorksiteAndTheActiveFallsBack() throws {
        let (viewModel, _, _) = try makeViewModel()
        viewModel.onRemove(id: "a")
        viewModel.onConfirmRemove(id: "a")
        #expect(viewModel.uiState.pendingRemoval == nil)
        #expect(viewModel.uiState.worksites.map(\.id) == ["b"])
        #expect(viewModel.uiState.activeId == "b")
        viewModel.onConfirmRemove(id: "b")
        #expect(viewModel.uiState.worksites.isEmpty)
        #expect(viewModel.uiState.activeId == nil)
    }

    // MARK: switching while clocked in (W2)

    @Test func switchingWhileClockedInAsksFirstAndChangesNothing() throws {
        let (viewModel, workLocations, attendance) = try makeViewModel(attendance: ["a": .init(lastClockIn: Self.noon)])
        #expect(viewModel.uiState.activeClockedIn)
        viewModel.onSetActive(id: "b")
        #expect(viewModel.uiState.pendingSwitch == .init(targetId: "b", currentName: "Alpha", targetName: "Beta"))
        #expect(workLocations.currentActiveWorkLocation?.id == "a")
        #expect(attendance.recordedClockOuts.isEmpty)
    }

    @Test func confirmingClocksOutOfThePreviousWorksiteManuallyThenSwitches() throws {
        let (viewModel, workLocations, attendance) = try makeViewModel(attendance: ["a": .init(lastClockIn: Self.noon)])
        viewModel.onSetActive(id: "b")
        viewModel.onConfirmSwitchActive(id: "b")
        #expect(attendance.recordedClockOuts == [.init(locationId: "a", source: .manual, date: nil)])
        #expect(workLocations.currentActiveWorkLocation?.id == "b")
        #expect(viewModel.uiState.pendingSwitch == nil)
    }

    @Test func confirmingPostsAClockedOutNotificationNamingThePreviousWorksite() async throws {
        let (viewModel, _, _, notifier) = try makeViewModelWithNotifier(attendance: ["a": .init(lastClockIn: Self.noon)])
        viewModel.onConfirmSwitchActive(id: "b")
        await settle { !notifier.posted.isEmpty }
        let request = try #require(notifier.posted.first)
        #expect(notifier.posted.count == 1)
        #expect(request.kind == .recorded(withUndo: false))
        #expect(request.worksiteName == "Alpha")
        #expect(request.payload.locationId == "a")
        #expect(request.payload.type == .clockOut)
        #expect(request.payload.source == .manual)
        #expect(request.payload.timestamp == Self.noon)
    }

    @Test func switchingWhenNotClockedInPostsNothing() async throws {
        let (viewModel, _, _, notifier) = try makeViewModelWithNotifier()
        viewModel.onConfirmSwitchActive(id: "b")
        await quiesce()
        #expect(notifier.posted.isEmpty)
    }

    @Test func cancellingLeavesEverythingAsItWas() throws {
        let (viewModel, workLocations, attendance) = try makeViewModel(attendance: ["a": .init(lastClockIn: Self.noon)])
        viewModel.onSetActive(id: "b")
        viewModel.onDismissSwitch()
        #expect(viewModel.uiState.pendingSwitch == nil)
        #expect(workLocations.currentActiveWorkLocation?.id == "a")
        #expect(attendance.recordedClockOuts.isEmpty)
    }

    @Test func confirmingWhenNotClockedInSwitchesWithoutClockingOut() throws {
        let (viewModel, workLocations, attendance) = try makeViewModel()
        viewModel.onConfirmSwitchActive(id: "b")
        #expect(attendance.recordedClockOuts.isEmpty)
        #expect(workLocations.currentActiveWorkLocation?.id == "b")
    }

    @Test func aPendingSwitchIsDroppedWhenTheUserIsNoLongerClockedIn() throws {
        let (viewModel, _, attendance) = try makeViewModel(attendance: ["a": .init(lastClockIn: Self.noon)])
        viewModel.onSetActive(id: "b")
        attendance.setAttendance(["a": .init(lastClockIn: Self.noon, lastClockOut: Self.noon.addingTimeInterval(60))])
        #expect(viewModel.uiState.pendingSwitch == nil)
    }

    @Test func aPendingSwitchIsDroppedWhenItsTargetIsRemoved() throws {
        let (viewModel, _, _) = try makeViewModel(attendance: ["a": .init(lastClockIn: Self.noon)])
        viewModel.onSetActive(id: "b")
        viewModel.onConfirmRemove(id: "b")
        #expect(viewModel.uiState.pendingSwitch == nil)
    }

    @Test func aPendingSwitchSurvivesUnrelatedChanges() throws {
        let (viewModel, workLocations, _) = try makeViewModel(attendance: ["a": .init(lastClockIn: Self.noon)])
        viewModel.onSetActive(id: "b")
        workLocations.registerWorkLocation(try site("c", name: "Gamma"))
        #expect(viewModel.uiState.pendingSwitch?.targetId == "b")
    }

    @Test func releasesViewModelWhenDropped() throws {
        weak var weakViewModel: WorksitesViewModel?
        do {
            let (viewModel, _, _) = try makeViewModel()
            weakViewModel = viewModel
        }
        #expect(weakViewModel == nil)
    }
}
