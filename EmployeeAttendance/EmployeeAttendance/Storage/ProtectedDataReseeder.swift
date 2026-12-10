import Combine
import Foundation

/// Something that re-reads its store after the store was unreadable at construction, and merges.
///
/// `reseed()` must be a synchronous no-op when the object was never degraded or the store is still
/// unreadable. Main-actor isolated (the default).
protocol Reseedable: AnyObject {
    func reseed()
}

/// Reseeds every degraded store, in ONE fixed order, when protected data becomes available (ADR 0002).
///
/// Each store used to subscribe to `ProtectedDataSignal` itself, so the order was whatever order the
/// graph happened to create them. That order matters: proximity can emit `departed` while it reseeds,
/// and the auto clock controller then needs the worksites and the clock preference to already be back.
/// This mediator owns the single subscription and the order. The container builds it with proximity
/// LAST:
///
/// worksites, clock settings, attendance, location permission, privacy settings, proximity.
///
/// Each reseed is synchronous and runs on the main actor, so nothing interleaves between them.
///
/// **Ownership:** the targets are held WEAKLY (the container owns them), and the reseeder is owned by the
/// container. The subscription lives as long as the reseeder.
final class ProtectedDataReseeder {
    private struct Target {
        weak var value: (any Reseedable)?
    }

    private let targets: [Target]
    private var subscription: AnyCancellable?

    /// - Parameters:
    ///   - signal: fires each time protected data becomes available.
    ///   - reseedables: in the order they are reseeded.
    init(signal: any ProtectedDataSignal, reseedables: [any Reseedable]) {
        targets = reseedables.map { Target(value: $0) }
        subscription = signal.protectedDataAvailable.sink { [weak self] in self?.reseedAll() }
    }

    /// Reseeds every target, in order. Called by the signal; also callable directly.
    func reseedAll() {
        for target in targets {
            target.value?.reseed()
        }
    }
}
