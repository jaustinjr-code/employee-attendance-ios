import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct DegradedSettingTests {
    private let key = "test_setting"

    private func make(_ store: InMemorySecureStore = InMemorySecureStore()) -> (DegradedSetting<Int>, InMemorySecureStore) {
        (DegradedSetting(store: store, key: key, defaultValue: 7, category: "DegradedSettingTests"), store)
    }

    @Test func startsAtTheDefault() {
        #expect(make().0.current == 7)
    }

    @Test func setPublishesOnceOnChangeAndPersists() {
        let (setting, store) = make()
        var seen: [Int] = []
        let cancellable = setting.publisher.sink { seen.append($0) }

        setting.set(9)
        setting.set(9)

        #expect(seen == [7, 9])
        #expect(make(store).0.current == 9)
        cancellable.cancel()
    }

    @Test func clearAllRestoresTheDefaultAndRemovesTheEntry() {
        let (setting, store) = make()
        setting.set(9)
        setting.clearAll()
        #expect(setting.current == 7)
        #expect(store.rawData(forKey: key) == nil)
    }

    @Test func aValueThatCannotBeDecodedLoadsTheDefault() {
        let store = InMemorySecureStore()
        store.setRawData(Data(#"{"schemaVersion":1,"value":"seven"}"#.utf8), forKey: key)
        #expect(make(store).0.current == 7)
    }

    private func degraded(storing value: Int) -> (DegradedSetting<Int>, InMemorySecureStore, Data?) {
        let store = InMemorySecureStore()
        make(store).0.set(value)
        let original = store.rawData(forKey: key)
        store.setUnavailable(true, forKey: key)
        return (make(store).0, store, original)
    }

    @Test func anUnreadableEntryYieldsTheDefaultAndIsNeverOverwritten() {
        let (setting, store, original) = degraded(storing: 3)
        #expect(setting.current == 7)
        setting.set(7)
        #expect(store.rawData(forKey: key) == original)
    }

    @Test func reseedAdoptsTheStoredValueWhenNothingChanged() {
        let (setting, store, _) = degraded(storing: 3)
        store.setUnavailable(false, forKey: key)
        setting.reseed()
        #expect(setting.current == 3)
    }

    @Test func reseedKeepsAValueSetWhileDegradedAndWritesIt() {
        let (setting, store, _) = degraded(storing: 3)
        setting.set(5)
        store.setUnavailable(false, forKey: key)
        setting.reseed()
        #expect(setting.current == 5)
        #expect(make(store).0.current == 5)
    }

    @Test func reseedWhileStillUnreadableChangesNothingAndStaysDegraded() {
        let (setting, store, original) = degraded(storing: 3)
        setting.reseed()
        #expect(setting.current == 7)
        setting.set(8)
        #expect(store.rawData(forKey: key) == original)
    }

    @Test func reseedWhenHealthyIsANoOp() {
        let (setting, _) = make()
        setting.set(4)
        setting.reseed()
        #expect(setting.current == 4)
    }

    @Test func clearAllWhileDegradedRemovesTheEntryAndPersistsAgain() {
        let (setting, store, _) = degraded(storing: 3)
        setting.clearAll()
        store.setUnavailable(false, forKey: key)
        #expect(store.rawData(forKey: key) == nil)
        setting.set(5)
        #expect(make(store).0.current == 5)
    }
}
