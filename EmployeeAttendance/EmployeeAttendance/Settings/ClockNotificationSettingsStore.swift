import Combine
import Foundation
import OSLog

/// Persisted, observable `ClockNotificationPreference` (parity A4, S1). App-scoped, so Settings (writer)
/// and `AttendanceAutoClockController` (reader) share one source of truth that survives process death.
///
/// ### Contract (for fakes)
/// - `preference` replays the current value. The default is `ClockNotificationPreference.default`.
/// - `setPreference(_:)` publishes only on change, and persists.
/// - `clearAll()` restores the default and removes the stored entry. Backs "delete all data".
/// - The controller reads `currentPreference` on EVERY event, so a change applies to the next event with
///   no restart.
protocol ClockNotificationSettingsStore: AnyObject {
    var preference: AnyPublisher<ClockNotificationPreference, Never> { get }
    var currentPreference: ClockNotificationPreference { get }

    func setPreference(_ preference: ClockNotificationPreference)

    /// Restores the default and deletes the stored entry.
    func clearAll()
}

/// `ClockNotificationSettingsStore` over `SecureStore`, key `clock_notification_settings`.
///
/// A launch task reads this during a background relaunch, possibly while the device is still locked, so it
/// is a `DegradedSetting` (ADR 0002): an unreadable entry yields the default, is never written over, and
/// is re-seeded by `ProtectedDataReseeder`. **Merge rule:** a value the user set while degraded wins,
/// otherwise the stored value is adopted. Reseed it BEFORE proximity, so a recovered departure is handled
/// with the stored preference.
final class DefaultClockNotificationSettingsStore: ClockNotificationSettingsStore, Reseedable {
    static let storeKey = "clock_notification_settings"

    var preference: AnyPublisher<ClockNotificationPreference, Never> { setting.publisher }
    var currentPreference: ClockNotificationPreference { setting.current }

    private let setting: DegradedSetting<ClockNotificationPreference>

    init(store: any SecureStore) {
        setting = DegradedSetting(store: store, key: Self.storeKey, defaultValue: .default, category: "ClockNotificationSettingsStore")
    }

    func setPreference(_ preference: ClockNotificationPreference) { setting.set(preference) }
    func clearAll() { setting.clearAll() }
    func reseed() { setting.reseed() }
}
