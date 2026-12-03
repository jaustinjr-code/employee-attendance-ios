import Foundation

/// Which source supplies location fixes right now. Exactly one producer runs at a time, so there are
/// never two streams draining the battery (parity T1, N2).
nonisolated enum LocationProducer: Sendable, Equatable {
    /// Nothing supplies fixes: no usable grant or no active worksite.
    case none
    /// `LocationTrackingController`'s background session and stream. Runs only under Always with an
    /// active worksite.
    case background
    /// The `ForegroundLocationCollector`, owned by the location view model. Runs only under While
    /// Using with an active worksite.
    case foreground

    /// The single owner of producer selection. `LocationFeatureCoordinator` calls this (through
    /// `LocationTrackingController.sync`) and never compares access levels itself.
    ///
    /// Without an active worksite there is nothing to measure against, so no stream runs.
    static func select(access: LocationAccessLevel, hasActiveWorksite: Bool) -> LocationProducer {
        guard hasActiveWorksite else { return .none }
        switch access {
        case .always: return .background
        case .whenInUse: return .foreground
        case .none: return .none
        }
    }
}
