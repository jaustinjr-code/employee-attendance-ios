import Combine
import Foundation
import OSLog

/// Location ids that are not worksites.
nonisolated enum AttendanceLocationID {
    /// Used for manual clock in and out when no worksite is active, so the app works as a plain
    /// timeclock for users who grant no location or register no worksites. Same value as Android's
    /// `GENERAL_TIMECLOCK_ID`.
    static let generalTimeclock = "__general_timeclock__"
}

/// The derived attendance status for one worksite: its most recent clock in and clock out, plus
/// whether that clock out was a manual (button) action. Consumers apply display rules on top.
nonisolated struct LocationAttendance: Sendable, Equatable {
    var lastClockIn: Date?
    var lastClockOut: Date?
    var lastClockOutManual: Bool

    init(lastClockIn: Date? = nil, lastClockOut: Date? = nil, lastClockOutManual: Bool = false) {
        self.lastClockIn = lastClockIn
        self.lastClockOut = lastClockOut
        self.lastClockOutManual = lastClockOutManual
    }

    /// Currently clocked in: there is a clock in and no later clock out.
    var isClockedIn: Bool {
        guard let lastClockIn else { return false }
        guard let lastClockOut else { return true }
        return lastClockIn > lastClockOut
    }
}

/// Records attendance (clock in and clock out) for worksites and exposes the derived per-worksite
/// status (parity A1, A2).
///
/// Implementations are main-actor isolated. Every mutation is a synchronous read-modify-write, so
/// the auto clock controller, the notification action handler, and the manual clock button cannot
/// interleave and corrupt the log.
protocol AttendanceRepository: AnyObject {
    /// Derived attendance status per worksite id. Replays the current value.
    var attendance: AnyPublisher<[String: LocationAttendance], Never> { get }

    /// Synchronous read of the same value.
    var currentAttendance: [String: LocationAttendance] { get }

    /// Records a clock in for `locationId`. `date` nil means "now" on the repository's clock.
    func recordClockIn(locationId: String, source: ClockSource, at date: Date?)

    /// Records a clock out for `locationId`. `date` nil means "now" on the repository's clock.
    func recordClockOut(locationId: String, source: ClockSource, at date: Date?)

    /// Reverses the most recent event for `locationId`, if any. Backs the "Undo" notification action.
    func undoLast(locationId: String)

    /// Deletes all recorded attendance. Backs "delete all data".
    func clearAll()
}

extension AttendanceRepository {
    /// Records a clock in now. `source` defaults to automatic (region-driven).
    func recordClockIn(locationId: String, source: ClockSource = .auto) {
        recordClockIn(locationId: locationId, source: source, at: nil)
    }

    /// Records a clock out now. `source` defaults to automatic (region-driven).
    func recordClockOut(locationId: String, source: ClockSource = .auto) {
        recordClockOut(locationId: locationId, source: source, at: nil)
    }
}

/// Persistent `AttendanceRepository` over a `SecureStore`, with a best-effort remote mirror.
///
/// The event log is the source of truth: seeded from the store at construction and written back on
/// every mutation. Timestamps come from the injected `now` closure, so tests control time.
final class DefaultAttendanceRepository: AttendanceRepository {
    /// On-disk shape. Carries a schema version from day one (ADR 0002).
    private struct Stored: Codable {
        var schemaVersion = 1
        var events: [AttendanceEvent]
    }

    static let storeKey = "attendance_events"

    var attendance: AnyPublisher<[String: LocationAttendance], Never> { attendanceSubject.eraseToAnyPublisher() }
    var currentAttendance: [String: LocationAttendance] { attendanceSubject.value }

    private let store: any SecureStore
    private let remote: any AttendanceRemoteDataSource
    private let now: () -> Date
    private let mirror = BestEffortMirror(label: "Attendance")
    private var events: [AttendanceEvent]
    /// False when the stored log could not be read. Writing then would overwrite real data with an
    /// empty or partial log, so the repository degrades to in-memory only.
    private var canPersist = true
    private let attendanceSubject: CurrentValueSubject<[String: LocationAttendance], Never>
    private let logger = AppLog.logger("AttendanceRepository")
    private let protectedData: any ProtectedDataSignal
    /// Held only while degraded. Cancelled once a re-seed succeeds.
    private var reseedSubscription: AnyCancellable?

