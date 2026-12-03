import SwiftUI

/// The attendance home screen, stateless: it renders `uiState` and reports taps through closures.
struct AttendanceContentView: View {
    let uiState: AttendanceUiState
    let onClockIn: () -> Void
    let onClockOut: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.large) {
                GreetingHeaderView(todayDateName: uiState.todayDateName)
                ClockCardView(uiState: uiState, onClockIn: onClockIn, onClockOut: onClockOut)
                locationControlSlot
            }
            .padding(Theme.Spacing.large)
        }
        .background(Theme.Palette.background)
    }

    /// Reserved for the single location control (setup chip or location pill, parity rows F4 to F6),
    /// which a later work item fills in. Deliberately empty: no location UI exists yet.
    @ViewBuilder
    private var locationControlSlot: some View {
        EmptyView()
    }
}

#Preview("Light") {
    AttendanceContentView(uiState: .previewClockedIn, onClockIn: {}, onClockOut: {})
}

#Preview("Dark") {
    AttendanceContentView(uiState: .previewClockedOut, onClockIn: {}, onClockOut: {})
        .preferredColorScheme(.dark)
}
