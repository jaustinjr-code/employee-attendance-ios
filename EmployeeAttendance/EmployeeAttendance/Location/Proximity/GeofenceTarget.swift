import Foundation

/// Why a `GeofenceTarget` (or the geometry of a `WorkLocation`) was rejected.
nonisolated enum GeofenceTargetError: Error, Equatable {
    case blankId
    case latitudeOutOfRange(Double)
    case longitudeOutOfRange(Double)
    case radiusOutOfRange(Double)
}

/// A circular region to watch for enter and exit, expressed purely geometrically. The richer
/// "registered worksite" concept lives in `WorkLocation` and projects down to this (parity G9).
nonisolated struct GeofenceTarget: Sendable, Equatable {
    /// Upper bound on a geofence radius (100 km). Anything larger is a data error, not a fence.
    static let maxRadiusMeters: Double = 100_000

    /// Stable identifier, reused as the region identifier and in proximity events.
    let id: String
    let latitude: Double
    let longitude: Double
    /// A user is "inside" within this distance of the center.
    let radiusMeters: Double

    /// - Throws: `GeofenceTargetError` for a blank id, a coordinate out of range, or a radius that
    ///   is not in `(0, maxRadiusMeters]`. NaN and infinity are rejected by every range check.
    init(id: String, latitude: Double, longitude: Double, radiusMeters: Double) throws {
        try Self.validate(id: id, latitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
    }

    /// Shared with `WorkLocation` so both reject exactly the same geometry.
    static func validate(id: String, latitude: Double, longitude: Double, radiusMeters: Double) throws {
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GeofenceTargetError.blankId
        }
        // `ClosedRange.contains` is false for NaN, so non-finite input falls through to the throw.
        guard (-90.0...90.0).contains(latitude) else {
            throw GeofenceTargetError.latitudeOutOfRange(latitude)
        }
        guard (-180.0...180.0).contains(longitude) else {
            throw GeofenceTargetError.longitudeOutOfRange(longitude)
        }
        guard radiusMeters > 0, radiusMeters <= maxRadiusMeters else {
            throw GeofenceTargetError.radiusOutOfRange(radiusMeters)
        }
    }
}
