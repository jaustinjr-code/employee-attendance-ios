import SwiftUI

/// The current time, ticking once per second. `TimelineView` owns the schedule and tears it down
/// with the view, so there is no task or timer to cancel.
struct LiveClockView: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let time = context.date.formatted(date: .omitted, time: .standard)
            Text(time)
                .font(Theme.Typography.clock)
                .foregroundStyle(Theme.Palette.primaryText)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(LocalizedStringResource("attendance.clock.accessibilityLabel")))
                .accessibilityValue(time)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier(AccessibilityID.Attendance.clock)
        }
    }
}

#Preview("Light") {
    LiveClockView()
        .padding()
}

#Preview("Dark") {
    LiveClockView()
        .padding()
        .preferredColorScheme(.dark)
}
