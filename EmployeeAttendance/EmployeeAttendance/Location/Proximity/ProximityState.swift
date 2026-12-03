import Foundation

/// Whether the user is currently within the watched `GeofenceTarget` (parity G1).
nonisolated enum ProximityState: String, Sendable, Equatable, Codable {
    /// No fix and no target yet, so proximity is undetermined.
    case unknown
    /// The user is within the target's radius.
    case inside
    /// The user is outside the target's radius.
    case outside
}

/// A transition across a worksite boundary. This is the seam attendance consumes: `arrived` is where
/// auto clock-in fires and `departed` is where auto clock-out fires.
nonisolated enum ProximityEvent: Sendable, Equatable {
    /// The user entered the region for the target.
    case arrived(targetId: String)
    /// The user left the region for the target.
    case departed(targetId: String)

    var targetId: String {
        switch self {
        case let .arrived(targetId), let .departed(targetId):
            targetId
        }
    }
}
