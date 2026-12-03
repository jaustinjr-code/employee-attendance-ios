import Foundation

/// How distances are displayed. Geofencing math is always in meters; this only governs presentation.
nonisolated enum MeasurementSystem: Sendable, Equatable {
    case metric
    case imperial

    /// Regions that use the imperial system for everyday distances. Matches the Android app.
    private static let imperialRegions: Set<String> = ["US", "LR", "MM"]

    /// The system implied by `locale`'s region.
    ///
    /// TODO(#5): once the Imperial / International / System setting exists, resolve the chosen system
    /// from that preference and fall back to this only for "System default".
    static func systemDefault(locale: Locale = .current) -> MeasurementSystem {
        guard let region = locale.region?.identifier else { return .metric }
        return imperialRegions.contains(region) ? .imperial : .metric
    }
}
