import SwiftUI

/// The body of a rationale dialog: icon, title, plain-language explanation, and the two choices.
/// Stateless: it renders `content` and reports taps through closures.
///
/// It is a sheet body rather than a system alert so long copy scrolls at accessibility text sizes, which
/// an alert's fixed message area does not, and so the layout (icon, heading, two full-width buttons) is
/// ours to control.
struct LocationPermissionDialogView: View {
    let content: LocationPermissionDialogContent
    let onConfirm: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.large) {
            ScrollView {
                VStack(spacing: Theme.Spacing.medium) {
                    Image(systemName: "location.circle")
                        .font(Theme.Typography.dialogIcon)
                        .foregroundStyle(Theme.Palette.accent)
                        .accessibilityHidden(true) // Decorative: the title says what this is about.
                    Text(content.title)
                        .font(Theme.Typography.dialogTitle)
                        .foregroundStyle(Theme.Palette.primaryText)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text(content.message)
                        .font(Theme.Typography.dialogBody)
                        .foregroundStyle(Theme.Palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
            VStack(spacing: Theme.Spacing.small) {
                Button(action: onConfirm) {
                    Text(content.confirmLabel)
                        .font(Theme.Typography.button)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.accent)
                .foregroundStyle(Theme.Palette.onAccent)
                .accessibilityIdentifier(AccessibilityID.Location.permissionConfirm)

                Button(action: onDismiss) {
                    Text(content.dismissLabel)
                        .font(Theme.Typography.button)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
                }
                .buttonStyle(.bordered)
                .tint(Theme.Palette.accent)
                .foregroundStyle(Theme.Palette.accentText) 
                .accessibilityIdentifier(AccessibilityID.Location.permissionDismiss)
            }
        }
        .padding(Theme.Spacing.large)
        .background(Theme.Palette.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Location.permissionDialog)
        // The VoiceOver "escape" gesture (two-finger Z) is the same as "Maybe Later".
        .accessibilityAction(.escape, onDismiss)
    }
}

#Preview("Light") {
    LocationPermissionDialogView(
        content: .make(prompt: .enableForeground, requiresSettings: false),
        onConfirm: {}, onDismiss: {}
    )
}

#Preview("Dark") {
    LocationPermissionDialogView(
        content: .make(prompt: .enableForeground, requiresSettings: false),
        onConfirm: {}, onDismiss: {}
    )
    .preferredColorScheme(.dark)
}

#Preview("Blocked, light") {
    LocationPermissionDialogView(
        content: .make(prompt: .enableForeground, requiresSettings: true),
        onConfirm: {}, onDismiss: {}
    )
}

#Preview("Upgrade, dark") {
    LocationPermissionDialogView(
        content: .make(prompt: .upgradeToAlways, requiresSettings: false),
        onConfirm: {}, onDismiss: {}
    )
    .preferredColorScheme(.dark)
}

#Preview("Upgrade via Settings, light, large text") {
    LocationPermissionDialogView(
        content: .make(prompt: .upgradeToAlways, requiresSettings: true),
        onConfirm: {}, onDismiss: {}
    )
    .dynamicTypeSize(.accessibility3)
}
