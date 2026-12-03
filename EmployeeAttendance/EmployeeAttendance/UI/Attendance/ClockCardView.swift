import SwiftUI

/// The clock card: live clock, the clocked-in/out status, and the single clock button. Status and
/// button reflect `uiState`, which comes from persisted attendance, so an earlier clock-in shows as
/// "Clocked in at ..." when the app opens.
struct ClockCardView: View {
    let uiState: AttendanceUiState
    let onClockIn: () -> Void
    let onClockOut: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.medium) {
            Text(LocalizedStringResource("attendance.clock.heading"))
                .font(Theme.Typography.cardCaption)
                .foregroundStyle(Theme.Palette.secondaryText)
                .accessibilityHidden(true) // The clock element carries its own "Current time" label.
            LiveClockView()
            if let status = uiState.status {
                Text(statusText(for: status))
                    .font(Theme.Typography.status)
                    .foregroundStyle(Theme.Palette.primaryText)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier(AccessibilityID.Attendance.status)
            }
            Button(action: uiState.isClockedIn ? onClockOut : onClockIn) {
                Text(buttonTitle)
                    .font(Theme.Typography.button)
                    .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.Palette.accent)
            .foregroundStyle(Theme.Palette.onAccent)
            .accessibilityIdentifier(AccessibilityID.Attendance.clockButton)
        }
        .padding(Theme.Spacing.large)
        .frame(maxWidth: .infinity)
        .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    private var buttonTitle: LocalizedStringResource {
        uiState.isClockedIn
            ? LocalizedStringResource("attendance.clockButton.clockOut")
            : LocalizedStringResource("attendance.clockButton.clockIn")
    }

    private func statusText(for status: AttendanceUiState.Status) -> LocalizedStringResource {
        switch status {
        case .clockedIn(let date):
            let time = date.formatted(date: .omitted, time: .shortened)
            return LocalizedStringResource("attendance.status.clockedIn \(time)")
        case .clockedOut(let date):
            let time = date.formatted(date: .omitted, time: .shortened)
            return LocalizedStringResource("attendance.status.clockedOut \(time)")
        }
    }
}

#Preview("Light") {
    ClockCardView(uiState: .previewIdle, onClockIn: {}, onClockOut: {})
        .padding()
}

#Preview("Dark") {
    ClockCardView(uiState: .previewClockedIn, onClockIn: {}, onClockOut: {})
        .padding()
        .preferredColorScheme(.dark)
}

#Preview("Light, manual clock-out") {
    ClockCardView(uiState: .previewClockedOut, onClockIn: {}, onClockOut: {})
        .padding()
}

#Preview("Dark, accessibility size") {
    ClockCardView(uiState: .previewClockedIn, onClockIn: {}, onClockOut: {})
        .padding()
        .dynamicTypeSize(.accessibility3)
        .preferredColorScheme(.dark)
}
