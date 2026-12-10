import Foundation

/// The preset geofence radii a user can choose when registering a worksite (parity W4). Values are
/// fixed in meters (geofencing is metric internally). The UI renders them in the user's measurement
/// system with `DistanceFormatter`.
nonisolated enum RadiusOption: Double, CaseIterable, Sendable {
    /// Tight radius for a single building or entrance.
    case near = 50
    /// A balanced radius suitable for most sites.
    case `default` = 150
    /// A wide radius for large campuses or lots.
    case distant = 600

    var meters: Double { rawValue }
}
