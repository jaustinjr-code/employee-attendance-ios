import OSLog
import CoreLocation
import Foundation

/// UI- and lifecycle-agnostic source of location fixes (parity T1). The caller is responsible for
/// authorization: implementations assume access is granted and never request it.
protocol LocationTracker: AnyObject {
    /// A stream of fixes for `config`. Updates start when the stream is first iterated and the
    /// underlying request ends when the consumer stops iterating or its task is cancelled, so the
    /// consumer's lifetime directly controls battery use. Fixes closer together than
    /// `config.minimumIntervalSeconds` are dropped. Intended for a single consumer per call.
    func locationUpdates(config: LocationRequestConfig) -> AsyncStream<LocationSample>
}

/// `LocationTracker` over `CLLocationUpdate.liveUpdates`.
///
/// Each returned stream owns one task that iterates the live updates; `onTermination` cancels it, so
/// nothing outlives the consumer.
final class CoreLocationTracker: LocationTracker {
    private let logger = AppLog.logger("CoreLocationTracker")

    func locationUpdates(config: LocationRequestConfig) -> AsyncStream<LocationSample> {
        let (stream, continuation) = AsyncStream.makeStream(of: LocationSample.self, bufferingPolicy: .bufferingNewest(1))
        let logger = logger
        let pump = Task {
            var filter = MinimumIntervalFilter(intervalSeconds: config.minimumIntervalSeconds)
            logger.debug("starting live updates: priority=\(String(describing: config.priority), privacy: .public) minInterval=\(config.minimumIntervalSeconds, privacy: .public)s")
            do {
                for try await update in CLLocationUpdate.liveUpdates(config.liveConfiguration) {
                    if #available(iOS 18.0, *), update.authorizationDenied {
                        logger.warning("live updates: authorization denied")
                    }
                    guard let location = update.location else { continue } // unavailable or stationary
                    let sample = LocationSample(location)
                    if filter.accept(sample) {
                        continuation.yield(sample)
                    }
                }
            } catch is CancellationError {
                logger.debug("live updates cancelled")
            } catch {
                logger.error("live updates ended: \(error.localizedDescription, privacy: .public)")
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in
            logger.debug("live updates stopped")
            pump.cancel()
        }
        return stream
    }
}
