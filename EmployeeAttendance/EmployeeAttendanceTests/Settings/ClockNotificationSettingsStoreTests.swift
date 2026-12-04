import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct ClockNotificationSettingsStoreTests {
    private let key = DefaultClockNotificationSettingsStore.storeKey

    private func make(
        store: InMemorySecureStore = InMemorySecureStore(),
        signal: FakeProtectedDataSignal = FakeProtectedDataSignal()
    ) -> (DefaultClockNotificationSettingsStore, InMemorySecureStore, FakeProtectedDataSignal) {
        let settings = DefaultClockNotificationSettingsStore(store: store)
        signal.drive(settings)
        return (settings, store, signal)
    }

    @Test func theDefaultIsNotifyUndo() {
        #expect(make().0.currentPreference == .notifyUndo)
    }

    @Test func aChangePublishesOnceAndPersists() {
        let (settings, store, _) = make()
        var seen: [ClockNotificationPreference] = []
        let cancellable = settings.preference.sink { seen.append($0) }

        settings.setPreference(.confirm)
        settings.setPreference(.confirm)

        #expect(seen == [.notifyUndo, .confirm])
        #expect(make(store: store).0.currentPreference == .confirm)
        cancellable.cancel()
    }

    @Test func clearAllRestoresTheDefaultAndRemovesTheEntry() {
        let (settings, store, _) = make()
        settings.setPreference(.silent)
        settings.clearAll()
        #expect(settings.currentPreference == .notifyUndo)
        #expect(store.rawData(forKey: key) == nil)
    }

    @Test func anUnknownStoredValueLoadsTheDefault() {
        let store = InMemorySecureStore()
        store.setRawData(Data(#"{"schemaVersion":1,"value":"loud"}"#.utf8), forKey: key)
        #expect(make(store: store).0.currentPreference == .notifyUndo)
    }

    private func degraded(storing preference: ClockNotificationPreference) -> (DefaultClockNotificationSettingsStore, InMemorySecureStore, FakeProtectedDataSignal, Data?) {
        let store = InMemorySecureStore()
        DefaultClockNotificationSettingsStore(store: store).setPreference(preference)
        let original = store.rawData(forKey: key)
        store.setUnavailable(true, forKey: key)
        let signal = FakeProtectedDataSignal()
        let settings = DefaultClockNotificationSettingsStore(store: store)
        signal.drive(settings)
        return (settings, store, signal, original)
    }

    @Test func anUnreadableEntryYieldsTheDefaultAndIsNeverOverwritten() {
        let (settings, store, _, original) = degraded(storing: .silent)
        #expect(settings.currentPreference == .notifyUndo)
        settings.setPreference(.notifyUndo)
        #expect(store.rawData(forKey: key) == original)
    }

    @Test func reseedAdoptsTheStoredValueWhenNothingChanged() {
        let (settings, store, signal, _) = degraded(storing: .silent)
        store.setUnavailable(false, forKey: key)
        signal.fire()
        #expect(settings.currentPreference == .silent)
    }

    @Test func reseedKeepsAValueSetWhileDegradedAndWritesIt() {
        let (settings, store, signal, _) = degraded(storing: .silent)
        settings.setPreference(.confirm)
        store.setUnavailable(false, forKey: key)
        signal.fire()
        #expect(settings.currentPreference == .confirm)
        #expect(make(store: store).0.currentPreference == .confirm)
    }

    @Test func clearAllWhileDegradedRemovesTheEntryAndPersistsAgain() {
        let (settings, store, _, _) = degraded(storing: .silent)
        settings.clearAll()
        store.setUnavailable(false, forKey: key)
        #expect(store.rawData(forKey: key) == nil)
        settings.setPreference(.confirm)
        #expect(make(store: store).0.currentPreference == .confirm)
    }
}
