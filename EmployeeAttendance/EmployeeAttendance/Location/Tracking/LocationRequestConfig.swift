import CoreLocation
import Foundation

/// Accuracy and power trade-off of a location stream, most accurate first (parity T2).
///
/// `CLLocationUpdate.liveUpdates` has no accuracy dial of its own; the closest lever is its
/// `LiveConfiguration`, which `liveConfiguration` maps to. Only that maps to a real accuracy/power
/// difference. The minimum interval in `LocationRequestConfig` is a client-side filter on delivered
/// fixes: it reduces downstream work but does NOT reduce radio or GPS power, because Core Location keeps
/// producing fixes at its own rate.
nonisolated enum LocationPriority: Sendable, Equatable, CaseIterable {
    /// Navigation-grade fixes. Highest power cost; for acquiring a first fix quickly.
    case highAccuracy
    /// The system default cadence and accuracy.
    case balanced
    /// Same live configuration as `balanced`; differs only by a longer client-side filter interval,
    /// which saves downstream work, not radio power. Core Location exposes no cheaper live
    /// configuration (a significant-change redesign is a carried-forward item).
    case lowPower

    var liveConfiguration: CLLocationUpdate.LiveConfiguration {
        switch self {
        case .highAccuracy: .otherNavigation
        case .balanced, .lowPower: .default
        }
    }
}

nonisolated enum LocationRequestConfigError: Error, Equatable {
    case invalidInterval(Double)
}

/// Configuration for a stream of location updates (parity T2, T3).
///
/// iOS cannot ask the system for a delivery cadence, so `minimumIntervalSeconds` is applied as a
/// client-side filter: a fix that arrives sooner than this after the last delivered one is dropped. It
/// saves no radio power.
nonisolated struct LocationRequestConfig: Sendable, Equatable {
    let priority: LocationPriority
    /// Smallest gap between delivered fixes. Zero delivers everything.
    let minimumIntervalSeconds: TimeInterval

    /// - Throws: `LocationRequestConfigError.invalidInterval` when the interval is negative, NaN, or
    ///   infinite.
    init(priority: LocationPriority, minimumIntervalSeconds: TimeInterval) throws {
        guard minimumIntervalSeconds.isFinite, minimumIntervalSeconds >= 0 else {
            throw LocationRequestConfigError.invalidInterval(minimumIntervalSeconds)
        }
        self.priority = priority
        self.minimumIntervalSeconds = minimumIntervalSeconds
    }

    private init(validated priority: LocationPriority, _ seconds: TimeInterval) {
        self.priority = priority
        self.minimumIntervalSeconds = seconds
    }

    var liveConfiguration: CLLocationUpdate.LiveConfiguration { priority.liveConfiguration }

    /// Periodic and low power, for the display-only background stream (parity T3). Precise arrival and
    /// departure come from region monitoring, so this only keeps a roughly current location.
    static let background = LocationRequestConfig(validated: .lowPower, 120)

    /// Used by `LocationPowerPolicy` for the three proximity cadences.
    static func preset(_ priority: LocationPriority, intervalSeconds: TimeInterval) -> LocationRequestConfig {
        LocationRequestConfig(validated: priority, intervalSeconds)
    }
}

/// Drops fixes that arrive sooner than the configured interval after the last accepted one.
nonisolated struct MinimumIntervalFilter: Sendable {
    let intervalSeconds: TimeInterval
    private var lastAccepted: Date?

    init(intervalSeconds: TimeInterval) {
        self.intervalSeconds = intervalSeconds
    }

    /// Whether `sample` should be delivered. Accepting records it as the new reference. A fix whose
    /// timestamp is not after the last accepted one (clock change, out-of-order delivery) is
    /// measured by absolute distance, so it cannot starve the stream.
    mutating func accept(_ sample: LocationSample) -> Bool {
        guard let lastAccepted else {
            self.lastAccepted = sample.timestamp
            return true
        }
        guard abs(sample.timestamp.timeIntervalSince(lastAccepted)) >= intervalSeconds else { return false }
        self.lastAccepted = sample.timestamp
        return true
    }
}
