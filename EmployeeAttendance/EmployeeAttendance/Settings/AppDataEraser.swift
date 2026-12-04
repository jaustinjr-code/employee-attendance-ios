import Foundation
import OSLog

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
        notifier: any ClockNotifier
    ) {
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
    }
}
