import Foundation

/// Application-scoped dependency graph. There is no DI framework: dependencies are wired by hand in
/// `DefaultAppContainer` and the `AppDelegate` owns the one instance. Singletons are lazy, so a
/// screen that never touches a dependency does not pay for it.
///
/// Adding a dependency means editing four places: this protocol, `DefaultAppContainer`,
/// `UITestAppContainer`, and the consuming view model's `make(_:)` factory.
protocol AppContainer: AnyObject {
    var secureStore: any SecureStore { get }
    var attendanceRepository: any AttendanceRepository { get }
    var workLocationRepository: any WorkLocationRepository { get }
    var proximityRepository: ProximityRepository { get }
    var locationPermissionRepository: any LocationPermissionRepository { get }
    var foregroundGate: any ForegroundGate { get }
    var locationStateRepository: any LocationStateRepository { get }
    var locationTracker: any LocationTracker { get }
    var addressGeocoder: any AddressGeocoder { get }
    var addressAutocomplete: any AddressAutocomplete { get }
    var privacySettingsStore: any PrivacySettingsStore { get }
    var clockNotificationSettingsStore: any ClockNotificationSettingsStore { get }
    /// Posts clock notifications. Shared with the worksite switch flow (W2). Authorization is never
    /// requested through it (parity P7: the permission flow owns that).
    var clockNotifier: any ClockNotifier { get }
    /// Read-only use here: Settings asks `isAuthorized()` to explain that "Ask me to confirm" needs
    /// notifications. Requests happen only in the permission flow (parity P7).
    var notificationAuthorizer: any NotificationAuthorizer { get }
    /// Reads the bundled legal documents.
    var legalDocumentSource: any LegalDocumentSource { get }
    /// "Delete all data" (S3). Built over the private registrar, so no view model reaches it.
    var appDataEraser: any AppDataEraser { get }

    /// Installs the notification delegate and registers the notification categories. The `AppDelegate`
    /// calls this before `application(_:didFinishLaunchingWithOptions:)` returns, so an action tap that
    /// relaunches the app is delivered (overview section 8). Requests no authorization.
    func installNotificationHandling()

    /// A new foreground collector over the container's tracker, location state, and proximity. Not a
    /// singleton: `LocationViewModel` owns the one that runs, so exactly one collector exists per
    /// app (parity N2). The producer rule that decides when it may run is `LocationProducer.select`.
    func makeForegroundLocationCollector() -> any ForegroundLocationCollector

    /// Builds the startup policy for this graph. The `AppDelegate` calls `run()` on the result and
    /// keeps it alive for the life of the process.
    func makeAppStartup() -> AppStartup
}

/// The real graph, wiring platform-backed implementations.
final class DefaultAppContainer: AppContainer {
    private let now: () -> Date
    private let makeLocationAuthorizer: () -> any LocationAuthorizer
    private let makeNotificationAuthorizer: () -> any NotificationAuthorizer
    private let makeLocationTracker: () -> any LocationTracker
    private let makeSignificantLocationMonitor: () -> any SignificantLocationMonitor
    private let makeGeofenceRegistrar: () -> any GeofenceRegistrar
    private let makeForegroundGate: () -> any ForegroundGate
    private let makeProtectedDataSignal: () -> any ProtectedDataSignal
    private let makeAddressGeocoder: () -> any AddressGeocoder
    private let makeAddressAutocomplete: () -> any AddressAutocomplete
    private let makeClockNotifier: () -> any ClockNotifier
    private let makeLegalDocumentSource: () -> any LegalDocumentSource
    private let makeCacheCleaner: () -> any CacheCleaner