    init(
        store: any SecureStore,
        remote: any AttendanceRemoteDataSource = StubAttendanceRemoteDataSource(),
        now: @escaping () -> Date = { Date() },
        protectedData: any ProtectedDataSignal = UIApplicationProtectedDataSignal()
    ) {
        self.store = store
        self.protectedData = protectedData
        self.remote = remote
        self.now = now
        let loaded: [AttendanceEvent]
        do {
            loaded = try store.load(Stored.self, forKey: Self.storeKey)?.events ?? []
        } catch {
            logger.error("attendance log unavailable; running in memory without persisting")
            loaded = []
            canPersist = false
        }
        events = loaded
        attendanceSubject = CurrentValueSubject(Self.derive(from: loaded))
        if !canPersist {
            reseedSubscription = protectedData.protectedDataAvailable.sink { [weak self] in self?.reseed() }
        }
    }

    func recordClockIn(locationId: String, source: ClockSource, at date: Date?) {
        append(AttendanceEvent(locationId: locationId, type: .clockIn, timestamp: date ?? now(), source: source))
    }

    func recordClockOut(locationId: String, source: ClockSource, at date: Date?) {
        append(AttendanceEvent(locationId: locationId, type: .clockOut, timestamp: date ?? now(), source: source))
    }

    func undoLast(locationId: String) {
        guard let index = events.lastIndex(where: { $0.locationId == locationId }) else {
            logger.debug("undoLast: nothing to undo")
            return
        }
        let removed = events.remove(at: index)
        commit()
        let remote = remote
        mirror.enqueue { try await remote.delete(removed) }
    }

    func clearAll() {
        events = []
        if !canPersist {
            // Deleting everything is deliberate, so nothing is left to protect: drop the unreadable
            // entry and persist normally from here on.
            store.remove(forKey: Self.storeKey)
            becomeAbleToPersist()
        }
        commit()
    }

    /// Re-reads the store after it was unreadable at construction, and merges.
    ///
    /// **Merge rule:** the stored log comes first, then every event committed in memory while degraded,
    /// in the order it was recorded. Nothing recorded while degraded is lost, and stored history is not
    /// reordered. An in-memory log started empty, so the two sets are disjoint and need no de-duplication.
    /// Then persistence is re-enabled and the merged log is written. Does nothing when not degraded or
    /// when the store is still unreadable. Synchronous end to end, so nothing can interleave.
    func reseed() {
        guard !canPersist else { return }
        let stored: Stored?
        do {
            stored = try store.load(Stored.self, forKey: Self.storeKey)
        } catch {
            logger.debug("reseed: attendance log still unavailable")
            return
        }
        events = (stored?.events ?? []) + events
        becomeAbleToPersist()
        logger.debug("reseed: merged to \(self.events.count) event(s)")
        commit()
    }

    private func becomeAbleToPersist() {
        canPersist = true
        reseedSubscription = nil
    }

    /// Suspends until queued remote mirroring has run. For tests.
    func waitForRemoteSync() async {
        await mirror.waitUntilIdle()
    }

    private func append(_ event: AttendanceEvent) {
        logger.debug("record \(event.type.rawValue, privacy: .public)/\(event.source.rawValue, privacy: .public)")
        events.append(event)
        commit()
        let remote = remote
        mirror.enqueue { try await remote.push(event) }
    }

    /// Persists the log and republishes the derived state, only when the derived state changed.
    private func commit() {
        if canPersist {
            store.save(Stored(events: events), forKey: Self.storeKey)
        }
        let derived = Self.derive(from: events)
        if derived != attendanceSubject.value {
            attendanceSubject.send(derived)
        }
    }

    private static func derive(from events: [AttendanceEvent]) -> [String: LocationAttendance] {
        Dictionary(grouping: events, by: \.locationId).mapValues { locationEvents in
            let lastIn = locationEvents.filter { $0.type == .clockIn }.max { $0.timestamp < $1.timestamp }
            let lastOut = locationEvents.filter { $0.type == .clockOut }.max { $0.timestamp < $1.timestamp }
            return LocationAttendance(
                lastClockIn: lastIn?.timestamp,
                lastClockOut: lastOut?.timestamp,
                lastClockOutManual: lastOut?.source == .manual
            )
        }
    }
}
