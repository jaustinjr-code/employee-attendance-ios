import SwiftUI

/// The chip that starts, or reports on, location setup. Its label and icon vary by access level, so
/// the state is never conveyed by color alone (F5).
///
/// Boundary: this is the permission-driven part only. It reads nothing but the access level. Choosing
/// between this chip and the location pill (`isSetUp = isGranted && activeWorkLocation != nil`, F4)
/// and the pill itself (F6) belong to the location view model, which a later work item adds; that
/// work extends this view rather than replacing it.
struct LocationSetupChip: View {
    let accessLevel: LocationAccessLevel
    let onTap: () -> Void

    var body: some View {
        if accessLevel == .always {
            // Nothing to do at full access until the pill (F6) exists, so it is not a button: a
            // button that does nothing would be announced as actionable.
            chipLabel
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier(AccessibilityID.Location.setupChip)
        } else {
            Button(action: onTap) { chipLabel }
                .buttonStyle(.plain)
                .accessibilityIdentifier(AccessibilityID.Location.setupChip)
        }
    }

    private var chipLabel: some View {
        Label {
            Text(label)
                .font(Theme.Typography.chip)
        } icon: {
            Image(systemName: symbolName)
                .accessibilityHidden(true) // Decorative: the label carries the meaning.
        }
        .foregroundStyle(Theme.Palette.primaryText)
        .padding(.horizontal, Theme.Spacing.medium)
        .frame(minHeight: Theme.Size.minTapTarget)
        .background(Theme.Palette.card, in: Capsule())
    }

    private var label: LocalizedStringResource {
        switch accessLevel {
        case .none: LocalizedStringResource("location.setup.action")
        case .whenInUse: LocalizedStringResource("location.access.limited")
        case .always: LocalizedStringResource("location.access.full")
        }
    }

    private var symbolName: String {
        switch accessLevel {
        case .none: "location.slash"
        case .whenInUse: "location"
        case .always: "location.fill"
        }
    }
}

#Preview("Light") {
    VStack(spacing: Theme.Spacing.medium) {
        LocationSetupChip(accessLevel: .none, onTap: {})
        LocationSetupChip(accessLevel: .whenInUse, onTap: {})
        LocationSetupChip(accessLevel: .always, onTap: {})
    }
    .padding()
    .background(Theme.Palette.background)
}

#Preview("Dark") {
    VStack(spacing: Theme.Spacing.medium) {
        LocationSetupChip(accessLevel: .none, onTap: {})
        LocationSetupChip(accessLevel: .whenInUse, onTap: {})
        LocationSetupChip(accessLevel: .always, onTap: {})
    }
    .padding()
    .background(Theme.Palette.background)
    .preferredColorScheme(.dark)
}

#Preview("Large text") {
    LocationSetupChip(accessLevel: .whenInUse, onTap: {})
        .padding()
        .background(Theme.Palette.background)
        .dynamicTypeSize(.accessibility3)
}
