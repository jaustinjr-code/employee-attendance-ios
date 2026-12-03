import Combine
import Foundation
import Observation

/// Drives the location permission rationale flow. It combines the system authorization and the
/// persisted prompt state from `LocationPermissionRepository` to decide which dialog to show, and
/// turns the user's choices into repository calls.
///
/// Created once in `RootView` and shared (overview section 5). It never requests authorization on
/// its own: requests happen only from `onPromptConfirmed`, which a dialog button calls (overview
/// section 8). It holds no view or `UIApplication` reference. Leaving the app for Settings is
/// reported to the view as `LocationPermissionConfirmOutcome.openSettings`.
@Observable
final class LocationPermissionViewModel {
    private(set) var uiState = LocationPermissionUiState()

    @ObservationIgnored private let repository: any LocationPermissionRepository
    // Owned by this view model: the subscription ends when it is deallocated. The sink holds `self`
    // weakly, so the repository never keeps this view model alive.
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    /// The in-flight notification request (P7). Cancelled when this view model goes away.
    @ObservationIgnored private var notificationTask: Task<Void, Never>?

    static func make(_ container: AppContainer) -> LocationPermissionViewModel {
        LocationPermissionViewModel(repository: container.locationPermissionRepository)
    }

    init(repository: any LocationPermissionRepository) {
        self.repository = repository
        uiState = Self.makeUiState(
            repository: repository,
            permission: repository.currentPermission,
            promptState: repository.currentPromptState
        )
        Publishers.CombineLatest(repository.permission, repository.promptState)
            .sink { [weak self] permission, promptState in
                self?.apply(permission: permission, promptState: promptState)
            }
            .store(in: &cancellables)
    }

    isolated deinit {
        notificationTask?.cancel()
    }

    /// The scene became active: re-read authorization, which may have changed in Settings (P8).
    func onSceneBecameActive() {
        repository.refresh()
    }

    /// The user asked to set up location (tapped the chip). Forgets earlier "Maybe Later" answers so
    /// the right prompt surfaces again. Requests nothing itself.
    func onSetupRequested() {
        repository.clearDismissedPrompts()
    }

    /// "Maybe Later": suppress the prompt, persisted across relaunch (P6).
    func onPromptDismissed(_ prompt: LocationPermissionPrompt) {
        repository.dismissPrompt(prompt)
    }

    /// The user accepted the dialog. Suppresses the prompt (so a denial does not immediately re-nag),
    /// then either asks the system or reports that Settings is the only way forward.
    func onPromptConfirmed(_ prompt: LocationPermissionPrompt) -> LocationPermissionConfirmOutcome {
        repository.dismissPrompt(prompt)
        switch prompt {
        case .enableForeground:
            guard !uiState.requiresSettingsForForeground else { return .openSettings }
            switch repository.requestWhenInUse() {
            case .requested:
                requestNotificationsAlongside()
                return .handled
            case .requiresSettings:
                return .openSettings
            case .notApplicable:
                return .handled
            }
        case .upgradeToAlways:
            guard !uiState.requiresSettingsForUpgrade else { return .openSettings }
            return repository.requestAlways() == .requiresSettings ? .openSettings : .handled
        }
    }

    /// P7: notification permission is requested with the first location request, so the clock
    /// notifications can be delivered. The system prompts once, so repeats are harmless.
    private func requestNotificationsAlongside() {
        guard notificationTask == nil else { return }
        notificationTask = Task { [weak self, repository] in
            _ = await repository.requestNotificationAuthorization()
            self?.notificationTask = nil
        }
    }

    /// The repository's answers are copied in, never re-derived here. Both subjects have already
    /// committed their new values when a sink fires, so `requiresSettings(for:)` reads current state.
    private static func makeUiState(
        repository: any LocationPermissionRepository,
        permission: LocationPermissionState,
        promptState: LocationPermissionPromptState
    ) -> LocationPermissionUiState {
        LocationPermissionUiState(
            permission: permission,
            promptState: promptState,
            requiresSettingsForForeground: repository.requiresSettings(for: .enableForeground),
            requiresSettingsForUpgrade: repository.requiresSettings(for: .upgradeToAlways)
        )
    }

    private func apply(permission: LocationPermissionState, promptState: LocationPermissionPromptState) {
        let updated = Self.makeUiState(repository: repository, permission: permission, promptState: promptState)
        if updated != uiState { uiState = updated }
    }
}
