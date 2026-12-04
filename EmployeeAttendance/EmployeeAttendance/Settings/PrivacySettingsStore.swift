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

/// Defaults for `PrivacySettingsStore`, written in one place. A static member of the protocol itself
/// cannot be read through the protocol metatype, hence this namespace.
nonisolated enum PrivacySettingsDefaults {
    /// As on Android. The concrete store, its `clearAll()`, and the settings UI state all read it.
    static let reverseGeocodeEnabled = true
}

/// `PrivacySettingsStore` over `SecureStore`, key `privacy_settings`.
///
/// **Why `SecureStore` and not `UserDefaults`:** the coding guidelines allow no `UserDefaults`, Android
/// keeps the same preference in encrypted preferences, and `UserDefaults` is a required-reason API
/// (`NSPrivacyAccessedAPICategoryUserDefaults`, CA92.1) that would add a manifest entry. The value is a
/// single boolean, so a one-key JSON file is cheap and costs nothing at launch.
///
/// A `DegradedSetting` (ADR 0002): an unreadable entry yields the default, is never overwritten, and is
/// re-seeded by `ProtectedDataReseeder`. **Merge rule:** a value the user set while degraded wins,
/// otherwise the stored value is adopted.
final class DefaultPrivacySettingsStore: PrivacySettingsStore, Reseedable {
    static let storeKey = "privacy_settings"

    var reverseGeocodeEnabled: AnyPublisher<Bool, Never> { setting.publisher }
    var currentReverseGeocodeEnabled: Bool { setting.current }

    private let setting: DegradedSetting<Bool>
    private let logger = AppLog.logger("PrivacySettingsStore")

    init(store: any SecureStore) {
        setting = DegradedSetting(store: store, key: Self.storeKey, defaultValue: PrivacySettingsDefaults.reverseGeocodeEnabled, category: "PrivacySettingsStore")
    }

    func setReverseGeocodeEnabled(_ enabled: Bool) {
        logger.debug("setReverseGeocodeEnabled: \(enabled, privacy: .public)")
        setting.set(enabled)
    }

    func clearAll() { setting.clearAll() }
    func reseed() { setting.reseed() }
}
