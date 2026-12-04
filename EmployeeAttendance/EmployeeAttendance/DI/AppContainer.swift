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
    private let makeBackgroundSession: () -> any BackgroundLocationSession
    private let makeGeofenceRegistrar: () -> any GeofenceRegistrar
    private let makeForegroundGate: () -> any ForegroundGate
    private let makeProtectedDataSignal: () -> any ProtectedDataSignal
    private let makeActivationSignal: () -> any AppActivationSignal
    private let makeAddressGeocoder: () -> any AddressGeocoder
    private let makeAddressAutocomplete: () -> any AddressAutocomplete

    /// - Parameters:
    ///   - secureStore: persistence for every repository. Defaults to `ProtectedFileStore`.
    ///   - now: the clock for timestamps recorded by repositories.
    ///   - makeLocationAuthorizer: builds the location authorization seam, on first use. Defaults to
    ///     Core Location. `UITestAppContainer` passes a fake so UI tests never show a system prompt.
    ///   - makeNotificationAuthorizer: builds the notification authorization seam, on first use.
    ///   - makeLocationTracker: builds the live location source, on first use. Defaults to
    ///     `CLLocationUpdate.liveUpdates`.
    ///   - makeBackgroundSession: builds the background activity session seam, on first use.
    ///   - makeGeofenceRegistrar: builds the OS region seam, on first use. Defaults to `CLMonitor`.
    ///     `UITestAppContainer` passes fakes for all three, so UI tests never open a monitor, start a
    ///     session, or request location updates.
    ///   - makeForegroundGate: builds the foreground gate, on first use. Tests pass a manual gate to
    ///     prove which startup work waits for the foreground.
    ///   - makeProtectedDataSignal: builds the "protected data became available" seam shared by every
    ///     repository that can start degraded. `UITestAppContainer` passes one that never fires.
    ///   - makeActivationSignal: builds the "app became active" seam the location coordinator uses to
    ///     revalidate its background session.
    ///   - makeAddressGeocoder: builds the forward and reverse geocoding seam, on first use. Defaults to
    ///     MapKit and Core Location. `UITestAppContainer` passes a fake, so UI tests never hit the
    ///     network.
    ///   - makeAddressAutocomplete: builds the address autocomplete seam, on first use. Defaults to
    ///     `MKLocalSearchCompleter`.
    init(
        secureStore: any SecureStore = ProtectedFileStore(),
        now: @escaping () -> Date = { Date() },
        makeLocationAuthorizer: @escaping () -> any LocationAuthorizer = { CoreLocationAuthorizer() },
        makeNotificationAuthorizer: @escaping () -> any NotificationAuthorizer = { UserNotificationAuthorizer() },
        makeLocationTracker: @escaping () -> any LocationTracker = { CoreLocationTracker() },
        makeBackgroundSession: @escaping () -> any BackgroundLocationSession = { CoreLocationBackgroundSession() },
        makeGeofenceRegistrar: @escaping () -> any GeofenceRegistrar = { RegionMonitor() },
        makeForegroundGate: @escaping () -> any ForegroundGate = { UIApplicationForegroundGate() },
        makeProtectedDataSignal: @escaping () -> any ProtectedDataSignal = { UIApplicationProtectedDataSignal() },
        makeActivationSignal: @escaping () -> any AppActivationSignal = { UIApplicationActivationSignal() },
        makeAddressGeocoder: @escaping () -> any AddressGeocoder = { PlatformAddressGeocoder() },
        makeAddressAutocomplete: @escaping () -> any AddressAutocomplete = { MapKitAddressAutocomplete() }
    ) {
        self.secureStore = secureStore
        self.now = now
        self.makeLocationAuthorizer = makeLocationAuthorizer
        self.makeNotificationAuthorizer = makeNotificationAuthorizer
        self.makeLocationTracker = makeLocationTracker
        self.makeBackgroundSession = makeBackgroundSession
        self.makeGeofenceRegistrar = makeGeofenceRegistrar
        self.makeForegroundGate = makeForegroundGate
        self.makeProtectedDataSignal = makeProtectedDataSignal
        self.makeActivationSignal = makeActivationSignal
        self.makeAddressGeocoder = makeAddressGeocoder
        self.makeAddressAutocomplete = makeAddressAutocomplete
    }

    let secureStore: any SecureStore

    /// One signal for every repository that can start degraded.
    private lazy var protectedDataSignal: any ProtectedDataSignal = makeProtectedDataSignal()

    lazy var attendanceRepository: any AttendanceRepository = DefaultAttendanceRepository(
        store: secureStore,
        now: now,
        protectedData: protectedDataSignal
    )

    lazy var workLocationRepository: any WorkLocationRepository = DefaultWorkLocationRepository(
        store: secureStore,
        protectedData: protectedDataSignal
    )

    lazy var proximityRepository: ProximityRepository = ProximityRepository(
        store: SecureProximityStateStore(store: secureStore),
        protectedData: protectedDataSignal
    )

    lazy var locationPermissionRepository: any LocationPermissionRepository = DefaultLocationPermissionRepository(
        authorizer: makeLocationAuthorizer(),
        notifications: makeNotificationAuthorizer(),
        store: secureStore,
        protectedData: protectedDataSignal
    )

    lazy var foregroundGate: any ForegroundGate = makeForegroundGate()

    lazy var locationStateRepository: any LocationStateRepository = DefaultLocationStateRepository()

    lazy var locationTracker: any LocationTracker = makeLocationTracker()

    lazy var addressGeocoder: any AddressGeocoder = makeAddressGeocoder()

    lazy var addressAutocomplete: any AddressAutocomplete = makeAddressAutocomplete()

    lazy var privacySettingsStore: any PrivacySettingsStore = DefaultPrivacySettingsStore(
        store: secureStore,
        protectedData: protectedDataSignal
    )

    func makeForegroundLocationCollector() -> any ForegroundLocationCollector {
        DefaultForegroundLocationCollector(
            tracker: locationTracker,
            locationState: locationStateRepository,
            proximity: proximityRepository.proximity
        )
    }

    /// The sole owner of the single monitored region (G8). Private, so no view model can reach it.
    private lazy var geofenceRegistrar: any GeofenceRegistrar = makeGeofenceRegistrar()

    /// Owns the background session and its stream. Reached only through `locationFeatureCoordinator`,
    /// so nothing else can start a second background producer (parity N2).
    private lazy var locationTrackingController = LocationTrackingController(
        session: makeBackgroundSession(),
        tracker: locationTracker,
        locationState: locationStateRepository
    )

    private lazy var geofenceEventRelay = GeofenceEventRelay(
        registrar: geofenceRegistrar,
        proximity: proximityRepository
    )

    private lazy var locationFeatureCoordinator = LocationFeatureCoordinator(
        permissionRepository: locationPermissionRepository,
        workLocationRepository: workLocationRepository,
        trackingController: locationTrackingController,
        registrar: geofenceRegistrar,
        locationState: locationStateRepository,
        proximityUpdater: proximityRepository,
        activation: makeActivationSignal(),
        currentProximity: { [proximityRepository] in proximityRepository.currentProximity },
        currentProximityTargetId: { [proximityRepository] in proximityRepository.currentProximityTargetId }
    )

    func makeAppStartup() -> AppStartup {
        // Launch tasks must observe events that arrive with no scene: the region monitor is reopened
        // and awaited here, or a region event that relaunches the app is lost (overview section 8).
        // Foreground tasks start a background session, so they wait for the first foreground. The
        // auto clock controller joins `launchTasks` when it is built.
        AppStartup(
            foregroundGate: foregroundGate,
            launchTasks: [geofenceEventRelay],
            foregroundTasks: [locationFeatureCoordinator]
        )
    }
}
