import CoreLocation
import Foundation
import OSLog

/// Seam over significant-change location monitoring, the background location producer (parity T3, N2).
///
/// Significant-change monitoring is the cheap, coarse service: the system wakes the app for a fix only
/// when the device has moved a significant distance (cell tower changes, roughly 500 m or more). It
/// replaces an all-day `liveUpdates` stream, needs no `CLBackgroundActivitySession` and no
/// `UIBackgroundModes=location`, and can relaunch a terminated app. Arrival and departure still come from
/// `GeofenceRegistrar` (`CLMonitor`); these fixes only keep proximity fresh while the app is alive.
///
/// ### Contract (for fakes)
/// - `start()` begins monitoring, is idempotent, and returns whether monitoring is running (false when the
///   device does not support it). It never requests authorization: it is called only with Always access.
///   It must be called only after the app has reached the foreground (overview section 8).
/// - `stop()` ends monitoring. Safe to call when not running.
/// - `onLocation` is called on the main actor, once per delivered fix, only while running. The
///   implementation holds it strongly, so a handler must capture its owner weakly.
/// - There is no confirmation callback: unlike a background activity session, the service has nothing to
///   confirm beyond authorization, which the controller already checked.
protocol SignificantLocationMonitor: AnyObject {
    var onLocation: (@MainActor (LocationSample) -> Void)? { get set }

    @discardableResult
    func start() -> Bool

    func stop()
}

/// `SignificantLocationMonitor` over `CLLocationManager.startMonitoringSignificantLocationChanges()`.
///
/// There is no `CLLocationUpdate` configuration equivalent to significant-change monitoring: its live
/// configurations (`default`, `automotiveNavigation`, `otherNavigation`, `fitness`, `airborne`) all
/// stream continuously. The manager is created on the main actor and holds its delegate weakly, so this
/// object and the manager form no retain cycle. Releasing this object releases the manager, which ends the
/// service.
final class CoreLocationSignificantMonitor: NSObject, SignificantLocationMonitor, CLLocationManagerDelegate {
    var onLocation: (@MainActor (LocationSample) -> Void)?

    private let manager: CLLocationManager
    private let isAvailable: () -> Bool
    private var isRunning = false
    private let logger = AppLog.logger("SignificantLocationMonitor")

    /// - Parameter isAvailable: whether the device supports the service right now.
    init(isAvailable: @escaping () -> Bool = { CLLocationManager.significantLocationChangeMonitoringAvailable() }) {
        manager = CLLocationManager()
        self.isAvailable = isAvailable
        super.init()
        manager.delegate = self // CLLocationManager keeps this reference weak.
    }

    @discardableResult
    func start() -> Bool {
        guard isAvailable() else {
            logger.warning("significant-change monitoring unavailable")
            return false
        }
        guard !isRunning else { return true }
        manager.startMonitoringSignificantLocationChanges()
        isRunning = true
        logger.debug("significant-change monitoring started")
        return true
    }

    func stop() {
        guard isRunning else { return }
        manager.stopMonitoringSignificantLocationChanges()
        isRunning = false
        logger.debug("significant-change monitoring stopped")
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isRunning, let latest = locations.last else { return }
        onLocation?(LocationSample(latest))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // A transient failure (for example no fix yet) is retried by the system; nothing to do.
        logger.warning("significant-change monitoring error: \(error.localizedDescription, privacy: .public)")
    }
}
