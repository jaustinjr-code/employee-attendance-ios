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
            makeNotificationAuthorizer: { UITestNotificationAuthorizer() },
            makeLocationTracker: { UITestLocationTracker() },
            makeBackgroundSession: { UITestBackgroundLocationSession() },
            makeGeofenceRegistrar: { UITestGeofenceRegistrar() },
            makeProtectedDataSignal: { UITestProtectedDataSignal() },
            makeActivationSignal: { UITestActivationSignal() }
        )
    }

    var attendanceRepository: any AttendanceRepository { base.attendanceRepository }
    var workLocationRepository: any WorkLocationRepository { base.workLocationRepository }
    var proximityRepository: ProximityRepository { base.proximityRepository }
    var locationPermissionRepository: any LocationPermissionRepository { base.locationPermissionRepository }
    var foregroundGate: any ForegroundGate { base.foregroundGate }
    var locationStateRepository: any LocationStateRepository { base.locationStateRepository }
    var locationTracker: any LocationTracker { base.locationTracker }

    func makeAppStartup() -> AppStartup {
        // The same placement as production. Every platform seam underneath is a UI-test fake, so the
        // tasks run the real policy with no CLMonitor, no background session, and no location updates.
        base.makeAppStartup()
    }
}
