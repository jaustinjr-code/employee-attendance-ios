import SwiftUI

/// The location control once setup is complete (F6): the worksite's name, where the user is relative
/// to it as an icon and words, and the distance when a fix exists. Tapping it opens the detail screen.
struct LocationPill: View {
    let locationName: String
    let proximity: ProximityState
    /// Meters from the latest fix to the worksite, or nil before the first fix.
    let distanceMeters: Double?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Theme.Spacing.small) {
                Image(systemName: proximity.symbolName)
                    .foregroundStyle(Theme.Palette.accentText)
                    .accessibilityHidden(true) // Decorative: the status text beside it carries the state.
                VStack(alignment: .leading, spacing: 0) {
                    Text(locationName)
                        .font(Theme.Typography.pillName)
                        .foregroundStyle(Theme.Palette.primaryText)
                    Text(detail)
                        .font(Theme.Typography.pillDetail)
                        .foregroundStyle(Theme.Palette.secondaryText)
                }
                .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, Theme.Spacing.medium)
            .padding(.vertical, Theme.Spacing.small)
            .frame(minHeight: Theme.Size.minTapTarget)
            .background(Theme.Palette.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(LocalizedStringResource("location.pill.hint")))
        .accessibilityIdentifier(AccessibilityID.Location.pill)
    }

    /// "At your work location", with the distance appended once known.
    private var detail: String {
        let status = String(localized: proximity.label)
        guard let distanceMeters else { return status }
        let distance = DistanceFormatter.format(meters: distanceMeters)
        return String(localized: LocalizedStringResource("location.pill.detail \(status) \(distance)"))
    }
}

#Preview("Light") {
    VStack(spacing: Theme.Spacing.medium) {
        LocationPill(locationName: "Downtown Office", proximity: .inside, distanceMeters: 42, onTap: {})
        LocationPill(locationName: "Warehouse", proximity: .outside, distanceMeters: 5_400, onTap: {})
        LocationPill(locationName: "Depot", proximity: .unknown, distanceMeters: nil, onTap: {})
    }
    .padding()
    .background(Theme.Palette.background)
}

#Preview("Dark") {
    VStack(spacing: Theme.Spacing.medium) {
        LocationPill(locationName: "Downtown Office", proximity: .inside, distanceMeters: 42, onTap: {})
        LocationPill(locationName: "Warehouse", proximity: .outside, distanceMeters: 5_400, onTap: {})
        LocationPill(locationName: "Depot", proximity: .unknown, distanceMeters: nil, onTap: {})
    }
    .padding()
    .background(Theme.Palette.background)
    .preferredColorScheme(.dark)
}

#Preview("Large text") {
    LocationPill(locationName: "Downtown Office With A Long Name", proximity: .inside, distanceMeters: 42, onTap: {})
        .padding()
        .background(Theme.Palette.background)
        .dynamicTypeSize(.accessibility3)
}
