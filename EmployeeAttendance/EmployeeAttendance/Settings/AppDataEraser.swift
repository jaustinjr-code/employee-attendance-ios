import Foundation
import OSLog

/// A counter that `eraseAll()` advances. Work queued before an erase captures the value, and checks it
/// again before writing, so a clock notification queued before "delete all data" is dropped instead of
/// landing afterwards. One instance is shared by the eraser and the work that must respect it.
final class EraseGeneration {
    private(set) var current = 0

    init() {}

    func advance() { current += 1 }
}

/// Seam over the on-disk and in-memory caches that can hold data derived from the user's use of the app
/// (map tiles and geocoding responses fetched over HTTP).
///
/// ### Contract (for fakes)
/// `clearAll()` empties `URLCache.shared` and the app's Caches directory. It never throws, and is safe when
/// there is nothing to remove.
protocol CacheCleaner: AnyObject {
    func clearAll()
}

/// `CacheCleaner` over `URLCache.shared` and `FileManager`'s Caches directory.
final class SystemCacheCleaner: CacheCleaner {
    private let urlCache: URLCache
    private let cachesDirectory: URL?
    private let logger = AppLog.logger("CacheCleaner")

    /// - Parameters:
    ///   - urlCache: the cache to empty.
    ///   - cachesDirectory: the directory whose contents are removed. Defaults to the app's Caches directory.
    init(
        urlCache: URLCache = .shared,
        cachesDirectory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    ) {
        self.urlCache = urlCache
        self.cachesDirectory = cachesDirectory
    }

    func clearAll() {
        urlCache.removeAllCachedResponses()
        let fileManager = FileManager.default
        guard let caches = cachesDirectory else { return }
        let contents = (try? fileManager.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)) ?? []
        for item in contents {
            do {
                try fileManager.removeItem(at: item)
            } catch {
                logger.warning("could not remove a cache entry: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

/// "Delete all data" (parity S3): clears every store, the monitored region, and the clock notifications.
///
/// ### Contract (for fakes)
/// `eraseAll()` leaves no worksite, attendance event, proximity state, latest fix, dismissed permission
/// prompt, privacy or clock preference, monitored region, or pending or delivered clock notification. It
/// works while a store is degraded (an unreadable entry is removed), and it keeps
/// `hasRequestedAlways`, an operating-system fact. It is idempotent and never throws.
protocol AppDataEraser: AnyObject {
    func eraseAll() async
}

/// `AppDataEraser` over every repository and seam that holds user data. Everything arrives through init,
/// so the container builds it with the private registrar.
///
/// Order: the region and the notifications first (so nothing new arrives for data about to vanish), then
/// proximity before attendance (clearing proximity emits no event, so nothing is clocked on the way out),
/// then the rest. Each store's own `clearAll()` owns its degraded-state rule.
final class DefaultAppDataEraser: AppDataEraser {
    private let attendance: any AttendanceRepository
    private let workLocations: any WorkLocationRepository
    private let proximity: ProximityRepository
    private let permission: any LocationPermissionRepository
    private let privacySettings: any PrivacySettingsStore
    private let clockSettings: any ClockNotificationSettingsStore
    private let locationState: any LocationStateRepository
    private let registrar: any GeofenceRegistrar
    private let notifier: any ClockNotifier
    private let eraseGeneration: EraseGeneration
    private let caches: any CacheCleaner
    private let logger = AppLog.logger("AppDataEraser")

    init(
        attendance: any AttendanceRepository,
        workLocations: any WorkLocationRepository,
        proximity: ProximityRepository,
        permission: any LocationPermissionRepository,
        privacySettings: any PrivacySettingsStore,
        clockSettings: any ClockNotificationSettingsStore,
        locationState: any LocationStateRepository,
        registrar: any GeofenceRegistrar,
        notifier: any ClockNotifier,
        eraseGeneration: EraseGeneration,
        caches: any CacheCleaner
    ) {
        self.caches = caches
        self.eraseGeneration = eraseGeneration
        self.attendance = attendance
        self.workLocations = workLocations
        self.proximity = proximity
        self.permission = permission
        self.privacySettings = privacySettings
        self.clockSettings = clockSettings
        self.locationState = locationState
        self.registrar = registrar
        self.notifier = notifier
    }

    func eraseAll() async {
        logger.debug("eraseAll")
        eraseGeneration.advance() // Before anything suspends: queued posts now see a stale generation.
        await registrar.clear()
        await notifier.removeAll()
        // The stores clear synchronously, with no suspension between them.
        proximity.clearAll()
        attendance.clearAll()
        workLocations.clearAll()
        permission.clearAll()
        privacySettings.clearAll()
        clockSettings.clearAll()
        locationState.clearAll()
        caches.clearAll()
    }
}
