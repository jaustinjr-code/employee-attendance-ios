import SwiftUI

/// The attendance home screen, stateless: it renders `uiState` and reports taps through closures.
struct AttendanceContentView: View {
    let uiState: AttendanceUiState
    /// Drives the one location control: setup chip or pill (F4).
    let location: LocationUiState
    let onSetupLocation: () -> Void
    let onLocationPillTap: () -> Void
    let onAddWorksite: () -> Void
    let onClockIn: () -> Void
    let onClockOut: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.large) {
                GreetingHeaderView(todayDateName: uiState.todayDateName)
                ClockCardView(uiState: uiState, onClockIn: onClockIn, onClockOut: onClockOut)
                locationControlSlot
                if location.isApproximateOnly {
                    LocationNoticeView(kind: .approximate)
                }
            }
            .padding(Theme.Spacing.large)
        }
        .background(Theme.Palette.background)
    }

    /// Exactly one location control (F4): the pill once location is set up (access granted and a
    /// worksite registered), the add-worksite chip when access is granted but no worksite exists, and
    /// the setup chip when access is not granted.
    @ViewBuilder
    private var locationControlSlot: some View {
        if location.isSetUp, let worksite = location.activeWorkLocation {
            LocationPill(
                locationName: worksite.name,
                proximity: location.proximity,
                distanceMeters: location.distanceMeters,
                onTap: onLocationPillTap
            )
        } else if location.isGranted {
            AddWorksiteChip(onTap: onAddWorksite)
        } else {
            LocationSetupChip(accessLevel: location.accessLevel, onTap: onSetupLocation)
        }
    }
}

#if DEBUG
#Preview("Light") {
    AttendanceContentView(
        uiState: .previewClockedIn, location: .previewNotGranted,
        onSetupLocation: {}, onLocationPillTap: {}, onAddWorksite: {}, onClockIn: {}, onClockOut: {}
    )
}

#Preview("Dark") {
    AttendanceContentView(
        uiState: .previewClockedOut, location: .previewNoWorksite,
        onSetupLocation: {}, onLocationPillTap: {}, onAddWorksite: {}, onClockIn: {}, onClockOut: {}
    )
    .preferredColorScheme(.dark)
}

#Preview("Light, pill") {
    AttendanceContentView(
        uiState: .previewClockedIn, location: .previewAlways,
        onSetupLocation: {}, onLocationPillTap: {}, onAddWorksite: {}, onClockIn: {}, onClockOut: {}
    )
}

#Preview("Dark, pill, approximate") {
    AttendanceContentView(
        uiState: .previewIdle, location: .previewWhenInUse,
        onSetupLocation: {}, onLocationPillTap: {}, onAddWorksite: {}, onClockIn: {}, onClockOut: {}
    )
    .preferredColorScheme(.dark)
}
#endif
