import Foundation

/// Everything the attendance home screen renders. Raw fields plus derived display rules, so views
/// never re-derive policy. The rules mirror Android's `LocationUiState`.
struct AttendanceUiState: Equatable {
    /// "Sunday, May 24"-style name of today, localized.
    var todayDateName: String = ""
    /// Most recent clock-in for the record the manual button writes to.
    var record = LocationAttendance()

    var lastClockIn: Date? { record.lastClockIn }
    var lastClockOut: Date? { record.lastClockOut }

    /// Currently clocked in: there is a clock-in and no later clock-out.
    var isClockedIn: Bool { record.isClockedIn }

    /// The clock-in time to show, present whenever currently clocked in.
    var attendanceClockIn: Date? {
        isClockedIn ? lastClockIn : nil
    }

    /// A clock-out time to show only when it was a manual action. Automatic clock-outs stay off this
    /// screen. A later clock-in makes `isClockedIn` true again, which resets this to nil.
    var attendanceClockOut: Date? {
        (!isClockedIn && record.lastClockOutManual) ? lastClockOut : nil
    }

    enum Status: Equatable {
        case clockedIn(at: Date)
        case clockedOut(at: Date)
    }

    /// The status line under the clock, or nil before the first clock event.
    var status: Status? {
        if isClockedIn, let clockIn = attendanceClockIn { return .clockedIn(at: clockIn) }
        if let clockOut = attendanceClockOut { return .clockedOut(at: clockOut) }
        return nil
    }
}
