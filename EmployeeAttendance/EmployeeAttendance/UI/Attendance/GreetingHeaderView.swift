import SwiftUI

/// Today's date name above the greeting.
struct GreetingHeaderView: View {
    let todayDateName: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            Text(todayDateName)
                .font(Theme.Typography.date)
                .foregroundStyle(Theme.Palette.secondaryText)
                .accessibilityIdentifier(AccessibilityID.Attendance.date)
            Text(LocalizedStringResource("attendance.greeting.title"))
                .font(Theme.Typography.greeting)
                .foregroundStyle(Theme.Palette.primaryText)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(AccessibilityID.Attendance.greeting)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Light") {
    GreetingHeaderView(todayDateName: "Sunday, May 24")
        .padding()
}

#Preview("Dark") {
    GreetingHeaderView(todayDateName: "Sunday, May 24")
        .padding()
        .preferredColorScheme(.dark)
}
