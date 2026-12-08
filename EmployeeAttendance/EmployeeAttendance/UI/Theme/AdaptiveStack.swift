import SwiftUI

/// Lays its children side by side, and stacks them vertically at accessibility text sizes so nothing
/// truncates or squeezes. The one place that rule lives.
///
/// Put `.frame(maxWidth: .infinity, alignment: .leading)` on the child that should take the slack in the
/// side-by-side layout.
struct AdaptiveStack<Content: View>: View {
    var verticalAlignment: VerticalAlignment = .firstTextBaseline
    var spacing: CGFloat = Theme.Spacing.small
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: verticalAlignment, spacing: spacing))
        layout { content() }
    }
}

#Preview("Light") {
    AdaptiveStack { Text("Name").frame(maxWidth: .infinity, alignment: .leading); Text("Active") }
        .padding()
}

#Preview("Dark, AX5") {
    AdaptiveStack { Text("Name").frame(maxWidth: .infinity, alignment: .leading); Text("Active") }
        .padding()
        .dynamicTypeSize(.accessibility5)
        .preferredColorScheme(.dark)
}
