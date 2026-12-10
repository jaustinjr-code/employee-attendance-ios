import Combine
import CoreLocation
import Foundation
import OSLog

/// Runs the foreground location stream while a scene is visible (parity T1, N2). `LocationViewModel` owns
/// one and starts it when `LocationProducer.shouldRunForegroundCollector(sceneIsActive:)` says so: under
/// While Using, and under Always too while a scene is active, for precise on-screen fixes. It stops it
/// whenever the scene goes inactive. Under Always the cheap significant-change producer keeps running
/// beside it; the collector is the only high-cadence stream, and it never runs outside a visible scene.
protocol ForegroundLocationCollector: AnyObject {
    /// Whether a stream is currently open.
    var isCollecting: Bool { get }

    /// Opens a stream and publishes each fix to `LocationStateRepository`. Does nothing if already
    /// started.
    func start()

    /// Closes the stream. Safe to call when not started.
    func stop()
}

/// `ForegroundLocationCollector` over a `LocationTracker`. Adapts cadence to proximity with
/// `LocationPowerPolicy`: when proximity changes the accuracy tier it closes the stream and opens one
/// with the new live configuration, so at most one stream is ever open. A change that only alters the
/// interval swaps the client-side filter in place.
///
/// Main-actor isolated. It owns the stream task and the proximity subscription, and cancels both in
/// `stop()` and `deinit`.
final class DefaultForegroundLocationCollector: ForegroundLocationCollector {
    private let tracker: any LocationTracker
    private let locationState: any LocationStateRepository
    private let proximity: AnyPublisher<ProximityState, Never>
    private let logger = AppLog.logger("ForegroundLocationCollector")

    private var proximitySubscription: AnyCancellable?
    private var streamTask: Task<Void, Never>?
    /// The configuration the policy wants for the current proximity.
    private var desiredConfig: LocationRequestConfig?
    /// The live configuration of the open stream, if any.
    private var openLiveConfiguration: CLLocationUpdate.LiveConfiguration?
    /// Applied here, not in the tracker, so a cadence change swaps it without reopening the stream.
    private var filter = MinimumIntervalFilter(intervalSeconds: 0)
    /// Identifies the current stream task, so a finished task clears only its own slot.
    private var streamGeneration = 0

    var isCollecting: Bool { proximitySubscription != nil }

    /// - Parameter proximity: the current proximity, replayed on subscription (for example
    ///   `ProximityRepository.proximity`).
    init(
        tracker: any LocationTracker,
        locationState: any LocationStateRepository,
        proximity: AnyPublisher<ProximityState, Never>
    ) {
        self.tracker = tracker
        self.locationState = locationState
        self.proximity = proximity
    }

    deinit {
        streamTask?.cancel()
    }

    func start() {
        if proximitySubscription != nil {
            // Already started. Reopen only if the stream ended on its own.
            if streamTask == nil, let desiredConfig { apply(desiredConfig) }
            return
        }
        logger.debug("start")
        proximitySubscription = proximity
            .removeDuplicates()
            .sink { [weak self] state in
                self?.apply(LocationPowerPolicy.foregroundConfig(proximity: state))
            }
    }

    func stop() {
        guard proximitySubscription != nil || streamTask != nil else { return }
        logger.debug("stop")
        proximitySubscription = nil
        desiredConfig = nil
        closeStream()
    }

    /// Reopens the stream only when the live configuration changes (accuracy tier). A change that only
    /// alters the interval swaps the filter in place, because the stream itself would be identical.
    private func apply(_ config: LocationRequestConfig) {
        desiredConfig = config
        filter = MinimumIntervalFilter(intervalSeconds: config.minimumIntervalSeconds)
        if streamTask != nil, openLiveConfiguration == config.liveConfiguration { return }
        closeStream()
        openLiveConfiguration = config.liveConfiguration
        streamGeneration += 1
        let generation = streamGeneration
        // The tracker's own filter is disabled (interval 0): this collector filters.
        let updates = tracker.locationUpdates(config: .preset(config.priority, intervalSeconds: 0))
        let locationState = locationState
        streamTask = Task { [weak self] in
            for await sample in updates {
                guard let self else { return }
                if filter.accept(sample) {
                    locationState.publishLocation(sample)
                }
            }
            self?.streamEnded(generation)
        }
    }

    /// The stream finished on its own (or was cancelled). Clears the slot, but only if no newer stream
    /// replaced it, so the next `start()` reopens it.
    private func streamEnded(_ generation: Int) {
        guard generation == streamGeneration else { return }
        streamTask = nil
        openLiveConfiguration = nil
    }

    private func closeStream() {
        streamGeneration += 1
        streamTask?.cancel()
        streamTask = nil
        openLiveConfiguration = nil
    }
}
