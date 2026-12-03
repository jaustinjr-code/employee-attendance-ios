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

    /// Builds the startup policy for this graph. The `AppDelegate` calls `run()` on the result and
    /// keeps it alive for the life of the process.
    func makeAppStartup() -> AppStartup
}

/// The real graph, wiring platform-backed implementations.
final class DefaultAppContainer: AppContainer {
    private let now: () -> Date
    private let makeLocationAuthorizer: () -> any LocationAuthorizer
    private let makeNotificationAuthorizer: () -> any NotificationAuthorizer

    /// - Parameters:
    ///   - secureStore: persistence for every repository. Defaults to `ProtectedFileStore`.
    ///   - now: the clock for timestamps recorded by repositories.
    ///   - makeLocationAuthorizer: builds the location authorization seam, on first use. Defaults to
    ///     Core Location. `UITestAppContainer` passes a fake so UI tests never show a system prompt.
    ///   - makeNotificationAuthorizer: builds the notification authorization seam, on first use.
    init(
        secureStore: any SecureStore = ProtectedFileStore(),
        now: @escaping () -> Date = { Date() },
        makeLocationAuthorizer: @escaping () -> any LocationAuthorizer = { CoreLocationAuthorizer() },
        makeNotificationAuthorizer: @escaping () -> any NotificationAuthorizer = { UserNotificationAuthorizer() }
    ) {
        self.secureStore = secureStore
        self.now = now
        self.makeLocationAuthorizer = makeLocationAuthorizer
        self.makeNotificationAuthorizer = makeNotificationAuthorizer
    }

    let secureStore: any SecureStore

    lazy var attendanceRepository: any AttendanceRepository = DefaultAttendanceRepository(
        store: secureStore,
        now: now
    )

    lazy var workLocationRepository: any WorkLocationRepository = DefaultWorkLocationRepository(
        store: secureStore
    )

    lazy var proximityRepository: ProximityRepository = ProximityRepository(
        store: SecureProximityStateStore(store: secureStore)
    )

    lazy var locationPermissionRepository: any LocationPermissionRepository = DefaultLocationPermissionRepository(
        authorizer: makeLocationAuthorizer(),
        notifications: makeNotificationAuthorizer(),
        store: secureStore
    )

    lazy var foregroundGate: any ForegroundGate = UIApplicationForegroundGate()

    func makeAppStartup() -> AppStartup {
        // Tasks land here as their features are built: the auto clock controller is a launch task
        // (it must observe region events with no scene), the location coordinator is a foreground
        // task (it starts a background session). See overview section 8.
        AppStartup(foregroundGate: foregroundGate, launchTasks: [], foregroundTasks: [])
    }
}
