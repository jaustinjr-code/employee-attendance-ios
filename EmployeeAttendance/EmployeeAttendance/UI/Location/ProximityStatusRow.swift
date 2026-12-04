import SwiftUI

/// One line saying whether the user is at their work location: an icon and words together.
struct ProximityStatusRow: View {
    let proximity: ProximityState

    var body: some View {
        Label {
            Text(proximity.label)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.primaryText)
        } icon: {
            Image(systemName: proximity.symbolName)
                .foregroundStyle(Theme.Palette.accentText)
                .accessibilityHidden(true) // Decorative: the text beside it carries the state.
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.Location.detailProximity)
    }
}

#Preview("Light") {
    VStack(alignment: .leading, spacing: Theme.Spacing.medium) {
        ProximityStatusRow(proximity: .inside)
        ProximityStatusRow(proximity: .outside)
        ProximityStatusRow(proximity: .unknown)
    }
    .padding()
    .background(Theme.Palette.background)
}

#Preview("Dark") {
    VStack(alignment: .leading, spacing: Theme.Spacing.medium) {
        ProximityStatusRow(proximity: .inside)
        ProximityStatusRow(proximity: .outside)
        ProximityStatusRow(proximity: .unknown)
    }
    .padding()
    .background(Theme.Palette.background)
    .preferredColorScheme(.dark)
}
