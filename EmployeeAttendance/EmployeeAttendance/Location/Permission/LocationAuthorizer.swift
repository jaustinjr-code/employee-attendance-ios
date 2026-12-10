import CoreLocation
import Foundation
import OSLog

/// Seam over the platform's location authorization, so permission policy is testable without a real
/// `CLLocationManager`, which cannot be granted or denied in a unit test.
///
/// Implementations must not request anything on their own: a request happens only when one of the
/// `request` methods is called, and callers call them only from user intent (overview section 8).
protocol LocationAuthorizer: AnyObject {
    /// The authorization as of now.
    var currentState: LocationPermissionState { get }

    /// Called on the main actor whenever the system reports a change (parity P8: iOS pushes). The
    /// implementation holds this strongly, so a handler must capture its owner weakly.
    var onChange: (@MainActor (LocationPermissionState) -> Void)? { get set }

    /// Shows the "While Using" system prompt. Does nothing once the user has decided.
    func requestWhenInUse()

    /// Asks to upgrade to Always. The system shows it at most once per install.
    func requestAlways()
}

/// `LocationAuthorizer` over `CLLocationManager`.
///
/// The manager is created on the main actor (this class is main-actor isolated) and holds its
/// delegate weakly, so this object and the manager form no retain cycle.
final class CoreLocationAuthorizer: NSObject, LocationAuthorizer, CLLocationManagerDelegate {
    var onChange: (@MainActor (LocationPermissionState) -> Void)?

    private let manager: CLLocationManager
    private let logger = AppLog.logger("CoreLocationAuthorizer")

    override init() {
        manager = CLLocationManager()
        super.init()
        manager.delegate = self // CLLocationManager keeps this reference weak.
    }

    var currentState: LocationPermissionState {
        LocationPermissionState(status: manager.authorizationStatus, accuracy: manager.accuracyAuthorization)
    }

    func requestWhenInUse() {
        logger.debug("requestWhenInUseAuthorization")
        manager.requestWhenInUseAuthorization()
    }

    func requestAlways() {
        logger.debug("requestAlwaysAuthorization")
        manager.requestAlwaysAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onChange?(currentState)
    }
}
