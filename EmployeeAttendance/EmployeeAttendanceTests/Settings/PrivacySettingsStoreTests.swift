import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct PrivacySettingsStoreTests {
    private func make(
        store: InMemorySecureStore = InMemorySecureStore(),
        signal: FakeProtectedDataSignal = FakeProtectedDataSignal()
    ) -> (DefaultPrivacySettingsStore, InMemorySecureStore, FakeProtectedDataSignal) {
        (DefaultPrivacySettingsStore(store: store, protectedData: signal), store, signal)
    }

    @Test func reverseGeocodingIsOnByDefault() {
        #expect(make().0.currentReverseGeocodeEnabled)
    }

    @Test func aChangePublishesOnceAndPersistsAcrossInstances() {
        let (settings, store, _) = make()
        var seen: [Bool] = []
        let cancellable = settings.reverseGeocodeEnabled.sink { seen.append($0) }

        settings.setReverseGeocodeEnabled(false)
        settings.setReverseGeocodeEnabled(false)

        #expect(seen == [true, false]) // Replay, then one change.
        #expect(settings.currentReverseGeocodeEnabled == false)
        #expect(make(store: store).0.currentReverseGeocodeEnabled == false)
        cancellable.cancel()
    }

    @Test func clearAllRestoresTheDefaultAndRemovesTheEntry() {
        let (settings, store, _) = make()
        settings.setReverseGeocodeEnabled(false)

        settings.clearAll()

        #expect(settings.currentReverseGeocodeEnabled)
        #expect(store.rawData(forKey: DefaultPrivacySettingsStore.storeKey) == nil)
        #expect(make(store: store).0.currentReverseGeocodeEnabled)
    }

    @Test func aCorruptEntryLoadsTheDefault() {
        let store = InMemorySecureStore()
        store.setRawData(Data("not json".utf8), forKey: DefaultPrivacySettingsStore.storeKey)
        #expect(make(store: store).0.currentReverseGeocodeEnabled)
    }

    // MARK: Degraded

    private func makeDegraded(stored: Bool) -> (DefaultPrivacySettingsStore, InMemorySecureStore, FakeProtectedDataSignal, Data?) {
        let store = InMemorySecureStore()
        if !stored {
            let seeding = DefaultPrivacySettingsStore(store: store, protectedData: FakeProtectedDataSignal())
            seeding.setReverseGeocodeEnabled(false)
        }
        let original = store.rawData(forKey: DefaultPrivacySettingsStore.storeKey)
        store.setUnavailable(true, forKey: DefaultPrivacySettingsStore.storeKey)
        let signal = FakeProtectedDataSignal()
        return (DefaultPrivacySettingsStore(store: store, protectedData: signal), store, signal, original)
    }

    @Test func anUnreadableEntryUsesTheDefaultAndIsNeverOverwritten() {
        let (settings, store, _, original) = makeDegraded(stored: false)
        #expect(settings.currentReverseGeocodeEnabled)

        settings.setReverseGeocodeEnabled(true)

        #expect(store.rawData(forKey: DefaultPrivacySettingsStore.storeKey) == original)
    }

    @Test func reseedAdoptsTheStoredValueWhenTheUserChangedNothing() {
        let (settings, store, signal, _) = makeDegraded(stored: false)
        store.setUnavailable(false, forKey: DefaultPrivacySettingsStore.storeKey)

        signal.fire()

        #expect(settings.currentReverseGeocodeEnabled == false)
        #expect(signal.activeSubscriptionCount == 0)
    }

    @Test func reseedKeepsAValueTheUserSetWhileDegradedAndWritesIt() {
        let (settings, store, signal, _) = makeDegraded(stored: false) // Stored: false.
        settings.setReverseGeocodeEnabled(true)
        store.setUnavailable(false, forKey: DefaultPrivacySettingsStore.storeKey)

        signal.fire()

        #expect(settings.currentReverseGeocodeEnabled)
        #expect(make(store: store).0.currentReverseGeocodeEnabled)
    }

    @Test func reseedWhileStillUnreadableChangesNothing() {
        let (settings, _, signal, _) = makeDegraded(stored: false)
        signal.fire()
        #expect(settings.currentReverseGeocodeEnabled)
        #expect(signal.activeSubscriptionCount == 1)
    }

    @Test func clearAllWhileDegradedDropsTheEntryAndPersistsAgain() {
        let (settings, store, signal, _) = makeDegraded(stored: false)
        settings.clearAll()
        #expect(signal.activeSubscriptionCount == 0)
        store.setUnavailable(false, forKey: DefaultPrivacySettingsStore.storeKey)

        settings.setReverseGeocodeEnabled(false)

        #expect(make(store: store).0.currentReverseGeocodeEnabled == false)
    }

    @Test func theStoreDoesNotLeak() {
        weak var weakStore: DefaultPrivacySettingsStore?
        do {
            let (settings, _, _, _) = makeDegraded(stored: false)
            weakStore = settings
        }
        #expect(weakStore == nil)
    }
}
