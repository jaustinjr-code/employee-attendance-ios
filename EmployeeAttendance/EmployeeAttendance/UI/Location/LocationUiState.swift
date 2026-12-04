import Foundation

/// Everything the location displays render: the home pill, the detail screen, and which control the
/// home screen shows. Raw fields plus derived rules, so views never re-derive policy. Mirrors Android's
/// `LocationUiState`.
///
/// The attendance screen's clock status is not here. `AttendanceUiState` owns that rule (F8: a manual
/// clock-out shows, an automatic one does not), so it has exactly one home. This state carries the
/// worksite's record only for the detail screen's last clock-in and clock-out rows.
struct LocationUiState: Equatable {
    /// The worksite being tracked, or nil if none is registered.
    var activeWorkLocation: WorkLocation?
    var proximity: ProximityState = .unknown
    /// Carried for completeness. The display never branches on it: see `TrackingDisplay` (M4).
    var trackingStatus: TrackingStatus = .stopped
    var permission: LocationPermissionState = .notDetermined
    /// The latest fix, from whichever producer is running.
    var latestLocation: LocationSample?
    /// The active worksite's last clock-in and clock-out, for the detail screen.
    var record = LocationAttendance()

    var accessLevel: LocationAccessLevel { permission.accessLevel }

    /// Any location access is granted.
    var isGranted: Bool { permission.isGranted }

    /// Granted at While Using only, so the reduced-experience note shows.
    var isDegraded: Bool { permission.isDegraded }

    /// Granted, but only approximately (coarse): geofence auto clock is unreliable, manual still works.
    var isApproximateOnly: Bool { permission.isGranted && !permission.isPrecise }

    /// F4: location is set up (access granted and a worksite registered), so the pill shows.
    var isSetUp: Bool { isGranted && activeWorkLocation != nil }

    /// W10: the map shows only under Always access and with a worksite.
    var canShowMap: Bool { permission.supportsBackgroundTracking && activeWorkLocation != nil }

    /// Meters from the latest fix to the active worksite's center, or nil without both.
    var distanceMeters: Double? {
        guard let latestLocation, let activeWorkLocation else { return nil }
        return ProximityCalculator.distanceMeters(from: latestLocation.coordinate, to: activeWorkLocation.geofenceTarget())
    }

    /// The producer that runs for this access and worksite. The one place that rule lives is
    /// `LocationProducer.select`; this only asks it.
    var producer: LocationProducer {
        LocationProducer.select(access: accessLevel, hasActiveWorksite: activeWorkLocation != nil)
    }

    /// What the tracking line says. Derived from the producer, not from `trackingStatus`, so it is
    /// right whether or not an iOS 18 session ever confirms `backgroundActive` (M4): an Always user
    /// whose status is `foregroundOnly` still has region monitoring, so they are never shown a
    /// degraded state for it.
    var trackingDisplay: TrackingDisplay {
        switch producer {
        case .none: .off
        case .foreground: .whileAppOpen
        case .background: .on
        }
    }

    enum TrackingDisplay: Equatable {
        /// No permission or no worksite: nothing is tracked.
        case off
        /// While Using: fixes arrive only while the app is open.
        case whileAppOpen
        /// Always: tracked, including in the background.
        case on
    }

    /// The last clock-out for the detail screen: any source, but only when it is newer than the last
    /// clock-in, so a later clock-in hides a stale clock-out (Android `detailClockOutMillis`).
    var detailClockOut: Date? {
        guard let out = record.lastClockOut else { return nil }
        guard let clockIn = record.lastClockIn else { return out }
        return out > clockIn ? out : nil
    }
}
