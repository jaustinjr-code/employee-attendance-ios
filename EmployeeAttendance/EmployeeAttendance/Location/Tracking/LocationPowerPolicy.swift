import Foundation

/// Chooses the foreground stream's configuration so the app spends battery on accuracy and frequency
/// only when they matter (parity T2, N2). The proximity state drives the trade-off:
///
/// - `unknown`: no fix yet. Acquire one quickly and accurately, then adapt.
/// - `inside`: the user is at work. A balanced, moderate cadence confirms presence and catches leaving.
/// - `outside`: the user is away. Poll slowly at low power; arrival is caught by the next check or by
///   the region monitor.
nonisolated enum LocationPowerPolicy {
    static func foregroundConfig(proximity: ProximityState) -> LocationRequestConfig {
        switch proximity {
        case .unknown: .preset(.highAccuracy, intervalSeconds: 5)
        case .inside: .preset(.balanced, intervalSeconds: 30)
        case .outside: .preset(.lowPower, intervalSeconds: 60)
        }
    }
}
