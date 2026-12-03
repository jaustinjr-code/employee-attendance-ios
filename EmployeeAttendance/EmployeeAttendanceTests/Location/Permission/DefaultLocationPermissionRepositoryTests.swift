import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct DefaultLocationPermissionRepositoryTests {
    private let whenInUse = LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)
    private let always = LocationPermissionState(accessLevel: .always, isPrecise: true)
    private let denied = LocationPermissionState(accessLevel: .none, requiresSettings: true)

    private func make(
        _ state: LocationPermissionState = .notDetermined,
        store: InMemorySecureStore = InMemorySecureStore()
    ) -> (repo: DefaultLocationPermissionRepository, authorizer: FakeLocationAuthorizer, notifications: FakeNotificationAuthorizer, store: InMemorySecureStore) {
        let authorizer = FakeLocationAuthorizer(state: state)
        let notifications = FakeNotificationAuthorizer()
        let repo = DefaultLocationPermissionRepository(authorizer: authorizer, notifications: notifications, store: store)
        return (repo, authorizer, notifications, store)
    }

    // MARK: Reading and pushing

    @Test func seedsFromTheCurrentAuthorizationWithoutRequestingAnything() {
        let (repo, authorizer, notifications, _) = make(whenInUse)
        #expect(repo.currentPermission == whenInUse)
        #expect(authorizer.whenInUseRequestCount == 0)
        #expect(authorizer.alwaysRequestCount == 0)
        #expect(notifications.requestCount == 0)
    }

    @Test func refreshAndPushNeverRequest() {
        let (repo, authorizer, notifications, _) = make()
        authorizer.simulateChange(denied)
        authorizer.setSilently(whenInUse)
        repo.refresh()
        #expect(authorizer.whenInUseRequestCount == 0 && authorizer.alwaysRequestCount == 0)
        #expect(notifications.requestCount == 0)
    }

    @Test func refreshPicksUpAChangeMadeInSettings() {
        let (repo, authorizer, _, _) = make(denied)
        authorizer.setSilently(always)
        #expect(repo.currentPermission == denied) // no push yet

        repo.refresh()

        #expect(repo.currentPermission == always)
    }

    @Test func aDelegatePushUpdatesCurrentValueAndPublisher() {
        let (repo, authorizer, _, _) = make()
        var seen: [LocationPermissionState] = []
        let cancellable = repo.permission.sink { seen.append($0) }

        authorizer.simulateChange(whenInUse)
        authorizer.simulateChange(always)

        #expect(repo.currentPermission == always)
        #expect(seen == [.notDetermined, whenInUse, always])
        cancellable.cancel()
    }

    @Test func anUnchangedStateDoesNotRepublish() {
        let (repo, authorizer, _, _) = make(whenInUse)
        var count = 0
        let cancellable = repo.permission.sink { _ in count += 1 }
        repo.refresh()
        authorizer.simulateChange(whenInUse)
        #expect(count == 1) // only the replayed current value
        cancellable.cancel()
    }

    @Test func releasingTheRepositoryDoesNotLeakThroughTheAuthorizer() {
        let authorizer = FakeLocationAuthorizer()
        weak var weakRepo: DefaultLocationPermissionRepository?
        do {
            let repo = DefaultLocationPermissionRepository(
                authorizer: authorizer, notifications: FakeNotificationAuthorizer(), store: InMemorySecureStore()
            )
            weakRepo = repo
        }
        #expect(weakRepo == nil)
        authorizer.simulateChange(always) // handler is a no-op on a released repository
    }

    // MARK: Request routing

    @Test func whenInUseIsRequestedFromNotDetermined() {
        let (repo, authorizer, _, _) = make()
        #expect(repo.requestWhenInUse() == .requested)
        #expect(authorizer.whenInUseRequestCount == 1)
    }

    @Test func whenInUseRoutesToSettingsWhenDeniedWithoutAskingTheSystem() {
        let (repo, authorizer, _, _) = make(denied)
        #expect(repo.requestWhenInUse() == .requiresSettings)
        #expect(authorizer.whenInUseRequestCount == 0)
    }

    @Test func whenInUseIsNotApplicableOnceGranted() {
        let (repo, authorizer, _, _) = make(whenInUse)
        #expect(repo.requestWhenInUse() == .notApplicable)
        #expect(authorizer.whenInUseRequestCount == 0)
    }

    @Test func alwaysIsRequestedOnceFromWhenInUseThenRoutesToSettings() {
        let (repo, authorizer, _, _) = make(whenInUse)

        #expect(repo.requestAlways() == .requested)
        #expect(repo.requestAlways() == .requiresSettings)
        #expect(repo.requestAlways() == .requiresSettings)

        #expect(authorizer.alwaysRequestCount == 1)
        #expect(repo.currentPromptState.hasRequestedAlways)
    }

    @Test func alwaysOnlyActsFromWhenInUse() {
        for state in [LocationPermissionState.notDetermined, denied, always] {
            let (repo, authorizer, _, _) = make(state)
            #expect(repo.requestAlways() == .notApplicable)
            #expect(authorizer.alwaysRequestCount == 0)
            #expect(!repo.currentPromptState.hasRequestedAlways) // the one ask is not spent
        }
    }

    @Test func requestAlwaysOnlyOnceSurvivesRelaunch() {
        let store = InMemorySecureStore()
        _ = make(whenInUse, store: store).repo.requestAlways()

        let (relaunched, authorizer, _, _) = make(whenInUse, store: store)

        #expect(relaunched.requestAlways() == .requiresSettings)
        #expect(authorizer.alwaysRequestCount == 0)
    }

    @Test func notificationAuthorizationGoesThroughTheSeam() async {
        let (repo, _, notifications, _) = make()
        #expect(await repo.requestNotificationAuthorization())
        #expect(notifications.requestCount == 1)
    }

    @Test func aDeniedNotificationRequestReportsFalse() async {
        let (repo, _, notifications, _) = make()
        notifications.grantsOnRequest = false
        #expect(await repo.requestNotificationAuthorization() == false)
    }

    // MARK: Persistence

    @Test func dismissalsSurviveRelaunch() {
        let store = InMemorySecureStore()
        let first = make(store: store).repo
        first.dismissPrompt(.enableForeground)
        first.dismissPrompt(.upgradeToAlways)

        let relaunched = make(store: store).repo

        #expect(relaunched.currentPromptState.dismissedPrompts == [.enableForeground, .upgradeToAlways])
    }

    @Test func clearDismissedPromptsForgetsThemAndPersists() {
        let store = InMemorySecureStore()
        let repo = make(store: store).repo
        repo.dismissPrompt(.enableForeground)

        repo.clearDismissedPrompts()

        #expect(repo.currentPromptState.dismissedPrompts.isEmpty)
        #expect(make(store: store).repo.currentPromptState.dismissedPrompts.isEmpty)
    }

    @Test func enableForegroundRequiresSettingsExactlyWhileDeniedOrRestricted() {
        let (repo, authorizer, _, _) = make()
        #expect(!repo.requiresSettings(for: .enableForeground))
        authorizer.simulateChange(denied)
        #expect(repo.requiresSettings(for: .enableForeground))
        authorizer.simulateChange(whenInUse)
        #expect(!repo.requiresSettings(for: .enableForeground))
    }

    @Test func upgradeRequiresSettingsOnlyAfterTheOneAskWhileStillWhenInUse() {
        let (repo, authorizer, _, store) = make(whenInUse)
        #expect(!repo.requiresSettings(for: .upgradeToAlways))
        repo.requestAlways()
        #expect(repo.requiresSettings(for: .upgradeToAlways))
        #expect(make(whenInUse, store: store).repo.requiresSettings(for: .upgradeToAlways)) // survives relaunch
        authorizer.simulateChange(always)
        #expect(!repo.requiresSettings(for: .upgradeToAlways))
    }

    @Test func anOldBlobContainingTheRemovedDenialFieldStillLoads() throws {
        let store = InMemorySecureStore()
        let old = #"{"schemaVersion":1,"dismissedPrompts":["enableForeground"],"foregroundPermanentlyDenied":true,"hasRequestedAlways":true}"#
        store.setRawData(Data(old.utf8), forKey: DefaultLocationPermissionRepository.storeKey)

        let repo = make(whenInUse, store: store).repo

        #expect(repo.currentPromptState == LocationPermissionPromptState(dismissedPrompts: [.enableForeground], hasRequestedAlways: true))
    }

    @Test func clearAllResetsDismissalsButKeepsTheAlwaysFact() {
        let store = InMemorySecureStore()
        let (repo, authorizer, _, _) = make(whenInUse, store: store)
        repo.dismissPrompt(.upgradeToAlways)
        repo.requestAlways()

        repo.clearAll()

        #expect(repo.currentPromptState == LocationPermissionPromptState(hasRequestedAlways: true))
        #expect(repo.requestAlways() == .requiresSettings)
        #expect(authorizer.alwaysRequestCount == 1)
        #expect(make(whenInUse, store: store).repo.currentPromptState == LocationPermissionPromptState(hasRequestedAlways: true))
    }

    // MARK: Unavailable store

    @Test func anUnavailableStoreDegradesToMemoryAndIsNeverOverwritten() throws {
        let store = InMemorySecureStore()
        let seed = make(whenInUse, store: store).repo
        seed.dismissPrompt(.enableForeground)
        seed.requestAlways()
        let original = try #require(store.rawData(forKey: DefaultLocationPermissionRepository.storeKey))

        store.setUnavailable(true, forKey: DefaultLocationPermissionRepository.storeKey)
        let (degraded, authorizer, _, _) = make(whenInUse, store: store)
        #expect(degraded.currentPromptState == LocationPermissionPromptState()) // seeded empty, no crash
        degraded.dismissPrompt(.upgradeToAlways)
        authorizer.simulateChange(denied)

        #expect(degraded.currentPromptState.dismissedPrompts == [.upgradeToAlways]) // works in memory
        #expect(degraded.requiresSettings(for: .enableForeground))
        #expect(store.rawData(forKey: DefaultLocationPermissionRepository.storeKey) == original) // real data survives
    }

    @Test func aCorruptStoreSeedsEmptyAndIsReplacedOnTheNextWrite() {
        let store = InMemorySecureStore()
        store.setRawData(Data("not json".utf8), forKey: DefaultLocationPermissionRepository.storeKey)
        let repo = make(store: store).repo
        #expect(repo.currentPromptState == LocationPermissionPromptState())

        repo.dismissPrompt(.enableForeground)

        #expect(make(store: store).repo.currentPromptState.dismissedPrompts == [.enableForeground])
    }

    // MARK: Re-seed after an unreadable store

    private func makeDegraded() throws -> (repo: DefaultLocationPermissionRepository, store: InMemorySecureStore, signal: FakeProtectedDataSignal) {
        let store = InMemorySecureStore()
        let seed = make(whenInUse, store: store).repo
        seed.dismissPrompt(.enableForeground)
        seed.requestAlways()
        store.setUnavailable(true, forKey: DefaultLocationPermissionRepository.storeKey)
        let signal = FakeProtectedDataSignal()
        let repo = DefaultLocationPermissionRepository(
            authorizer: FakeLocationAuthorizer(state: whenInUse),
            notifications: FakeNotificationAuthorizer(),
            store: store,
            protectedData: signal
        )
        return (repo, store, signal)
    }

    @Test func reseedMergesDismissalsAndHasRequestedAlways() throws {
        let (degraded, store, signal) = try makeDegraded()
        degraded.dismissPrompt(.upgradeToAlways)
        #expect(degraded.currentPromptState.hasRequestedAlways == false) // not known while degraded

        store.setUnavailable(false, forKey: DefaultLocationPermissionRepository.storeKey)
        signal.fire()

        #expect(degraded.currentPromptState.dismissedPrompts == [.enableForeground, .upgradeToAlways])
        #expect(degraded.currentPromptState.hasRequestedAlways) // the stored fact is back
        #expect(degraded.requestAlways() == .requiresSettings)
        let reloaded = make(whenInUse, store: store).repo
        #expect(reloaded.currentPromptState == degraded.currentPromptState) // written back
    }

    @Test func reseedWhileStillUnreadableChangesNothing() throws {
        let (degraded, _, signal) = try makeDegraded()
        degraded.dismissPrompt(.upgradeToAlways)

        signal.fire()

        #expect(degraded.currentPromptState.dismissedPrompts == [.upgradeToAlways])
    }

    @Test func clearAllWhileDegradedKeepsTheStoredEntryBecauseItHoldsAnOSFact() throws {
        let (degraded, store, _) = try makeDegraded()
        degraded.clearAll()
        store.setUnavailable(false, forKey: DefaultLocationPermissionRepository.storeKey)

        #expect(make(whenInUse, store: store).repo.currentPromptState.hasRequestedAlways)
    }

    // MARK: requiresSettings rule

    @Test(arguments: [
        (LocationPermissionPrompt.enableForeground, LocationPermissionState.notDetermined, false, false),
        (.enableForeground, LocationPermissionState(accessLevel: .none, requiresSettings: true), false, true),
        (.enableForeground, LocationPermissionState(accessLevel: .whenInUse), false, false),
        (.enableForeground, LocationPermissionState(accessLevel: .always), true, false),
        (.upgradeToAlways, LocationPermissionState(accessLevel: .whenInUse), false, false),
        (.upgradeToAlways, LocationPermissionState(accessLevel: .whenInUse), true, true),
        (.upgradeToAlways, LocationPermissionState(accessLevel: .always), true, false),
        (.upgradeToAlways, LocationPermissionState(accessLevel: .none, requiresSettings: true), true, false),
    ])
    func theSettingsOnlyRuleIsOwnedByOneFunction(
        prompt: LocationPermissionPrompt,
        permission: LocationPermissionState,
        hasRequestedAlways: Bool,
        expected: Bool
    ) {
        let promptState = LocationPermissionPromptState(hasRequestedAlways: hasRequestedAlways)
        #expect(LocationPermissionPrompt.requiresSettings(for: prompt, permission: permission, promptState: promptState) == expected)
        // The test fake uses the same function, so it cannot drift from the real repository.
        let fake = FakeLocationPermissionRepository(permission: permission, promptState: promptState)
        #expect(fake.requiresSettings(for: prompt) == expected)
    }

    @Test func requestWhenInUseGoesThroughTheSameRuleAsTheDialogs() {
        let (repo, authorizer, _, _) = make(denied)
        #expect(repo.requestWhenInUse() == .requiresSettings)
        #expect(authorizer.whenInUseRequestCount == 0)
        #expect(repo.requiresSettings(for: .enableForeground)) // the same answer the dialogs use
    }
}
