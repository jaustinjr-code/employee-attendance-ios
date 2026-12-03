import CoreLocation
import Foundation

/// A snapshot of the app's location authorization (parity P1, P2, P5).
nonisolated struct LocationPermissionState: Sendable, Equatable {
    var accessLevel: LocationAccessLevel
    /// Whether precise location is granted (`CLAccuracyAuthorization.fullAccuracy`). When false only
    /// approximate location is available, which weakens geofence accuracy (parity P2).
    var isPrecise: Bool
    /// True when the user (or a device policy) has ruled out access: `.denied` or `.restricted`. iOS
    /// silently ignores further authorization requests then, so the only way forward is Settings
    /// (parity P5). False while the user has simply not been asked yet.
    var requiresSettings: Bool

    init(accessLevel: LocationAccessLevel, isPrecise: Bool = false, requiresSettings: Bool = false) {
        self.accessLevel = accessLevel
        self.isPrecise = isPrecise
        self.requiresSettings = requiresSettings
    }

    /// Never asked yet: a system prompt can still be shown.
    static let notDetermined = LocationPermissionState(accessLevel: .none)

    /// The ONE place that maps Core Location authorization into the app's model. Everything else
    /// reads this struct, never `CLAuthorizationStatus`.
    init(status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization) {
        switch status {
        case .authorizedAlways:
            self.init(accessLevel: .always, isPrecise: accuracy == .fullAccuracy)
        case .authorizedWhenInUse:
            self.init(accessLevel: .whenInUse, isPrecise: accuracy == .fullAccuracy)
        case .denied, .restricted:
            self.init(accessLevel: .none, requiresSettings: true)
        case .notDetermined:
            self.init(accessLevel: .none)
        @unknown default:
            // A status this build does not know: treat as no access, and let Settings be the way out.
            self.init(accessLevel: .none, requiresSettings: true)
        }
    }

    var isGranted: Bool { accessLevel.isGranted }
    var supportsBackgroundTracking: Bool { accessLevel.supportsBackgroundTracking }
    var isDegraded: Bool { accessLevel.isDegraded }
    /// Whether a system prompt can still be shown (the user has not been asked).
    var canShowSystemPrompt: Bool { !isGranted && !requiresSettings }
}
