import SwiftUI

/// The attendance home screen, stateless: it renders `uiState` and reports taps through closures.
struct AttendanceContentView: View {
    let uiState: AttendanceUiState
    /// The permission-driven part of the location control (F5). Item 3 replaces the chip-or-pill
    /// choice with the location view model's state.
    let locationAccess: LocationAccessLevel
    let onSetupLocation: () -> Void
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

    /// The single location control (setup chip or location pill, parity rows F4 to F6). Only the
    /// setup chip exists so far, driven by the access level alone. The pill and the `isSetUp` choice
    /// between them arrive with the location view model.
    @ViewBuilder
    private var locationControlSlot: some View {
        LocationSetupChip(accessLevel: locationAccess, onTap: onSetupLocation)
    }
}

#Preview("Light") {
    AttendanceContentView(uiState: .previewClockedIn, locationAccess: .none, onSetupLocation: {}, onClockIn: {}, onClockOut: {})
}

#Preview("Dark") {
    AttendanceContentView(uiState: .previewClockedOut, locationAccess: .always, onSetupLocation: {}, onClockIn: {}, onClockOut: {})
        .preferredColorScheme(.dark)
}