    /// - Parameters:
    ///   - secureStore: persistence for every repository. Defaults to `ProtectedFileStore`.
    ///   - now: the clock for timestamps recorded by repositories.
    ///   - makeLocationAuthorizer: builds the location authorization seam, on first use. Defaults to
    ///     Core Location. `UITestAppContainer` passes a fake so UI tests never show a system prompt.
    ///   - makeNotificationAuthorizer: builds the notification authorization seam, on first use.
    ///   - makeLocationTracker: builds the live location source, on first use. Defaults to
    ///     `CLLocationUpdate.liveUpdates`.
    ///   - makeSignificantLocationMonitor: builds the significant-change location seam (the background producer), on
    ///     first use. Defaults to `CLLocationManager`.
    ///   - makeGeofenceRegistrar: builds the OS region seam, on first use. Defaults to `CLMonitor`.
    ///     `UITestAppContainer` passes fakes for all three, so UI tests never open a monitor, start
    ///     significant-change monitoring, or request location updates.
    ///   - makeForegroundGate: builds the foreground gate, on first use. Tests pass a manual gate to
    ///     prove which startup work waits for the foreground.
    ///   - makeProtectedDataSignal: builds the "protected data became available" seam shared by every
    ///     repository that can start degraded. `UITestAppContainer` passes one that never fires.
    ///   - makeAddressGeocoder: builds the forward and reverse geocoding seam, on first use. Defaults to
    ///     MapKit and Core Location. `UITestAppContainer` passes a fake, so UI tests never hit the
    ///     network.
    ///   - makeAddressAutocomplete: builds the address autocomplete seam, on first use. Defaults to
    ///     `MKLocalSearchCompleter`.
    ///   - makeClockNotifier: builds the clock notification seam, on first use. Defaults to
    ///     `UNUserNotificationCenter`. `UITestAppContainer` passes a fake that records and never posts.
    ///   - makeLegalDocumentSource: builds the legal text reader, on first use. Defaults to the app bundle.
    ///   - makeCacheCleaner: builds the cache cleaner "delete all data" uses, on first use. Defaults to
    ///     `URLCache.shared` and the Caches directory. `UITestAppContainer` passes a fake, so a UI test
    ///     never wipes the simulator app's real caches.
    init(
        secureStore: any SecureStore = ProtectedFileStore(),
        now: @escaping () -> Date = { Date() },
        makeLocationAuthorizer: @escaping () -> any LocationAuthorizer = { CoreLocationAuthorizer() },
        makeNotificationAuthorizer: @escaping () -> any NotificationAuthorizer = { UserNotificationAuthorizer() },
        makeLocationTracker: @escaping () -> any LocationTracker = { CoreLocationTracker() },
        makeSignificantLocationMonitor: @escaping () -> any SignificantLocationMonitor = { CoreLocationSignificantMonitor() },
        makeGeofenceRegistrar: @escaping () -> any GeofenceRegistrar = { RegionMonitor() },
        makeForegroundGate: @escaping () -> any ForegroundGate = { UIApplicationForegroundGate() },
        makeProtectedDataSignal: @escaping () -> any ProtectedDataSignal = { UIApplicationProtectedDataSignal() },
        makeAddressGeocoder: @escaping () -> any AddressGeocoder = { PlatformAddressGeocoder() },
        makeAddressAutocomplete: @escaping () -> any AddressAutocomplete = { MapKitAddressAutocomplete() },
        makeClockNotifier: @escaping () -> any ClockNotifier = { UserNotificationClockNotifier() },
        makeLegalDocumentSource: @escaping () -> any LegalDocumentSource = { BundleLegalDocumentSource() },
        makeCacheCleaner: @escaping () -> any CacheCleaner = { SystemCacheCleaner() }
    ) {
        self.secureStore = secureStore
        self.now = now
        self.makeLocationAuthorizer = makeLocationAuthorizer
        self.makeNotificationAuthorizer = makeNotificationAuthorizer
        self.makeLocationTracker = makeLocationTracker
        self.makeSignificantLocationMonitor = makeSignificantLocationMonitor
        self.makeGeofenceRegistrar = makeGeofenceRegistrar
        self.makeForegroundGate = makeForegroundGate
        self.makeProtectedDataSignal = makeProtectedDataSignal
        self.makeAddressGeocoder = makeAddressGeocoder
        self.makeAddressAutocomplete = makeAddressAutocomplete
        self.makeClockNotifier = makeClockNotifier
        self.makeLegalDocumentSource = makeLegalDocumentSource
        self.makeCacheCleaner = makeCacheCleaner
    }

