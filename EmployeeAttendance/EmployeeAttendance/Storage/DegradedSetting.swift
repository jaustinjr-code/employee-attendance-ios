import Combine
import Foundation
import OSLog

/// One persisted, observable setting with a default, stored under one `SecureStore` key and degrading
/// like every other store (ADR 0002). `DefaultPrivacySettingsStore` and
/// `DefaultClockNotificationSettingsStore` are thin wrappers over it.
///
/// **Merge rule:** a value the user set while degraded wins (it is newer). Otherwise the stored value is
/// adopted. `clearAll()` restores the default and removes the entry even when degraded (deleting
/// everything leaves nothing to protect), and persistence resumes.
///
/// On disk: `{"schemaVersion": 1, "value": <Value>}`. A stored value that fails to decode (for example an
/// unknown enum raw value) loads as the default.
final class DegradedSetting<Value: Codable & Equatable>: Reseedable {
    private struct Stored: Codable {
        var schemaVersion = 1
        var value: Value
    }

    var publisher: AnyPublisher<Value, Never> { subject.eraseToAnyPublisher() }
    var current: Value { subject.value }

    private let store: any SecureStore
    private let key: String
    private let defaultValue: Value
    private let subject: CurrentValueSubject<Value, Never>
    private let degraded = DegradedPersistence()
    private let logger: Logger
    private var changedWhileDegraded = false

    init(store: any SecureStore, key: String, defaultValue: Value, category: String) {
        self.store = store
        self.key = key
        self.defaultValue = defaultValue
        logger = AppLog.logger(category)
        let stored = degraded.load(Stored.self, forKey: key, from: store, logger: logger)
        subject = CurrentValueSubject(stored?.value ?? defaultValue)
    }

    func set(_ value: Value) {
        if degraded.isDegraded { changedWhileDegraded = true }
        if value != subject.value { subject.send(value) }
        persist()
    }

    func clearAll() {
        store.remove(forKey: key)
        degraded.recover()
        changedWhileDegraded = false
        if subject.value != defaultValue { subject.send(defaultValue) }
    }

    /// Re-reads the store after it was unreadable at construction. Does nothing when not degraded or when
    /// the store is still unreadable. Synchronous end to end.
    func reseed() {
        guard degraded.isDegraded else { return }
        let stored: Stored?
        do {
            stored = try store.load(Stored.self, forKey: key)
        } catch {
            logger.debug("reseed: still unavailable")
            return
        }
        degraded.recover()
        if !changedWhileDegraded, let stored, stored.value != subject.value {
            subject.send(stored.value)
        }
        changedWhileDegraded = false
        persist()
    }

    private func persist() {
        guard degraded.canPersist else { return }
        store.save(Stored(value: subject.value), forKey: key)
    }
}
