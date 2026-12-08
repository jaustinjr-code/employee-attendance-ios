import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct LocationPermissionViewModelTests {
    private static let none = LocationPermissionState.notDetermined
    private static let denied = LocationPermissionState(accessLevel: .none, requiresSettings: true)
    private static let whenInUse = LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)
    private static let always = LocationPermissionState(accessLevel: .always, isPrecise: true)

    private func makeViewModel(
        _ permission: LocationPermissionState = LocationPermissionViewModelTests.none,
        promptState: LocationPermissionPromptState = LocationPermissionPromptState()
    ) -> (LocationPermissionViewModel, FakeLocationPermissionRepository) {
        let repository = FakeLocationPermissionRepository(permission: permission, promptState: promptState)
        return (LocationPermissionViewModel(repository: repository), repository)
    }

    /// Lets the notification task the view model starts run to completion.
    private func settle() async {
        for _ in 0..<5 { await Task.yield() }
    }

    // MARK: prompt policy

    struct PolicyCase: Sendable {
        let level: LocationAccessLevel
        let requiresSettings: Bool
        let dismissed: Set<LocationPermissionPrompt>
        let expected: LocationPermissionPrompt?
    }

    @Test(arguments: [
        PolicyCase(level: .none, requiresSettings: false, dismissed: [], expected: .enableForeground),
        PolicyCase(level: .none, requiresSettings: true, dismissed: [], expected: .enableForeground),
        PolicyCase(level: .none, requiresSettings: false, dismissed: [.enableForeground], expected: nil),
        PolicyCase(level: .none, requiresSettings: false, dismissed: [.upgradeToAlways], expected: .enableForeground),
        PolicyCase(level: .whenInUse, requiresSettings: false, dismissed: [], expected: .upgradeToAlways),
        PolicyCase(level: .whenInUse, requiresSettings: false, dismissed: [.upgradeToAlways], expected: nil),
        PolicyCase(level: .whenInUse, requiresSettings: false, dismissed: [.enableForeground], expected: .upgradeToAlways),
        PolicyCase(level: .always, requiresSettings: false, dismissed: [], expected: nil),
        PolicyCase(level: .always, requiresSettings: false, dismissed: [.enableForeground, .upgradeToAlways], expected: nil),
    ])
    func computePromptPolicy(_ policy: PolicyCase) {
        let state = LocationPermissionState(accessLevel: policy.level, requiresSettings: policy.requiresSettings)
        #expect(LocationPermissionUiState.computePrompt(permission: state, dismissed: policy.dismissed, hasActiveWorksite: true) == policy.expected)
    }

    @Test func theUpgradeIsOfferedOnlyOnceAWorksiteIsActive() {
        let whenInUse = LocationPermissionState(accessLevel: .whenInUse)
        #expect(LocationPermissionUiState.computePrompt(permission: whenInUse, dismissed: [], hasActiveWorksite: false) == nil)
        #expect(LocationPermissionUiState.computePrompt(permission: whenInUse, dismissed: [], hasActiveWorksite: true) == .upgradeToAlways)
        // The first prompt does not wait for a worksite.
        #expect(LocationPermissionUiState.computePrompt(permission: .notDetermined, dismissed: [], hasActiveWorksite: false) == .enableForeground)
    }

    @Test func registeringAWorksiteSurfacesTheUpgradeAndRemovingItWithdrawsIt() {
        let repository = FakeLocationPermissionRepository(permission: LocationPermissionState(accessLevel: .whenInUse, isPrecise: true))
        let worksites = DefaultWorkLocationRepository(store: InMemorySecureStore())
        let viewModel = LocationPermissionViewModel(
            repository: repository,
            hasActiveWorksite: worksites.activeWorkLocation.map { $0 != nil }.eraseToAnyPublisher()
        )
        #expect(viewModel.uiState.visiblePrompt == nil)
        worksites.registerWorkLocation(try! WorkLocation(id: "a", name: "A", latitude: 1, longitude: 1, radiusMeters: 100))
        #expect(viewModel.uiState.visiblePrompt == .upgradeToAlways)
        worksites.removeWorkLocation(id: "a")
        #expect(viewModel.uiState.visiblePrompt == nil)
    }

    @Test func noPermissionShowsTheEnablePrompt() {
        let (viewModel, _) = makeViewModel(Self.none)
        #expect(viewModel.uiState.visiblePrompt == .enableForeground)
    }

    @Test func fullAccessShowsNoPrompt() {
        let (viewModel, _) = makeViewModel(Self.always)
        #expect(viewModel.uiState.visiblePrompt == nil)
        #expect(viewModel.uiState.dialog == nil)
    }

    @Test func whileUsingOffersTheUpgradeAndShowsTheDegradedNotice() {
        let (viewModel, _) = makeViewModel(Self.whenInUse)
        #expect(viewModel.uiState.visiblePrompt == .upgradeToAlways)
        #expect(viewModel.uiState.showDegradedNotice)
    }

    @Test func followsAuthorizationChanges() {
        let (viewModel, repository) = makeViewModel(Self.none)
        repository.setPermission(Self.whenInUse)
        #expect(viewModel.uiState.visiblePrompt == .upgradeToAlways)
        repository.setPermission(Self.always)
        #expect(viewModel.uiState.visiblePrompt == nil)
    }

    // MARK: nothing is requested on its own (overview section 8)

    @Test func creatingTheViewModelRequestsNothing() async {
        let (_, repository) = makeViewModel(Self.none)
        await settle()
        #expect(repository.whenInUseRequestCount == 0)
        #expect(repository.alwaysRequestCount == 0)
        #expect(repository.notificationRequestCount == 0)
    }

    @Test func settingUpRequestsNothingItself() async {
        let (viewModel, repository) = makeViewModel(Self.none)
        viewModel.onSetupRequested()
        await settle()
        #expect(repository.whenInUseRequestCount == 0)
        #expect(repository.notificationRequestCount == 0)
    }

    // MARK: dismissals (P3, P6)

    @Test func maybeLaterHidesThePrompt() {
        let (viewModel, repository) = makeViewModel(Self.none)
        viewModel.onPromptDismissed(.enableForeground)
        #expect(repository.dismissed == [.enableForeground])
        #expect(viewModel.uiState.visiblePrompt == nil)
        #expect(repository.whenInUseRequestCount == 0)
    }

    @Test func setupRequestedResurfacesADismissedPrompt() {
        let (viewModel, repository) = makeViewModel(Self.none)
        viewModel.onPromptDismissed(.enableForeground)
        viewModel.onSetupRequested()
        #expect(repository.clearDismissedCount == 1)
        #expect(viewModel.uiState.visiblePrompt == .enableForeground)
    }

    @Test func setupRequestedWithFullAccessShowsNothing() {
        let (viewModel, _) = makeViewModel(Self.always)
        viewModel.onSetupRequested()
        #expect(viewModel.uiState.visiblePrompt == nil)
    }

    @Test func dismissalsSurviveARelaunchThroughTheRealRepository() {
        let store = InMemorySecureStore()
        func makeRepository() -> DefaultLocationPermissionRepository {
            DefaultLocationPermissionRepository(
                authorizer: FakeLocationAuthorizer(state: Self.none),
                notifications: FakeNotificationAuthorizer(),
                store: store
            )
        }
        let first = LocationPermissionViewModel(repository: makeRepository())
        first.onPromptDismissed(.enableForeground)
        #expect(first.uiState.visiblePrompt == nil)

        let second = LocationPermissionViewModel(repository: makeRepository())
        #expect(second.uiState.visiblePrompt == nil)
        second.onSetupRequested()
        #expect(second.uiState.visiblePrompt == .enableForeground)
    }

    // MARK: permanent denial (P5)

    @Test func deniedSwapsTheDialogToOpenSettings() {
        let (viewModel, _) = makeViewModel(Self.denied)
        #expect(viewModel.uiState.requiresSettingsForForeground)
        #expect(viewModel.uiState.dialog == .make(prompt: .enableForeground, requiresSettings: true))
        #expect(viewModel.uiState.dialog != .make(prompt: .enableForeground, requiresSettings: false))
    }

    @Test func copiesTheRepositorysSettingsAnswerInsteadOfDerivingIt() {
        let repository = FakeLocationPermissionRepository(permission: Self.none)
        repository.requiresSettingsOverride = [.enableForeground: true]
        let viewModel = LocationPermissionViewModel(repository: repository)
        #expect(viewModel.uiState.requiresSettingsForForeground)
        #expect(!viewModel.uiState.requiresSettingsForUpgrade)
        repository.requiresSettingsOverride = [.enableForeground: false, .upgradeToAlways: true]
        repository.setPermission(Self.whenInUse)
        #expect(!viewModel.uiState.requiresSettingsForForeground)
        #expect(viewModel.uiState.requiresSettingsForUpgrade)
    }

    @Test func notDeterminedKeepsTheNormalDialog() {
        let (viewModel, _) = makeViewModel(Self.none)
        #expect(!viewModel.uiState.requiresSettingsForForeground)
        #expect(viewModel.uiState.dialog == .make(prompt: .enableForeground, requiresSettings: false))
    }

    @Test func confirmingWhileDeniedOpensSettingsWithoutAnyRequest() async {
        let (viewModel, repository) = makeViewModel(Self.denied)
        #expect(viewModel.onPromptConfirmed(.enableForeground) == .openSettings)
        await settle()
        #expect(repository.whenInUseRequestCount == 0)
        #expect(repository.notificationRequestCount == 0)
    }

    @Test func confirmingFallsBackToSettingsWhenTheRepositoryRefuses() async {
        let (viewModel, repository) = makeViewModel(Self.none)
        repository.whenInUseOutcome = .requiresSettings
        #expect(viewModel.onPromptConfirmed(.enableForeground) == .openSettings)
        await settle()
        #expect(repository.notificationRequestCount == 0)
    }

    // MARK: first request and notifications (P3, P7)

    @Test func confirmingTheEnablePromptRequestsWhileUsingAndNotifications() async {
        let (viewModel, repository) = makeViewModel(Self.none)
        #expect(viewModel.onPromptConfirmed(.enableForeground) == .handled)
        await settle()
        #expect(repository.whenInUseRequestCount == 1)
        #expect(repository.notificationRequestCount == 1)
        #expect(repository.dismissed == [.enableForeground]) // No immediate re-nag after a denial.
        #expect(repository.alwaysRequestCount == 0)
    }

    // MARK: upgrade (P4)

    @Test func confirmingTheUpgradeRequestsAlwaysOnce() async {
        let (viewModel, repository) = makeViewModel(Self.whenInUse)
        #expect(!viewModel.uiState.requiresSettingsForUpgrade)
        #expect(viewModel.uiState.dialog == .make(prompt: .upgradeToAlways, requiresSettings: false))
        #expect(viewModel.onPromptConfirmed(.upgradeToAlways) == .handled)
        await settle()
        #expect(repository.alwaysRequestCount == 1)
        #expect(repository.notificationRequestCount == 0)
        #expect(repository.whenInUseRequestCount == 0)
    }

    @Test func afterTheOneUpgradeRequestOnlySettingsRemains() async {
        var prompt = LocationPermissionPromptState()
        prompt.hasRequestedAlways = true
        let (viewModel, repository) = makeViewModel(Self.whenInUse, promptState: prompt)
        #expect(viewModel.uiState.requiresSettingsForUpgrade)
        #expect(viewModel.uiState.dialog == .make(prompt: .upgradeToAlways, requiresSettings: true))
        #expect(viewModel.onPromptConfirmed(.upgradeToAlways) == .openSettings)
        #expect(repository.alwaysRequestCount == 0)
    }

    @Test func upgradeFallsBackToSettingsWhenTheRepositoryRefuses() {
        let (viewModel, repository) = makeViewModel(Self.whenInUse)
        repository.alwaysOutcome = .requiresSettings
        #expect(viewModel.onPromptConfirmed(.upgradeToAlways) == .openSettings)
    }

    @Test func upgradeRequestedOnceAgainstTheRealRepository() {
        let authorizer = FakeLocationAuthorizer(state: Self.whenInUse)
        let repository = DefaultLocationPermissionRepository(
            authorizer: authorizer,
            notifications: FakeNotificationAuthorizer(),
            store: InMemorySecureStore()
        )
        let viewModel = LocationPermissionViewModel(repository: repository)
        #expect(viewModel.onPromptConfirmed(.upgradeToAlways) == .handled)
        #expect(authorizer.alwaysRequestCount == 1)
        // The user kept While Using. The chip asks again, and now only Settings can help.
        viewModel.onSetupRequested()
        #expect(viewModel.uiState.visiblePrompt == .upgradeToAlways)
        #expect(viewModel.onPromptConfirmed(.upgradeToAlways) == .openSettings)
        #expect(authorizer.alwaysRequestCount == 1)
    }

    // MARK: refresh (P8)

    @Test func becomingActiveRefreshesAuthorization() {
        let (viewModel, repository) = makeViewModel(Self.none)
        viewModel.onSceneBecameActive()
        #expect(repository.refreshCount == 1)
    }

    @Test func aChangeMadeInSettingsShowsAfterTheNextRefresh() {
        let authorizer = FakeLocationAuthorizer(state: Self.denied)
        let repository = DefaultLocationPermissionRepository(
            authorizer: authorizer,
            notifications: FakeNotificationAuthorizer(),
            store: InMemorySecureStore()
        )
        let viewModel = LocationPermissionViewModel(repository: repository)
        #expect(viewModel.uiState.requiresSettingsForForeground)
        authorizer.setSilently(Self.always)
        viewModel.onSceneBecameActive()
        #expect(viewModel.uiState.permission.accessLevel == .always)
        #expect(viewModel.uiState.visiblePrompt == nil)
        #expect(!viewModel.uiState.requiresSettingsForForeground)
    }

    // MARK: lifetime

    @Test func theViewModelDoesNotKeepItselfAlive() {
        let repository = FakeLocationPermissionRepository()
        weak var weakViewModel: LocationPermissionViewModel?
        do {
            let viewModel = LocationPermissionViewModel(repository: repository)
            weakViewModel = viewModel
        }
        #expect(weakViewModel == nil)
        repository.setPermission(Self.always) // A live subscription would crash or leak here.
    }
}