    let secureStore: any SecureStore

    /// One signal for every store that can start degraded. Only `protectedDataReseeder` subscribes to it.
    private lazy var protectedDataSignal: any ProtectedDataSignal = makeProtectedDataSignal()

    // The stores that can start degraded are held as their concrete types, so `protectedDataReseeder`
    // can list them as `Reseedable` with the compiler checking it.
    private lazy var defaultAttendanceRepository = DefaultAttendanceRepository(store: secureStore, now: now)
    private lazy var defaultWorkLocationRepository = DefaultWorkLocationRepository(store: secureStore)
    private lazy var defaultLocationPermissionRepository = DefaultLocationPermissionRepository(
        authorizer: makeLocationAuthorizer(),
        notifications: notificationAuthorizer,
        store: secureStore
    )
    private lazy var defaultPrivacySettingsStore = DefaultPrivacySettingsStore(store: secureStore)
    private lazy var defaultClockNotificationSettingsStore = DefaultClockNotificationSettingsStore(store: secureStore)

    lazy var attendanceRepository: any AttendanceRepository = defaultAttendanceRepository

    lazy var workLocationRepository: any WorkLocationRepository = defaultWorkLocationRepository

    lazy var proximityRepository: ProximityRepository = ProximityRepository(
        store: SecureProximityStateStore(store: secureStore)
    )

    lazy var locationPermissionRepository: any LocationPermissionRepository = defaultLocationPermissionRepository

    lazy var legalDocumentSource: any LegalDocumentSource = makeLegalDocumentSource()

    lazy var notificationAuthorizer: any NotificationAuthorizer = makeNotificationAuthorizer()

    /// Reseeds every degraded store, once, in one order, when protected data becomes available (ADR 0002):
    /// worksites, clock settings, attendance, location permission, privacy, then proximity LAST.
    /// Proximity can emit `departed` while it reseeds, and the auto clock controller needs the worksites
    /// and the clock preference back by then. Created in `makeAppStartup()`, so it exists during a
    /// background relaunch with no scene, and kept for the process by the container.
    private lazy var protectedDataReseeder = ProtectedDataReseeder(
        signal: protectedDataSignal,
        reseedables: [
            defaultWorkLocationRepository,
            defaultClockNotificationSettingsStore,
            defaultAttendanceRepository,
            defaultLocationPermissionRepository,
            defaultPrivacySettingsStore,
            proximityRepository,
        ]
    )

    lazy var foregroundGate: any ForegroundGate = makeForegroundGate()

    lazy var locationStateRepository: any LocationStateRepository = DefaultLocationStateRepository()

    lazy var locationTracker: any LocationTracker = makeLocationTracker()

    lazy var addressGeocoder: any AddressGeocoder = makeAddressGeocoder()

    lazy var addressAutocomplete: any AddressAutocomplete = makeAddressAutocomplete()

    lazy var privacySettingsStore: any PrivacySettingsStore = defaultPrivacySettingsStore

    lazy var clockNotificationSettingsStore: any ClockNotificationSettingsStore = defaultClockNotificationSettingsStore

    lazy var clockNotifier: any ClockNotifier = makeClockNotifier()

    func makeForegroundLocationCollector() -> any ForegroundLocationCollector {
        DefaultForegroundLocationCollector(
            tracker: locationTracker,
            locationState: locationStateRepository,
            proximity: proximityRepository.proximity
        )
    }

