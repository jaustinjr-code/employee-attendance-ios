import Foundation
@testable import EmployeeAttendance

/// A `LocationTracker` whose fixes a test pushes by hand. Records every requested config and counts
/// open streams, so a test can assert that no two streams are ever open at once.
@MainActor final class FakeLocationTracker: LocationTracker {
    private(set) var requestedConfigs: [LocationRequestConfig] = []
    private(set) var openStreamCount = 0
    private var continuations: [AsyncStream<LocationSample>.Continuation] = []

    /// Highest number of simultaneously open streams seen so far.
    private(set) var maxOpenStreamCount = 0

    func locationUpdates(config: LocationRequestConfig) -> AsyncStream<LocationSample> {
        requestedConfigs.append(config)
        let (stream, continuation) = AsyncStream.makeStream(of: LocationSample.self)
        continuations.append(continuation)
        openStreamCount += 1
        maxOpenStreamCount = max(maxOpenStreamCount, openStreamCount)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.openStreamCount -= 1 }
        }
        return stream
    }

    /// Ends the most recently opened stream, as when the underlying updates stop on their own.
    func finish() {
        continuations.last?.finish()
    }

    /// Delivers `sample` to the most recently opened stream.
    func emit(_ sample: LocationSample) {
        continuations.last?.yield(sample)
    }
}
