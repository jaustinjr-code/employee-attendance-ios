import SwiftUI

/// One worksite in the list: name, address, radius, an "Active" marker, and its actions. The active
/// marker is an icon plus the word "Active", never color alone (W1).
struct WorksiteRowView: View {
    let worksite: WorkLocation
    let isActive: Bool
    let onSetActive: () -> Void
    let onRemove: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            AdaptiveStack {
                Text(worksite.name)
                    .font(Theme.Typography.rowTitle)
                    .foregroundStyle(Theme.Palette.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier(AccessibilityID.Worksites.rowName)
                if isActive {
                    Label {
                        Text(LocalizedStringResource("worksites.row.active"))
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .accessibilityHidden(true) // Decorative: the word "Active" carries the state.
                    }
                    .font(Theme.Typography.caption.weight(.semibold))
                    .foregroundStyle(Theme.Palette.accentText)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(AccessibilityID.Worksites.activeMarker)
                }
            }
            if let address = worksite.address {
                Text(address)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.secondaryText)
            }
            Text(LocalizedStringResource("worksites.row.radius \(DistanceFormatter.format(meters: worksite.radiusMeters))"))
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.secondaryText)
            AdaptiveStack(spacing: Theme.Spacing.medium) {
                if !isActive {
                    Button(action: onSetActive) {
                        Text(LocalizedStringResource("worksites.row.setActive"))
                            .frame(minHeight: Theme.Size.minTapTarget)
                    }
                    .accessibilityIdentifier(AccessibilityID.Worksites.setActiveButton)
                }
                Button(role: .destructive, action: onRemove) {
                    Text(LocalizedStringResource("worksites.row.remove"))
                        .foregroundStyle(Theme.Palette.errorText) // System red is about 3.5:1.
                        .frame(minHeight: Theme.Size.minTapTarget)
                }
                .accessibilityIdentifier(AccessibilityID.Worksites.removeButton)
            }
            .font(Theme.Typography.body)
            .buttonStyle(.borderless)
            .tint(Theme.Palette.accentText)
        }
        .padding(Theme.Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Worksites.row)
    }
}

#if DEBUG
#Preview("Light") {
    VStack(spacing: Theme.Spacing.medium) {
        WorksiteRowView(worksite: LocationUiState.previewWorksite, isActive: true, onSetActive: {}, onRemove: {})
        WorksiteRowView(worksite: LocationUiState.previewWorksite, isActive: false, onSetActive: {}, onRemove: {})
    }
    .padding()
    .background(Theme.Palette.background)
}

#Preview("Dark") {
    VStack(spacing: Theme.Spacing.medium) {
        WorksiteRowView(worksite: LocationUiState.previewWorksite, isActive: true, onSetActive: {}, onRemove: {})
        WorksiteRowView(worksite: LocationUiState.previewWorksite, isActive: false, onSetActive: {}, onRemove: {})
    }
    .padding()
    .background(Theme.Palette.background)
    .preferredColorScheme(.dark)
}

#Preview("Large text") {
    WorksiteRowView(worksite: LocationUiState.previewWorksite, isActive: true, onSetActive: {}, onRemove: {})
        .padding()
        .background(Theme.Palette.background)
        .dynamicTypeSize(.accessibility3)
}

#Preview("AX5") {
    WorksiteRowView(worksite: LocationUiState.previewWorksite, isActive: false, onSetActive: {}, onRemove: {})
        .padding()
        .background(Theme.Palette.background)
        .dynamicTypeSize(.accessibility5)
}
#endif
