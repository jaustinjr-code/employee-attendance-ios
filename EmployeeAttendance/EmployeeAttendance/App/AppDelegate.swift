import UIKit

/// Owns the app-scoped `AppContainer` and runs `AppStartup`.
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Built in `init` so the SwiftUI `App` can read it before `application(_:didFinishLaunching...)`.
    let container: AppContainer

    private var startup: AppStartup?

    override init() {
        let info = ProcessInfo.processInfo
        // Hosted unit tests also get the in-memory graph, so they never touch the real store.
        let useTestGraph = info.arguments.contains("-uiTesting")
            || info.environment["XCTestConfigurationFilePath"] != nil
        container = useTestGraph ? UITestAppContainer() : DefaultAppContainer()
        super.init()
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Hosted unit tests launch the app. Real startup work would make results depend on simulator
        // state, so it must not run there (overview section 8).
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return true }
        // The notification delegate must be set before this method returns, or an action tap that
        // relaunches a terminated app is not delivered. Neither call requests authorization. Behind
        // the guard above, so hosted unit tests never touch the real notification center.
        container.installNotificationHandling()
        let startup = container.makeAppStartup()
        startup.run()
        self.startup = startup // Lives as long as the process.
        return true
    }
}
