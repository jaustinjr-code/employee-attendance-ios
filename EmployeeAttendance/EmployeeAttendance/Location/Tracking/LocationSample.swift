import CoreLocation
import Foundation

/// A single, UI-agnostic location fix, decoupled from `CLLocation` so the tracking layer and its
/// consumers are testable without Core Location objects (parity T1).
nonisolated struct LocationSample: Sendable, Equatable {
    let latitude: Double
    let longitude: Double
    /// Estimated horizontal accuracy (68% radius) in meters; smaller is better. A fix with no valid
    /// accuracy (Core Location reports a negative value) is stored as `.greatestFiniteMagnitude`, the
    /// worst case, so a consumer that gates on accuracy never trusts it (parity T6).
    let horizontalAccuracyMeters: Double
    /// Wall-clock time of the fix.
    let timestamp: Date

    /// - Parameter horizontalAccuracyMeters: a negative or NaN value means "no valid accuracy" and is
    ///   normalized to `.greatestFiniteMagnitude`.
    init(latitude: Double, longitude: Double, horizontalAccuracyMeters: Double, timestamp: Date) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracyMeters = Self.normalizedAccuracy(horizontalAccuracyMeters)
        self.timestamp = timestamp
    }

    init(_ location: CLLocation) {
        self.init(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracyMeters: location.horizontalAccuracy,
            timestamp: location.timestamp
        )
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static func normalizedAccuracy(_ accuracy: Double) -> Double {
        accuracy >= 0 ? accuracy : .greatestFiniteMagnitude // false for negative and for NaN
    }
}
