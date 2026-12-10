import Foundation

#if DEBUG
/// Fixtures for `#Preview` only.
extension LocationUiState {
    private static let nineAM = Date(timeIntervalSince1970: 1_716_552_000)

    static let previewWorksite = try! WorkLocation( // Safe: constants that pass validation, preview only.
        id: "preview-office", name: "Downtown Office", address: "123 Market St",
        latitude: 37.7749, longitude: -122.4194, radiusMeters: 150
    )

    private static let nearbyFix = LocationSample(
        latitude: 37.7750, longitude: -122.4195, horizontalAccuracyMeters: 8, timestamp: nineAM
    )

    static let previewAlways = LocationUiState(
        activeWorkLocation: previewWorksite,
        proximity: .inside,
        trackingStatus: .foregroundOnly,
        permission: LocationPermissionState(accessLevel: .always, isPrecise: true),
        latestLocation: nearbyFix,
        record: LocationAttendance(lastClockIn: nineAM)
    )

    static let previewWhenInUse = LocationUiState(
        activeWorkLocation: previewWorksite,
        proximity: .outside,
        trackingStatus: .foregroundOnly,
        permission: LocationPermissionState(accessLevel: .whenInUse, isPrecise: false),
        latestLocation: LocationSample(
            latitude: 37.80, longitude: -122.27, horizontalAccuracyMeters: 1_500, timestamp: nineAM
        ),
        record: LocationAttendance(lastClockIn: nineAM, lastClockOut: nineAM.addingTimeInterval(3600))
    )

    static let previewNoWorksite = LocationUiState(
        permission: LocationPermissionState(accessLevel: .always, isPrecise: true)
    )

    static let previewNotGranted = LocationUiState()
}
#endif
