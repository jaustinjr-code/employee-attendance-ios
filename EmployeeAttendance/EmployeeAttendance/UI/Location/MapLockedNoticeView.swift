import SwiftUI

/// Shown in place of the map when access is below Always (W10).
struct MapLockedNoticeView: View {
    var body: some View {
        Label {
            Text(LocalizedStringResource("location.detail.mapLocked"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.primaryText)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            Image(systemName: "map")
                .foregroundStyle(Theme.Palette.accentText)
                .accessibilityHidden(true) // Decorative: the notice text carries the meaning.
        }
        .padding(Theme.Spacing.large)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
        .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.Location.detailMapLocked)
    }
}

#Preview("Light") {
    MapLockedNoticeView().padding().background(Theme.Palette.background)
}

#Preview("Dark") {
    MapLockedNoticeView().padding().background(Theme.Palette.background).preferredColorScheme(.dark)
}
