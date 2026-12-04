import SwiftUI

/// A persistent notice about reduced location access. Icon and words, so it never relies on color.
struct LocationNoticeView: View {
    enum Kind: Equatable {
        /// Granted at While Using only: auto clock works only while the app is open.
        case degraded
        /// Granted at approximate accuracy only: auto clock may be unreliable.
        case approximate
    }

    let kind: Kind

    var body: some View {
        Label {
            Text(message)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            Image(systemName: "info.circle")
                .foregroundStyle(Theme.Palette.accentText)
                .accessibilityHidden(true) // Decorative: the notice text carries the meaning.
        }
        .padding(Theme.Spacing.medium)
        .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private var message: LocalizedStringResource {
        switch kind {
        case .degraded: LocalizedStringResource("location.notice.degraded")
        case .approximate: LocalizedStringResource("location.notice.approximate")
        }
    }

    private var identifier: String {
        switch kind {
        case .degraded: AccessibilityID.Location.degradedNotice
        case .approximate: AccessibilityID.Location.approximateNotice
        }
    }
}

#Preview("Light") {
    VStack(spacing: Theme.Spacing.medium) {
        LocationNoticeView(kind: .degraded)
        LocationNoticeView(kind: .approximate)
    }
    .padding()
    .background(Theme.Palette.background)
}

#Preview("Dark") {
    VStack(spacing: Theme.Spacing.medium) {
        LocationNoticeView(kind: .degraded)
        LocationNoticeView(kind: .approximate)
    }
    .padding()
    .background(Theme.Palette.background)
    .preferredColorScheme(.dark)
}
