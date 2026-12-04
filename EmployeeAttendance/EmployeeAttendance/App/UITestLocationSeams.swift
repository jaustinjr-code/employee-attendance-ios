import Combine
import Foundation

/// A `GeofenceRegistrar` for UI tests: no `CLMonitor` is ever opened, nothing is monitored, and no
/// transition is ever delivered. It records nothing; UI tests assert on screens, not on the OS.
final class UITestGeofenceRegistrar: GeofenceRegistrar {
    func register(_ target: GeofenceTarget, proximity: ProximityState) async throws {}

    func clear() async {}

    /// An open stream that never yields and ends when its consumer is cancelled.
    func events() -> AsyncStream<GeofenceTransition> {
        AsyncStream { _ in }
    }
}

/// A `LocationTracker` for UI tests: no real location update ever starts. By default no fix is ever
/// delivered. With `-uiTestingLocation <lat>,<lon>` every stream yields that one fixed fix as soon as
/// it is opened, then stays open, so distance, proximity, and "capture current location" are
/// deterministic.
final class UITestLocationTracker: LocationTracker {
    private let fix: UITestFix?

    init(fix: UITestFix? = nil) {
        self.fix = fix
    }

    func locationUpdates(config: LocationRequestConfig) -> AsyncStream<LocationSample> {
        let fix = fix
        return AsyncStream { continuation in
            if let fix {
                continuation.yield(LocationSample(
                    latitude: fix.latitude, longitude: fix.longitude, horizontalAccuracyMeters: 12, timestamp: Date()
                ))
            }
            // Never finishes: the stream ends when its consumer stops iterating.
        }
    }
}

/// A `BackgroundLocationSession` for UI tests: no `CLBackgroundActivitySession` is created, so the
/// system indicator never appears and the status never reaches `backgroundActive`.
final class UITestBackgroundLocationSession: BackgroundLocationSession {
    var onActiveChange: (@MainActor (Bool) -> Void)?
    func start() {}
    func stop() {}
}

/// A `ProtectedDataSignal` for UI tests that never fires: the in-memory store is always readable, so
/// no repository is ever degraded.
final class UITestProtectedDataSignal: ProtectedDataSignal {
    var protectedDataAvailable: AnyPublisher<Void, Never> {
        Empty(completeImmediately: false).eraseToAnyPublisher()
    }
}

/// An `AppActivationSignal` for UI tests that never fires, so no session revalidation runs.
final class UITestActivationSignal: AppActivationSignal {
    var didBecomeActive: AnyPublisher<Void, Never> {
        Empty(completeImmediately: false).eraseToAnyPublisher()
    }
}
