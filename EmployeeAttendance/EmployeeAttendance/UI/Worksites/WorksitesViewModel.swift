import Combine
import Foundation
import Observation
import OSLog

/// Backs the worksite list: exposes the registered worksites and mediates set active and remove.
///
/// Switching the active worksite while clocked in needs the user's confirmation, because the switch
/// clocks them out of the one they leave (W2). `onSetActive` therefore either switches at once or
/// parks the request in `uiState.pendingSwitch`, and `onConfirmSwitchActive` completes it.
///
/// Like Android, the confirmed switch also posts a "Clocked out at X" notification (no Undo) naming the
/// worksite the user left.
@Observable
final class WorksitesViewModel {
    private(set) var uiState = WorksitesUiState()

    @ObservationIgnored private let workLocationRepository: any WorkLocationRepository
    @ObservationIgnored private let attendanceRepository: any AttendanceRepository
    @ObservationIgnored private let notifier: any ClockNotifier
    @ObservationIgnored private let now: () -> Date
    /// The latest notification post. It captures no `self`, finishes on its own, and must not be
    /// cancelled when the screen goes away, or the user would miss the notification for a clock-out that
    /// was recorded. So it has an owner (this property) but no cancellation.
    @ObservationIgnored private var notifyTask: Task<Void, Never>?
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private let logger = AppLog.logger("WorksitesViewModel")

    static func make(_ container: AppContainer) -> WorksitesViewModel {
        WorksitesViewModel(
            workLocationRepository: container.workLocationRepository,
            attendanceRepository: container.attendanceRepository,
            notifier: container.clockNotifier
        )
    }

    init(
        workLocationRepository: any WorkLocationRepository,
        attendanceRepository: any AttendanceRepository,
        notifier: any ClockNotifier,
        now: @escaping () -> Date = { Date() }
    ) {
        self.workLocationRepository = workLocationRepository
        self.attendanceRepository = attendanceRepository
        self.notifier = notifier
        self.now = now
        Publishers.CombineLatest3(
            workLocationRepository.workLocations,
            workLocationRepository.activeWorkLocation,
            attendanceRepository.attendance
        )
        .sink { [weak self] worksites, active, attendance in
            self?.apply(worksites: worksites, active: active, attendance: attendance)
        }
        .store(in: &cancellables)
    }

    /// The user asked to make `id` active. Switches at once unless the active worksite is clocked in,
    /// in which case it waits for `onConfirmSwitchActive` (W2).
    func onSetActive(id: String) {
        guard id != uiState.activeId else { return }
        guard uiState.activeClockedIn,
              let current = uiState.activeWorksite,
              let target = uiState.worksites.first(where: { $0.id == id }) else {
            workLocationRepository.setActiveWorkLocation(id: id)
            return
        }
        uiState.pendingSwitch = .init(targetId: id, currentName: current.name, targetName: target.name)
    }

    /// The user confirmed the switch: clocks them out of the worksite they leave (manual, as on
    /// Android), then makes `id` active. Both steps are synchronous, so nothing interleaves.
    func onConfirmSwitchActive(id: String) {
        if let previous = workLocationRepository.currentActiveWorkLocation,
           previous.id != id,
           attendanceRepository.currentAttendance[previous.id]?.isClockedIn == true {
            logger.debug("switching away from a clocked-in worksite; clocking out first")
            attendanceRepository.recordClockOut(locationId: previous.id, source: .manual)
            let request = ClockNotificationRequest(
                kind: .recorded(withUndo: false),
                worksiteName: previous.name,
                payload: ClockNotificationPayload(locationId: previous.id, type: .clockOut, timestamp: now(), source: .manual)
            )
            let notifier = notifier
            notifyTask = Task { await notifier.post(request) }
        }
        workLocationRepository.setActiveWorkLocation(id: id)
        uiState.pendingSwitch = nil
    }

    /// The user cancelled the switch.
    func onDismissSwitch() {
        uiState.pendingSwitch = nil
    }

    /// The user asked to remove `id`. Asks first and removes nothing.
    func onRemove(id: String) {
        guard let worksite = uiState.worksites.first(where: { $0.id == id }) else { return }
        uiState.pendingRemoval = .init(id: id, name: worksite.name)
    }

    /// The user confirmed the removal.
    func onConfirmRemove(id: String) {
        workLocationRepository.removeWorkLocation(id: id)
        uiState.pendingRemoval = nil
    }

    func onDismissRemove() {
        uiState.pendingRemoval = nil
    }

    private func apply(worksites: [WorkLocation], active: WorkLocation?, attendance: [String: LocationAttendance]) {
        var updated = WorksitesUiState(
            worksites: worksites,
            activeId: active?.id,
            activeClockedIn: active.map { attendance[$0.id]?.isClockedIn == true } ?? false
        )
        // Keep a switch the user is deciding on, unless the world moved under it: the target is gone,
        // already active, or the user is no longer clocked in (nothing left to confirm).
        if let pending = uiState.pendingSwitch,
           updated.activeClockedIn,
           pending.targetId != updated.activeId,
           worksites.contains(where: { $0.id == pending.targetId }) {
            updated.pendingSwitch = pending
        }
        if let pending = uiState.pendingRemoval, worksites.contains(where: { $0.id == pending.id }) {
            updated.pendingRemoval = pending
        }
        if updated != uiState { uiState = updated }
    }
}
