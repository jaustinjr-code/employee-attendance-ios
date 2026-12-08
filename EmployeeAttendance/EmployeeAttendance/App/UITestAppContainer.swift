import Foundation

/// The graph used when the app launches with `-uiTesting` (and in hosted unit tests). It forwards to
/// a `DefaultAppContainer` over an in-memory store, so every run starts empty, nothing touches disk,
/// and the wiring cannot drift from production. Only platform seams differ: location, region,
/// notification, and permission fakes replace their real counterparts here as those features land.
final class UITestAppContainer: AppContainer {
    let secureStore: any SecureStore
    private let base: DefaultAppContainer

    /// - Parameter access: the location authorization the run starts with. Defaults to the
    ///   `-uiTestingAccess` launch argument (`always` when absent).
    /// - Parameters:
    ///   - fix: the one location fix every stream yields, or nil for none (`-uiTestingLocation`).
    ///   - worksites: registered before the app starts, the first active (`-uiTestingWorksite`).
    ///   - attendance: attendance recorded before the app starts (`-uiTestingAttendance`).
    ///   - notifications: whether notifications are authorized (`-uiTestingNotifications denied`).
    init(
        now: @escaping () -> Date = { Date() },
        access: UITestAccess = .fromLaunchArguments(),
        fix: UITestFix? = .fromLaunchArguments(),
        worksites: [WorkLocation] = UITestWorksiteSeed.fromLaunchArguments(),
        attendance: UITestAttendanceSeed? = .fromLaunchArguments(),
        notifications: Bool = UITestLaunchOptions.value(after: "-uiTestingNotifications") != "denied"
    ) {
        let store = InMemorySecureStore()
        secureStore = store
        base = DefaultAppContainer(
            secureStore: store,
            now: now,
            makeLocationAuthorizer: { UITestLocationAuthorizer(access: access) },
            makeNotificationAuthorizer: { UITestNotificationAuthorizer(authorized: notifications) },
            makeLocationTracker: { UITestLocationTracker(fix: fix) },
            makeSignificantLocationMonitor: { UITestSignificantLocationMonitor(fix: fix) },
            makeGeofenceRegistrar: { UITestGeofenceRegistrar() },
            makeProtectedDataSignal: { UITestProtectedDataSignal() },
            makeAddressGeocoder: { UITestAddressGeocoder() },
            makeAddressAutocomplete: { UITestAddressAutocomplete() },
            makeClockNotifier: { UITestClockNotifier() },
            makeCacheCleaner: { UITestCacheCleaner() }
        )
        worksites.forEach(base.workLocationRepository.registerWorkLocation)
        if attendance == .autoClockOut {
            let id = base.workLocationRepository.currentActiveWorkLocation?.id ?? AttendanceLocationID.generalTimeclock
            let clockedIn = now().addingTimeInterval(-3600)
            base.attendanceRepository.recordClockIn(locationId: id, source: .auto, at: clockedIn)
            base.attendanceRepository.recordClockOut(locationId: id, source: .auto, at: clockedIn.addingTimeInterval(1800))
        }
    }

    var attendanceRepository: any AttendanceRepository { base.attendanceRepository }
    var workLocationRepository: any WorkLocationRepository { base.workLocationRepository }
    var proximityRepository: ProximityRepository { base.proximityRepository }
    var locationPermissionRepository: any LocationPermissionRepository { base.locationPermissionRepository }
    var foregroundGate: any ForegroundGate { base.foregroundGate }
    var locationStateRepository: any LocationStateRepository { base.locationStateRepository }
    var locationTracker: any LocationTracker { base.locationTracker }
    var addressGeocoder: any AddressGeocoder { base.addressGeocoder }
    var addressAutocomplete: any AddressAutocomplete { base.addressAutocomplete }
    /// The production store over the in-memory `SecureStore`, so a run starts at the default
    /// (reverse geocoding on) and nothing persists. No platform seam is involved, so there is no fake.
    var privacySettingsStore: any PrivacySettingsStore { base.privacySettingsStore }

    var clockNotificationSettingsStore: any ClockNotificationSettingsStore { base.clockNotificationSettingsStore }
    var clockNotifier: any ClockNotifier { base.clockNotifier }
    var notificationAuthorizer: any NotificationAuthorizer { base.notificationAuthorizer }
    /// The real bundled documents: they are fixed files, so a UI test reads them deterministically.
    var legalDocumentSource: any LegalDocumentSource { base.legalDocumentSource }
    var appDataEraser: any AppDataEraser { base.appDataEraser }

    func installNotificationHandling() {
        // The production delegate over the fake notifier: the real install path runs, but nothing is
        // ever posted and no authorization is requested.
        base.installNotificationHandling()
    }

    func makeForegroundLocationCollector() -> any ForegroundLocationCollector {
        // The production collector over the fake tracker, so the real start and stop policy runs.
        base.makeForegroundLocationCollector()
    }

    func makeAppStartup() -> AppStartup {
        // The same placement as production. Every platform seam underneath is a UI-test fake, so the
        // tasks run the real policy with no CLMonitor, no background session, and no location updates.
        base.makeAppStartup()
    }
}
