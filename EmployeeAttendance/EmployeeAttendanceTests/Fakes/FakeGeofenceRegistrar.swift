import Foundation
@testable import EmployeeAttendance

/// A `GeofenceRegistrar` that records every call and can fail or suspend on demand. It holds at most
/// one region, like the real one, so a test that sees two has found a G8 violation.
@MainActor final class FakeGeofenceRegistrar: GeofenceRegistrar {
    enum Call: Equatable {
        case register(String)
        case clear
    }

    struct Failure: Error {}

    private(set) var calls: [Call] = []
    /// The single region currently registered.
    private(set) var registered: GeofenceTarget?
    /// The proximity passed with each `register`, in order.
    private(set) var registeredProximity: [ProximityState] = []
    /// How many times `events()` was requested.
    private(set) var eventsRequestCount = 0
    /// Whether the task running a suspended `register` was cancelled by the time it resumed.
    private(set) var registerResumedCancelled = false
    /// Runs synchronously inside `events()`, so a test can deliver a transition at the relay's very first
    /// opportunity, before any other launch task has had a turn after it.
    var onEventsRequested: (() -> Void)?
    /// Throw this from `register`.
    var registerError: (any Error)?
    /// Park `register` until `releaseRegister()`, to hold a reconcile in flight.
    var suspendsRegister = false
    var registerStartedCount: Int { calls.filter { if case .register = $0 { true } else { false } }.count }

    private var parked: CheckedContinuation<Void, Never>?
    private let stream: AsyncStream<GeofenceTransition>
    private let continuation: AsyncStream<GeofenceTransition>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream(of: GeofenceTransition.self)
    }

    func register(_ target: GeofenceTarget, proximity: ProximityState) async throws {
        calls.append(.register(target.id))
        registeredProximity.append(proximity)
        if suspendsRegister {
            await withCheckedContinuation { parked = $0 }
            registerResumedCancelled = Task.isCancelled
        }
        if let registerError { throw registerError }
        registered = target
    }

    func clear() async {
        calls.append(.clear)
        registered = nil
    }

    func events() -> AsyncStream<GeofenceTransition> {
        eventsRequestCount += 1
        onEventsRequested?()
        return stream
    }

    func releaseRegister() {
        parked?.resume()
        parked = nil
    }

    var isRegisterParked: Bool { parked != nil }

    func emit(_ transition: GeofenceTransition) { continuation.yield(transition) }
    func finishEvents() { continuation.finish() }
}
