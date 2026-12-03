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
    init(now: @escaping () -> Date = { Date() }, access: UITestAccess = .fromLaunchArguments()) {
        let store = InMemorySecureStore()
        secureStore = store
        base = DefaultAppContainer(
            secureStore: store,
            now: now,
            makeLocationAuthorizer: { UITestLocationAuthorizer(access: access) },
            makeNotificationAuthorizer: { UITestNotificationAuthorizer() }
        )
    }

    var attendanceRepository: any AttendanceRepository { base.attendanceRepository }
    var workLocationRepository: any WorkLocationRepository { base.workLocationRepository }
    var proximityRepository: ProximityRepository { base.proximityRepository }
    var locationPermissionRepository: any LocationPermissionRepository { base.locationPermissionRepository }
    var foregroundGate: any ForegroundGate { base.foregroundGate }

    func makeAppStartup() -> AppStartup {
        // No app-lifetime tasks under UI tests.
        AppStartup(foregroundGate: foregroundGate, launchTasks: [], foregroundTasks: [])
    }
}
