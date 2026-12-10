import SwiftUI

/// A legal document, stateless: a spinner while loading, the blocks once loaded, a message if the text
/// cannot be read. Headings carry the header trait, and every size is a Dynamic Type style.
struct LegalDocumentContentView: View {
    let uiState: LegalDocumentUiState

    var body: some View {
        Group {
            switch uiState {
            case .loading:
                ProgressView()
                    .accessibilityLabel(Text(LocalizedStringResource("legal.loading.accessibilityLabel")))
                    .accessibilityIdentifier(AccessibilityID.Legal.loading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unavailable:
                Text(LocalizedStringResource("legal.unavailable"))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(Theme.Spacing.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier(AccessibilityID.Legal.unavailable)
            case .loaded(_, let blocks):
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Spacing.small) {
                        ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                            blockView(block)
                                // Air above a section heading, so sections read as separate units.
                                .padding(.top, isSection(block) && index > 0 ? Theme.Spacing.small : 0)
                        }
                    }
                    .padding(Theme.Spacing.large)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier(AccessibilityID.Legal.content)
            }
        }
        .background(Theme.Palette.background)
    }

    private func isSection(_ block: LegalBlock) -> Bool {
        if case .heading(let level, _) = block { return level > 1 }
        return false
    }

    @ViewBuilder
    private func blockView(_ block: LegalBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(text)
                .font(Self.font(forHeading: level))
                .foregroundStyle(Theme.Palette.primaryText)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(AccessibilityID.Legal.heading)
        case .paragraph(let text):
            Text(text)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.primaryText)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.small) {
                Text(verbatim: "\u{2022}")
                    .accessibilityHidden(true) // Decorative: VoiceOver reads the item, not the dot.
                Text(text)
            }
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.primaryText)
            .padding(.leading, Theme.Spacing.small)
            .accessibilityElement(children: .combine)
        }
    }

    static func font(forHeading level: Int) -> Font {
        switch level {
        case 1: Theme.Typography.legalTitle
        case 2: Theme.Typography.legalSection
        default: Theme.Typography.legalSubsection
        }
    }
}

#if DEBUG
extension LegalDocumentUiState {
    static let previewLoaded = LegalDocumentUiState.loaded(
        document: .privacyPolicy,
        blocks: [
            .heading(level: 1, text: "Privacy Policy"),
            .paragraph("Effective date: October 5, 2026"),
            .heading(level: 2, text: "Information the app uses"),
            .paragraph("The app works on your device."),
            .bullet("Precise or approximate location while the app is open."),
            .bullet("Background location, only if you choose to grant it."),
            .heading(level: 3, text: "Retention"),
            .paragraph("Data stays on your device until you delete it."),
        ]
    )
}

#Preview("Light") {
    NavigationStack { LegalDocumentContentView(uiState: .previewLoaded) }
}

#Preview("Dark") {
    NavigationStack { LegalDocumentContentView(uiState: .previewLoaded) }
        .preferredColorScheme(.dark)
}

#Preview("AX5") {
    NavigationStack { LegalDocumentContentView(uiState: .previewLoaded) }
        .dynamicTypeSize(.accessibility5)
}

#Preview("Light, unavailable") {
    LegalDocumentContentView(uiState: .unavailable)
}

#Preview("Dark, loading") {
    LegalDocumentContentView(uiState: .loading).preferredColorScheme(.dark)
}
#endif
