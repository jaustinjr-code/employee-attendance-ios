import CoreLocation

/// Seam for feeding proximity decisions, so the coordinator that drives it can be unit-tested
/// without the distance math in `ProximityRepository`. Implemented by `ProximityRepository`.
protocol ProximityUpdater: AnyObject {
    /// Feeds a foreground fix. The implementation computes and commits the transition.
    func onLocation(_ coordinate: CLLocationCoordinate2D, target: GeofenceTarget)

    /// Clears proximity, for example when no target is registered.
    func reset()
}
