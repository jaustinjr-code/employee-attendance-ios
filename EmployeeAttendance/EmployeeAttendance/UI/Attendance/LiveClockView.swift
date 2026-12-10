import SwiftUI

/// The current time, ticking once per second. `TimelineView` owns the schedule and tears it down
/// with the view, so there is no task or timer to cancel.
struct LiveClockView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let time = context.date.formatted(date: .omitted, time: .standard)
            Text(time)
                .font(dynamicTypeSize.isAccessibilitySize ? Theme.Typography.clockAccessible : Theme.Typography.clock)
                .foregroundStyle(Theme.Palette.primaryText)
                // At accessibility sizes a smaller style reads whole on one line. Shrinking text instead
                // would undo the user's size choice.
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

#Preview("Light, AX5") {
    LiveClockView()
        .padding()
        .dynamicTypeSize(.accessibility5)
}

#Preview("Dark") {
    LiveClockView()
        .padding()
        .preferredColorScheme(.dark)
}
