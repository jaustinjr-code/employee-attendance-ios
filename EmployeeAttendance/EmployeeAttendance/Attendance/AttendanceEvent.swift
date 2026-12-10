import Foundation

/// Whether an attendance event marks arriving at (clock in) or leaving (clock out) a worksite.
nonisolated enum ClockType: String, Sendable, Equatable, Codable {
    case clockIn
    case clockOut
}

/// What triggered an attendance event: region-driven `auto` (arriving at or leaving a worksite) or
/// `manual` (the user tapping the clock button). Drives display rules: a manual clock out shows on the
/// attendance screen, an automatic one does not.
nonisolated enum ClockSource: String, Sendable, Equatable, Codable {
    case auto
    case manual
}

/// A single recorded attendance event. The append-only log of these is the source of truth for
/// attendance; per-worksite last in and last out are derived from it (parity A1).
nonisolated struct AttendanceEvent: Sendable, Equatable, Codable {
    /// The `WorkLocation.id` this event belongs to, or `AttendanceLocationID.generalTimeclock`.
    let locationId: String
    let type: ClockType
    let timestamp: Date
    let source: ClockSource

    init(locationId: String, type: ClockType, timestamp: Date, source: ClockSource = .auto) {
        self.locationId = locationId
        self.type = type
        self.timestamp = timestamp
        self.source = source
    }
}
