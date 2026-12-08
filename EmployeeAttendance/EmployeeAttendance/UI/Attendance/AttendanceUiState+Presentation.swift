import Foundation

extension AttendanceUiState.Status {
    /// "Clocked in at 9:00 AM" or "Clocked out at 5:00 PM". The status line shows it and VoiceOver
    /// announces it when it changes.
    var message: LocalizedStringResource {
        switch self {
        case .clockedIn(let date):
            let time = date.formatted(date: .omitted, time: .shortened)
            return LocalizedStringResource("attendance.status.clockedIn \(time)")
        case .clockedOut(let date):
            let time = date.formatted(date: .omitted, time: .shortened)
            return LocalizedStringResource("attendance.status.clockedOut \(time)")
        }
    }
}