    /// The sole owner of the single monitored region (G8). Private, so no view model can reach it.
    private lazy var geofenceRegistrar: any GeofenceRegistrar = makeGeofenceRegistrar()

    /// Owns significant-change monitoring, the background producer. Reached only through
    /// `locationFeatureCoordinator`, so nothing else can start a second background producer (parity N2).
    private lazy var locationTrackingController = LocationTrackingController(
        monitor: makeSignificantLocationMonitor(),
        locationState: locationStateRepository
    )

    /// Re-arms significant-change monitoring at launch, so a relaunch the OS makes for a significant-change
    /// fix, with no scene, finds a running monitor (parity A6, N3). The coordinator that does this in the
    /// app waits for the foreground gate, which that relaunch never reaches.
    private lazy var trackingLaunchTask = TrackingLaunchTask(
        trackingController: locationTrackingController,
        permissionRepository: locationPermissionRepository,
        workLocationRepository: workLocationRepository
    )

    private lazy var geofenceEventRelay = GeofenceEventRelay(
        registrar: geofenceRegistrar,
        proximity: proximityRepository
    )

    /// Advanced by `AppDataEraser.eraseAll()`. Shared with the auto clock controller, so a clock
    /// notification queued before "delete all data" is dropped instead of landing after it.
    private lazy var eraseGeneration = EraseGeneration()

    private lazy var attendanceAutoClockController = AttendanceAutoClockController(
        events: proximityRepository.events,
        workLocationRepository: workLocationRepository,
        attendanceRepository: attendanceRepository,
        notifier: clockNotifier,
        settings: clockNotificationSettingsStore,
        now: now,
        eraseGeneration: eraseGeneration
    )

    /// The center holds its delegate weakly, so the container keeps it for the process.
    private lazy var clockNotificationDelegate = ClockNotificationDelegate(
        handler: ClockActionHandler(
            attendanceRepository: attendanceRepository,
            workLocationRepository: workLocationRepository,
            now: now
        )
    )

    lazy var appDataEraser: any AppDataEraser = DefaultAppDataEraser(
        attendance: attendanceRepository,
        workLocations: workLocationRepository,
        proximity: proximityRepository,
        permission: locationPermissionRepository,
        privacySettings: privacySettingsStore,
        clockSettings: clockNotificationSettingsStore,
        locationState: locationStateRepository,
        registrar: geofenceRegistrar,
        notifier: clockNotifier,
        eraseGeneration: eraseGeneration,
        caches: makeCacheCleaner()
    )

    func installNotificationHandling() {
        clockNotificationDelegate.install()
        clockNotifier.registerCategories()
    }

    private lazy var locationFeatureCoordinator = LocationFeatureCoordinator(
        permissionRepository: locationPermissionRepository,
        workLocationRepository: workLocationRepository,
        trackingController: locationTrackingController,
        registrar: geofenceRegistrar,
        locationState: locationStateRepository,
        proximityUpdater: proximityRepository,
        currentProximity: { [proximityRepository] in proximityRepository.currentProximity },
        currentProximityTargetId: { [proximityRepository] in proximityRepository.currentProximityTargetId }
    )

    func makeAppStartup() -> AppStartup {
        // Built here so the reseeder is listening from launch, including a relaunch with no scene.
        _ = protectedDataReseeder
        // Launch tasks must observe events that arrive with no scene: the region monitor is reopened
        // and awaited here, or a region event that relaunches the app is lost (overview section 8).
        // No background session exists any more. The one foreground-gated task is the coordinator's region
        // reconcile, which waits for the first foreground. `TrackingLaunchTask`, the auto clock controller
        // and the region relay are launch tasks: the departure that relaunches the app has no scene, and
        // the relay's event must find a subscriber.
        return AppStartup(
            foregroundGate: foregroundGate,
            launchTasks: [attendanceAutoClockController, geofenceEventRelay, trackingLaunchTask],
            foregroundTasks: [locationFeatureCoordinator]
        )
    }
}
