import Foundation

#if DEBUG
/// Fixtures for `#Preview` only.
extension AttendanceUiState {
    private static let nineAM = Date(timeIntervalSince1970: 1_716_552_000)

    static let previewIdle = AttendanceUiState(todayDateName: "Sunday, May 24")

    static let previewClockedIn = AttendanceUiState(
        todayDateName: "Sunday, May 24",
        record: LocationAttendance(lastClockIn: nineAM)
    )

    static let previewClockedOut = AttendanceUiState(
        todayDateName: "Sunday, May 24",
        record: LocationAttendance(
            lastClockIn: nineAM,
            lastClockOut: nineAM.addingTimeInterval(8 * 3600),
            lastClockOutManual: true
        )
    )
}
#endif
