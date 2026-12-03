import SwiftUI

/// Placeholder until the real settings screen (notification and privacy preferences) lands.
struct SettingsView: View {
    var body: some View {
        Text(LocalizedStringResource("settings.placeholder.body"))
            .font(Theme.Typography.status)
            .foregroundStyle(Theme.Palette.secondaryText)
            .multilineTextAlignment(.center)
            .padding(Theme.Spacing.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Palette.background)
            .accessibilityIdentifier(AccessibilityID.Settings.root)
            .navigationTitle(Text(LocalizedStringResource("settings.title")))
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Light") {
    NavigationStack { SettingsView() }
}

#Preview("Dark") {
    NavigationStack { SettingsView() }
        .preferredColorScheme(.dark)
}
