import Combine
import Foundation
import OSLog

/// Persisted privacy preferences (parity W6). Holds whether a captured location may be reverse-geocoded
/// to a street address, which is a network lookup the user may want to avoid. App-scoped, so the
/// Settings screen (writer) and the registration flow (reader) agree.
///
/// ### Contract (for fakes)
/// - `reverseGeocodeEnabled` replays the current value. The default is `true`, as on Android.
/// - `setReverseGeocodeEnabled(_:)` publishes only on change, and persists.
/// - `clearAll()` restores every preference to its default (`reverseGeocodeEnabled == true`) and removes
///   the stored entry. Backs "delete all data".
protocol PrivacySettingsStore: AnyObject {
    /// Whether to reverse-geocode a captured location. Replays the current value.
    var reverseGeocodeEnabled: AnyPublisher<Bool, Never> { get }
    var currentReverseGeocodeEnabled: Bool { get }

    func setReverseGeocodeEnabled(_ enabled: Bool)

    /// Restores defaults and deletes the stored entry.
    func clearAll()
}

/// `PrivacySettingsStore` over `SecureStore`.
///
/// **Why `SecureStore` and not `UserDefaults`:** the coding guidelines allow no `UserDefaults`, Android
/// keeps the same preference in encrypted preferences, and `UserDefaults` is a required-reason API
/// (`NSPrivacyAccessedAPICategoryUserDefaults`, CA92.1) that would add a manifest entry. The value is a
/// single boolean, so a one-key JSON file is cheap and costs nothing at launch.
///
/// Degrades like the other repositories (ADR 0002): an unreadable entry at construction yields the
/// default, never overwrites the stored value, and is re-seeded when protected data becomes available.
/// **Merge rule:** a value the user set while degraded wins (it is newer); otherwise the stored value is
/// adopted.
final class DefaultPrivacySettingsStore: PrivacySettingsStore {
    /// On-disk shape. Carries a schema version from day one (ADR 0002).
    private struct Stored: Codable {
        var schemaVersion = 1
        var reverseGeocodeEnabled: Bool
    }

    static let storeKey = "privacy_settings"
    static let defaultReverseGeocodeEnabled = true

    var reverseGeocodeEnabled: AnyPublisher<Bool, Never> { reverseGeocodeSubject.eraseToAnyPublisher() }
    var currentReverseGeocodeEnabled: Bool { reverseGeocodeSubject.value }

    private let store: any SecureStore
    private let reverseGeocodeSubject: CurrentValueSubject<Bool, Never>
    private let degraded: DegradedPersistence
    private let logger = AppLog.logger("PrivacySettingsStore")
    /// True once the user changed the value while degraded, so a re-seed keeps it.
    private var changedWhileDegraded = false

    init(store: any SecureStore, protectedData: any ProtectedDataSignal = UIApplicationProtectedDataSignal()) {
        self.store = store
        degraded = DegradedPersistence(protectedData: protectedData)
        let stored = degraded.load(Stored.self, forKey: Self.storeKey, from: store, logger: logger)
        reverseGeocodeSubject = CurrentValueSubject(stored?.reverseGeocodeEnabled ?? Self.defaultReverseGeocodeEnabled)
        degraded.watchIfDegraded { [weak self] in self?.reseed() }
    }

    func setReverseGeocodeEnabled(_ enabled: Bool) {
        logger.debug("setReverseGeocodeEnabled: \(enabled, privacy: .public)")
        if degraded.isDegraded { changedWhileDegraded = true }
        if enabled != reverseGeocodeSubject.value { reverseGeocodeSubject.send(enabled) }
        persist()
    }

    func clearAll() {
        // Deleting everything is deliberate, so even an unreadable entry is dropped and nothing is left
        // to protect: persistence is re-enabled.
        store.remove(forKey: Self.storeKey)
        degraded.recover()
        changedWhileDegraded = false
        if reverseGeocodeSubject.value != Self.defaultReverseGeocodeEnabled {
            reverseGeocodeSubject.send(Self.defaultReverseGeocodeEnabled)
        }
    }

    /// Re-reads the store after it was unreadable at construction. Does nothing when not degraded or
    /// when the store is still unreadable. Synchronous end to end.
    func reseed() {
        guard degraded.isDegraded else { return }
        let stored: Stored?
        do {
            stored = try store.load(Stored.self, forKey: Self.storeKey)
        } catch {
            logger.debug("reseed: stored privacy settings still unavailable")
            return
        }
        degraded.recover()
        if !changedWhileDegraded, let stored, stored.reverseGeocodeEnabled != reverseGeocodeSubject.value {
            reverseGeocodeSubject.send(stored.reverseGeocodeEnabled)
        }
        changedWhileDegraded = false
        persist()
    }

    private func persist() {
        guard degraded.canPersist else { return }
        store.save(Stored(reverseGeocodeEnabled: reverseGeocodeSubject.value), forKey: Self.storeKey)
    }
}
