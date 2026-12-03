import Combine
import Foundation
@testable import EmployeeAttendance

/// A `LocationPermissionRepository` for view model tests. State is set directly; every call is recorded.
@MainActor final class FakeLocationPermissionRepository: LocationPermissionRepository {
    private let permissionSubject: CurrentValueSubject<LocationPermissionState, Never>
    private let promptSubject: CurrentValueSubject<LocationPermissionPromptState, Never>

    var permission: AnyPublisher<LocationPermissionState, Never> { permissionSubject.eraseToAnyPublisher() }
    var currentPermission: LocationPermissionState { permissionSubject.value }
    var promptState: AnyPublisher<LocationPermissionPromptState, Never> { promptSubject.eraseToAnyPublisher() }
    var currentPromptState: LocationPermissionPromptState { promptSubject.value }

    private(set) var refreshCount = 0
    private(set) var whenInUseRequestCount = 0
    private(set) var alwaysRequestCount = 0
    private(set) var notificationRequestCount = 0
    private(set) var dismissed: [LocationPermissionPrompt] = []
    private(set) var clearDismissedCount = 0
    private(set) var clearAllCount = 0
    /// What the request methods return.
    var whenInUseOutcome: LocationPermissionRequestOutcome = .requested
    var alwaysOutcome: LocationPermissionRequestOutcome = .requested
    var notificationsGranted = true

    init(
        permission: LocationPermissionState = .notDetermined,
        promptState: LocationPermissionPromptState = LocationPermissionPromptState()
    ) {
        permissionSubject = CurrentValueSubject(permission)
        promptSubject = CurrentValueSubject(promptState)
    }

    func setPermission(_ state: LocationPermissionState) { permissionSubject.send(state) }
    func setPromptState(_ state: LocationPermissionPromptState) { promptSubject.send(state) }

    /// Forces `requiresSettings(for:)` for a prompt. Unset prompts derive the answer the way the real
    /// repository does.
    var requiresSettingsOverride: [LocationPermissionPrompt: Bool] = [:]

    func requiresSettings(for prompt: LocationPermissionPrompt) -> Bool {
        if let forced = requiresSettingsOverride[prompt] { return forced }
        switch prompt {
        case .enableForeground: return currentPermission.requiresSettings
        case .upgradeToAlways: return currentPermission.isDegraded && currentPromptState.hasRequestedAlways
        }
    }

    func refresh() { refreshCount += 1 }

    func requestWhenInUse() -> LocationPermissionRequestOutcome {
        whenInUseRequestCount += 1
        return whenInUseOutcome
    }

    func requestAlways() -> LocationPermissionRequestOutcome {
        alwaysRequestCount += 1
        return alwaysOutcome
    }

    func requestNotificationAuthorization() async -> Bool {
        notificationRequestCount += 1
        return notificationsGranted
    }

    func dismissPrompt(_ prompt: LocationPermissionPrompt) {
        dismissed.append(prompt)
        var state = promptSubject.value
        state.dismissedPrompts.insert(prompt)
        promptSubject.send(state)
    }

    func clearDismissedPrompts() {
        clearDismissedCount += 1
        var state = promptSubject.value
        state.dismissedPrompts = []
        promptSubject.send(state)
    }

    func clearAll() {
        clearAllCount += 1
        var state = promptSubject.value
        state.dismissedPrompts = []
        promptSubject.send(state)
    }
}
