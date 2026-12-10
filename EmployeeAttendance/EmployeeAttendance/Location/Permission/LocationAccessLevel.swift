import Foundation

/// How far the location grant reaches (parity P1).
nonisolated enum LocationAccessLevel: String, Sendable, Equatable, Codable {
    /// No usable grant: not asked yet, denied, or restricted. The location feature cannot function.
    case none

    /// "While Using the App". Location works in the foreground only, so background proximity is
    /// unreliable and the feature runs degraded. The user should be told about the trade-off.
    case whenInUse

    /// "Always". The ideal state for reliable proximity and auto clock-in.
    case always

    /// Whether any location access at all has been granted.
    var isGranted: Bool { self != .none }

    /// Whether background tracking can run reliably. Only `always` supports it.
    var supportsBackgroundTracking: Bool { self == .always }

    /// Whether access is granted but limited to the foreground, which drives the "reduced
    /// experience" messaging.
    var isDegraded: Bool { self == .whenInUse }
}
