import SwiftUI

@main
struct EmployeeAttendanceApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView(container: appDelegate.container)
        }
    }
}
