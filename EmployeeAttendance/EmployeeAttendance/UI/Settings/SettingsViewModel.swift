import Combine
import Foundation
import Observation

/// Backs the settings screen: the clock notification preference (S1), the reverse-geocode toggle (S2),
/// and "Delete all data" (S3). The stores are the source of truth and are shared with the code that
/// reads them (`AttendanceAutoClockController`, `WorksiteRegistrationViewModel`), so a change applies to
/// the next event with no restart.
///
/// Deleting needs two steps: `onDeleteTapped()` only asks, and nothing is erased until
/// `onDeleteConfirmed()`.
@Observable
final class SettingsViewModel {
    private(set) var uiState = SettingsUiState()

    @ObservationIgnored private let clockSettings: any ClockNotificationSettingsStore
    @ObservationIgnored private let privacySettings: any PrivacySettingsStore
    @ObservationIgnored private let eraser: any AppDataEraser
    @ObservationIgnored private let notifications: any NotificationAuthorizer
    /// The authorization read in flight. Replaced by a newer read and cancelled in `deinit`.
    @ObservationIgnored private var authorizationTask: Task<Void, Never>?
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    /// The erase in flight. It captures no strong `self` and is deliberately NOT cancelled when the
    /// screen goes away: the user confirmed a deletion, and stopping it half-way would leave data behind.
    @ObservationIgnored private var deleteTask: Task<Void, Never>?

    static func make(_ container: AppContainer) -> SettingsViewModel {
        SettingsViewModel(
            clockSettings: container.clockNotificationSettingsStore,
            privacySettings: container.privacySettingsStore,
            eraser: container.appDataEraser,
            notifications: container.notificationAuthorizer
        )
    }

    init(
        clockSettings: any ClockNotificationSettingsStore,
        privacySettings: any PrivacySettingsStore,
        eraser: any AppDataEraser,
        notifications: any NotificationAuthorizer
    ) {
        self.notifications = notifications
        self.clockSettings = clockSettings
        self.privacySettings = privacySettings
        self.eraser = eraser
        Publishers.CombineLatest(clockSettings.preference, privacySettings.reverseGeocodeEnabled)
            .sink { [weak self] preference, reverseGeocode in
                self?.apply(preference: preference, reverseGeocodeEnabled: reverseGeocode)
            }
            .store(in: &cancellables)
    }

    isolated deinit {
        authorizationTask?.cancel()
    }

    /// The screen appeared or the app became active: re-read whether notifications are allowed, which
    /// the user may have changed in Settings. Read-only: it never asks the system for anything.
    func refreshNotificationAuthorization() {
        authorizationTask?.cancel()
        authorizationTask = Task { [weak self, notifications] in
            let authorized = await notifications.isAuthorized()
            guard !Task.isCancelled, let self else { return }
            if uiState.notificationsAuthorized != authorized { uiState.notificationsAuthorized = authorized }
        }
    }

    func onPreferenceSelected(_ preference: ClockNotificationPreference) {
        clockSettings.setPreference(preference)
    }

    func onReverseGeocodeChanged(_ enabled: Bool) {
        privacySettings.setReverseGeocodeEnabled(enabled)
    }

    /// Asks for confirmation. Erases nothing.
    func onDeleteTapped() {
        guard !uiState.isDeleting else { return }
        uiState.isConfirmingDelete = true
    }

    func onDeleteCancelled() {
        uiState.isConfirmingDelete = false
    }

    /// Erases everything. Does nothing unless the confirmation is showing, so it cannot run twice or
    /// without being asked.
    func onDeleteConfirmed() {
        guard uiState.isConfirmingDelete, !uiState.isDeleting else { return }
        uiState.isConfirmingDelete = false
        uiState.deleteStatus = .deleting
        let eraser = eraser
        deleteTask = Task { [weak self] in
            await eraser.eraseAll()
            self?.uiState.deleteStatus = .deleted
            self?.deleteTask = nil
        }
    }

    private func apply(preference: ClockNotificationPreference, reverseGeocodeEnabled: Bool) {
        // Both stores publish only on change. The erase resets them to their defaults, which flows
        // through here and shows the defaults on screen.
        if uiState.preference != preference { uiState.preference = preference }
        if uiState.reverseGeocodeEnabled != reverseGeocodeEnabled { uiState.reverseGeocodeEnabled = reverseGeocodeEnabled }
    }
}
