import SwiftUI

/// The location control when access is granted but no worksite is registered (F4): a plus icon and
/// "Add Worksite", opening the registration form. Matches Android's `AddWorksiteChip`.
struct AddWorksiteChip: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Label {
                Text(LocalizedStringResource("location.addWorksiteChip.label"))
                    .font(Theme.Typography.chip)
            } icon: {
                Image(systemName: "plus")
                    .accessibilityHidden(true) // Decorative: the label carries the meaning.
            }
            .foregroundStyle(Theme.Palette.primaryText)
            .padding(.horizontal, Theme.Spacing.medium)
            .frame(minHeight: Theme.Size.minTapTarget)
            .background(Theme.Palette.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.Location.addWorksiteChip)
    }
}

#Preview("Light") {
    AddWorksiteChip(onTap: {})
        .padding()
        .background(Theme.Palette.background)
}

#Preview("Dark") {
    AddWorksiteChip(onTap: {})
        .padding()
        .background(Theme.Palette.background)
        .preferredColorScheme(.dark)
}
