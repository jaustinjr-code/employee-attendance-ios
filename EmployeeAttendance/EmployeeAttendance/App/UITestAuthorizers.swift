import Foundation

/// The authorization a UI test launches with, read from `-uiTestingAccess <value>`.
enum UITestAccess: String {
    case none
    case whenInUse
    case always
    /// Denied in Settings: requests are ignored and only Settings can change it (parity P5).
    case denied

    /// The launch argument `-uiTestingAccess <value>`, or `always` when absent so tests that are not
    /// about permission never meet a rationale dialog.
    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> UITestAccess {
        UITestLaunchOptions.value(after: "-uiTestingAccess", in: arguments).flatMap(UITestAccess.init(rawValue:)) ?? .always
    }

    var state: LocationPermissionState {
        switch self {
        case .none: .notDetermined
        case .whenInUse: LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)
        case .always: LocationPermissionState(accessLevel: .always, isPrecise: true)
        case .denied: LocationPermissionState(accessLevel: .none, requiresSettings: true)
        }
    }
}

/// A `LocationAuthorizer` for UI tests: no system prompt ever appears, and a request is answered
/// deterministically and synchronously the way a user who taps Allow would (none to While Using,
/// While Using to Always). A denied state ignores requests, as iOS does.
final class UITestLocationAuthorizer: LocationAuthorizer {
    var onChange: (@MainActor (LocationPermissionState) -> Void)?
    private(set) var currentState: LocationPermissionState

    init(access: UITestAccess) {
        currentState = access.state
    }

    func requestWhenInUse() {
        guard currentState.canShowSystemPrompt else { return }
        set(LocationPermissionState(accessLevel: .whenInUse, isPrecise: true))
    }

    func requestAlways() {
        guard currentState.isDegraded else { return }
        set(LocationPermissionState(accessLevel: .always, isPrecise: true))
    }

    private func set(_ state: LocationPermissionState) {
        currentState = state
        onChange?(state)
    }
}

/// A `NotificationAuthorizer` for UI tests that grants without showing the system prompt.
final class UITestNotificationAuthorizer: NotificationAuthorizer {
    private let authorized: Bool

    /// - Parameter authorized: whether notifications are allowed. `-uiTestingNotifications denied` makes
    ///   it false, so the Settings note for "Ask me to confirm" can be tested.
    init(authorized: Bool = true) {
        self.authorized = authorized
    }

    func requestAuthorization() async -> Bool { authorized }

    func isAuthorized() async -> Bool { authorized }
}
