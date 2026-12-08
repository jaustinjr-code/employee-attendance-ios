import Combine
import Foundation
import OSLog

/// What the tracking pipeline is doing right now (parity T5).
nonisolated enum TrackingStatus: Sendable, Equatable {
    /// Not tracking: no usable permission, no active worksite, or tracking was stopped.
    case stopped
    /// Tracking only while the app is in the foreground: the grant is While Using, or the device cannot
    /// run significant-change monitoring.
    case foregroundOnly
    /// Significant-change monitoring is running (Always access and an active worksite). Set by
    /// `LocationTrackingController` when the monitor reports it started. This is coarse, periodic
    /// tracking, not a continuous stream: arrival and departure come from region monitoring.
    case backgroundActive
}

/// App-scoped hand-off between the producers of location data (significant-change monitoring and the
/// foreground collector) and its consumers (proximity, UI). Under Always both run while a scene is
/// active, deliberately: significant-change costs almost nothing, and the collector gives precise fixes
/// for the screen. Outside a visible scene only significant-change runs.
///
/// Main-actor isolated. Both methods are synchronous, so a publish never interleaves with another.
protocol LocationStateRepository: AnyObject {
    /// The most recent fix, or `nil` before the first. Replays the current value.
    var latestLocation: AnyPublisher<LocationSample?, Never> { get }
    var currentLatestLocation: LocationSample? { get }

    /// Current tracking mode. Replays the current value.
    var trackingStatus: AnyPublisher<TrackingStatus, Never> { get }
    var currentTrackingStatus: TrackingStatus { get }

    /// Called by a producer for each fix.
    func publishLocation(_ sample: LocationSample)

    /// Called by `LocationTrackingController`. Publishes only on change.
    func updateStatus(_ status: TrackingStatus)

    /// Forgets the latest fix (personal location data). Leaves the tracking status alone: the controller
    /// owns it. Backs "delete all data".
    func clearAll()
}

final class DefaultLocationStateRepository: LocationStateRepository {
    var latestLocation: AnyPublisher<LocationSample?, Never> { locationSubject.eraseToAnyPublisher() }
    var currentLatestLocation: LocationSample? { locationSubject.value }
    var trackingStatus: AnyPublisher<TrackingStatus, Never> { statusSubject.eraseToAnyPublisher() }
    var currentTrackingStatus: TrackingStatus { statusSubject.value }

    private let locationSubject = CurrentValueSubject<LocationSample?, Never>(nil)
    private let statusSubject = CurrentValueSubject<TrackingStatus, Never>(.stopped)
    private let logger = AppLog.logger("LocationStateRepository")

    init() {}

    func publishLocation(_ sample: LocationSample) {
        locationSubject.send(sample)
    }

    func clearAll() {
        guard locationSubject.value != nil else { return }
        locationSubject.send(nil)
    }

    func updateStatus(_ status: TrackingStatus) {
        guard status != statusSubject.value else { return }
        logger.debug("trackingStatus: \(String(describing: self.statusSubject.value), privacy: .public) -> \(String(describing: status), privacy: .public)")
        statusSubject.send(status)
    }
}
