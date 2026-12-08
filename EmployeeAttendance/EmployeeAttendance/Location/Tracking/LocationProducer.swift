import Foundation

/// Which source supplies location fixes right now (parity T1, N2).
///
/// Exactly one producer is SELECTED at a time. The background one (significant-change monitoring) is
/// cheap and coarse, so while a scene is visible the foreground collector ALSO runs under `.background`,
/// to give the on-screen distance and proximity precise fixes. `shouldRunForegroundCollector` is the one
/// rule for that. Outside a visible scene only significant-change runs, so nothing drains the battery.
nonisolated enum LocationProducer: Sendable, Equatable {
    /// Nothing supplies fixes: no usable grant or no active worksite.
    case none
    /// `LocationTrackingController`'s significant-change monitoring. Runs only under Always with an
    /// active worksite.
    case background
    /// The `ForegroundLocationCollector`, owned by the location view model. The only producer under While
    /// Using with an active worksite.
    case foreground

    /// Whether the foreground collector should run, given the producer and whether a scene is visible.
    /// Pure, so the view model only asks. `.foreground` runs it whenever it is asked about (the collector
    /// is stopped with the screen); `.background` runs it only while a scene is active; `.none` never.
    func shouldRunForegroundCollector(sceneIsActive: Bool) -> Bool {
        switch self {
        case .foreground: sceneIsActive
        case .background: sceneIsActive
        case .none: false
        }
    }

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
