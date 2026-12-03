import CoreLocation

/// Pure geometry for proximity decisions, separated from Core Location session concerns so the
/// rules are trivially unit-testable. Distance math is real on iOS, so tests assert real distances.
nonisolated enum ProximityCalculator {
    /// Extra distance beyond the radius a user must travel before the foreground evaluator flips
    /// from inside to outside (parity G2).
    static let defaultExitBufferMeters: Double = 50

    /// Distance in meters between a fix and a target center, from `CLLocation.distance(from:)`.
    static func distanceMeters(from coordinate: CLLocationCoordinate2D, to target: GeofenceTarget) -> CLLocationDistance {
        let fix = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let center = CLLocation(latitude: target.latitude, longitude: target.longitude)
        return fix.distance(from: center)
    }

    /// Decides the next `ProximityState` with hysteresis, to prevent flapping near the boundary.
    ///
    /// Within `radiusMeters` is inside. Beyond `radiusMeters + exitBufferMeters` is outside. In the
    /// band between, an inside user stays inside and anyone else is outside.
    static func evaluate(
        current: ProximityState,
        distanceMeters: Double,
        radiusMeters: Double,
        exitBufferMeters: Double
    ) -> ProximityState {
        if distanceMeters <= radiusMeters { return .inside }
        if distanceMeters > radiusMeters + exitBufferMeters { return .outside }
        return current == .inside ? .inside : .outside
    }
}
