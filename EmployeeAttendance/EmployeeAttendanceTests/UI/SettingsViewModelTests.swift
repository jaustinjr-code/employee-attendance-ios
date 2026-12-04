import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct SettingsViewModelTests {
    private struct Rig {
        let viewModel: SettingsViewModel
        let clock: FakeClockNotificationSettingsStore
        let privacy: FakePrivacySettingsStore
        let eraser: FakeAppDataEraser
        let notifications: FakeNotificationAuthorizer
    }

    private func makeRig(
        preference: ClockNotificationPreference = .default,
        reverseGeocode: Bool = true,
        notificationsAuthorized: Bool = true
    ) -> Rig {
        let clock = FakeClockNotificationSettingsStore(preference: preference)
        let privacy = FakePrivacySettingsStore(reverseGeocodeEnabled: reverseGeocode)
        let eraser = FakeAppDataEraser()
        let notifications = FakeNotificationAuthorizer(authorized: notificationsAuthorized)
        return Rig(
            viewModel: SettingsViewModel(
                clockSettings: clock, privacySettings: privacy, eraser: eraser, notifications: notifications
            ),
            clock: clock, privacy: privacy, eraser: eraser, notifications: notifications
        )
    }

    // MARK: S1

    @Test func startsWithTheStoredValues() {
        let rig = makeRig(preference: .confirm, reverseGeocode: false)
        #expect(rig.viewModel.uiState.preference == .confirm)
        #expect(!rig.viewModel.uiState.reverseGeocodeEnabled)
    }

    @Test func theDefaultPreferenceIsNotifyUndo() {
        #expect(makeRig().viewModel.uiState.preference == .notifyUndo)
    }

    @Test func selectingAPreferenceWritesTheStoreAndShowsIt() {
        let rig = makeRig()
        for preference in ClockNotificationPreference.allCases {
            rig.viewModel.onPreferenceSelected(preference)
            #expect(rig.clock.currentPreference == preference)
            #expect(rig.viewModel.uiState.preference == preference)
        }
    }

    @Test func aChangeFromElsewhereIsShown() {
        let rig = makeRig()
        rig.clock.setPreference(.silent)
        #expect(rig.viewModel.uiState.preference == .silent)
    }

    // MARK: notifications note

    @Test func noNoteBeforeTheAuthorizationIsRead() {
        #expect(!makeRig(notificationsAuthorized: false).viewModel.uiState.showsConfirmNeedsNotificationsNote)
    }

    @Test func theNoteShowsWhenNotificationsAreNotAuthorized() async {
        let rig = makeRig(notificationsAuthorized: false)
        rig.viewModel.refreshNotificationAuthorization()
        await settle { rig.viewModel.uiState.showsConfirmNeedsNotificationsNote }
        #expect(rig.viewModel.uiState.showsConfirmNeedsNotificationsNote)
    }

    @Test func noNoteWhenAuthorizedAndItClearsWhenTheUserTurnsThemOn() async {
        let rig = makeRig(notificationsAuthorized: false)
        rig.viewModel.refreshNotificationAuthorization()
        await settle { rig.viewModel.uiState.showsConfirmNeedsNotificationsNote }
        rig.notifications.authorized = true
        rig.viewModel.refreshNotificationAuthorization() // The app became active again.
        await settle { !rig.viewModel.uiState.showsConfirmNeedsNotificationsNote }
        #expect(!rig.viewModel.uiState.showsConfirmNeedsNotificationsNote)
    }

    @Test func readingTheAuthorizationNeverRequestsIt() async {
        let rig = makeRig(notificationsAuthorized: false)
        rig.viewModel.refreshNotificationAuthorization()
        await quiesce()
        #expect(rig.notifications.requestCount == 0)
    }

    // MARK: S2

    @Test func theToggleWritesThePrivacyStore() {
        let rig = makeRig(reverseGeocode: true)
        rig.viewModel.onReverseGeocodeChanged(false)
        #expect(!rig.privacy.currentReverseGeocodeEnabled)
        #expect(!rig.viewModel.uiState.reverseGeocodeEnabled)
        rig.viewModel.onReverseGeocodeChanged(true)
        #expect(rig.privacy.currentReverseGeocodeEnabled)
        #expect(rig.viewModel.uiState.reverseGeocodeEnabled)
    }

    // MARK: S3

    @Test func tappingDeleteOnlyAsksAndErasesNothing() async {
        let rig = makeRig()
        rig.viewModel.onDeleteTapped()
        #expect(rig.viewModel.uiState.isConfirmingDelete)
        await quiesce()
        #expect(rig.eraser.eraseCount == 0)
        #expect(rig.viewModel.uiState.deleteStatus == .idle)
    }

    @Test func cancellingTheConfirmationErasesNothing() async {
        let rig = makeRig()
        rig.viewModel.onDeleteTapped()
        rig.viewModel.onDeleteCancelled()
        #expect(!rig.viewModel.uiState.isConfirmingDelete)
        await quiesce()
        #expect(rig.eraser.eraseCount == 0)
    }

    @Test func confirmingErasesOnceAndShowsTheResult() async {
        let rig = makeRig()
        rig.viewModel.onDeleteTapped()
        rig.viewModel.onDeleteConfirmed()
        #expect(!rig.viewModel.uiState.isConfirmingDelete)
        await settle { rig.viewModel.uiState.deleteStatus == .deleted }
        #expect(rig.viewModel.uiState.deleteStatus == .deleted)
        #expect(rig.eraser.eraseCount == 1)
    }

    @Test func confirmingWithoutBeingAskedDoesNothing() async {
        let rig = makeRig()
        rig.viewModel.onDeleteConfirmed()
        await quiesce()
        #expect(rig.eraser.eraseCount == 0)
        #expect(rig.viewModel.uiState.deleteStatus == .idle)
    }

    @Test func aSecondConfirmationAfterTheFirstDoesNotEraseAgain() async {
        let rig = makeRig()
        rig.viewModel.onDeleteTapped()
        rig.viewModel.onDeleteConfirmed()
        rig.viewModel.onDeleteConfirmed()
        await settle { rig.viewModel.uiState.deleteStatus == .deleted }
        #expect(rig.eraser.eraseCount == 1)
    }

    @Test func theErasedDefaultsShowOnScreenAfterwards() {
        let rig = makeRig(preference: .silent, reverseGeocode: false)
        rig.clock.clearAll()
        rig.privacy.clearAll()
        #expect(rig.viewModel.uiState.preference == .notifyUndo)
        #expect(rig.viewModel.uiState.reverseGeocodeEnabled)
    }

    @Test func releasesViewModelWhenDropped() async {
        weak var weakViewModel: SettingsViewModel?
        do {
            let rig = makeRig()
            weakViewModel = rig.viewModel
            rig.viewModel.onDeleteTapped()
            rig.viewModel.onDeleteConfirmed()
            await settle { rig.viewModel.uiState.deleteStatus == .deleted }
        }
        #expect(weakViewModel == nil)
    }
}
