import SwiftUI

/// The settings screen, stateless: the clock notification preference (S1), the reverse-geocode toggle
/// (S2), "Delete all data" behind a destructive confirmation (S3), and a Legal section: one row per
/// shipped document (privacy policy, support) and Contact Support, which opens the mail app.
struct SettingsContentView: View {
    let uiState: SettingsUiState
    let onPreferenceSelected: (ClockNotificationPreference) -> Void
    let onReverseGeocodeChanged: (Bool) -> Void
    let onDeleteTapped: () -> Void
    let onDeleteConfirmed: () -> Void
    let onDeleteCancelled: () -> Void
    let onOpenLegalDocument: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.large) {
                behaviorSection
                privacySection
                dataSection
                legalSection
            }
            .padding(Theme.Spacing.large)
        }
        .background(Theme.Palette.background)
        .alert(
            Text(LocalizedStringResource("settings.data.confirmTitle")),
            isPresented: Binding(get: { uiState.isConfirmingDelete }, set: { if !$0 { onDeleteCancelled() } })
        ) {
            Button(role: .cancel, action: onDeleteCancelled) {
                Text(LocalizedStringResource("settings.data.cancel"))
            }
            .accessibilityIdentifier(AccessibilityID.Settings.deleteCancel)
            Button(role: .destructive, action: onDeleteConfirmed) {
                Text(LocalizedStringResource("settings.data.deleteAll"))
            }
            .accessibilityIdentifier(AccessibilityID.Settings.deleteConfirm)
        } message: {
            Text(LocalizedStringResource("settings.data.confirmMessage"))
        }
    }

    // MARK: Sections

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            header("settings.clockBehavior.title")
            Text(LocalizedStringResource("settings.clockBehavior.subtitle"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.secondaryText)
            VStack(spacing: 0) {
                ForEach(ClockNotificationPreference.allCases, id: \.self) { preference in
                    preferenceRow(preference)
                    if preference == .confirm, uiState.showsConfirmNeedsNotificationsNote {
                        confirmNeedsNotificationsNote
                    }
                }
            }
            .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
    }

    /// Under the confirm row: it records nothing unless the user can see the notification to confirm.
    private var confirmNeedsNotificationsNote: some View {
        Label {
            Text(LocalizedStringResource("settings.behavior.confirm.needsNotifications"))
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.errorText)
                .frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            Image(systemName: "bell.slash")
                .foregroundStyle(Theme.Palette.errorText)
                .accessibilityHidden(true) // Decorative: the note text carries the meaning.
        }
        .padding(.horizontal, Theme.Spacing.medium)
        .padding(.bottom, Theme.Spacing.medium)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.Settings.confirmNeedsNotificationsNote)
    }

    private func preferenceRow(_ preference: ClockNotificationPreference) -> some View {
        let selected = preference == uiState.preference
        return Button {
            onPreferenceSelected(preference)
        } label: {
            HStack(alignment: .top, spacing: Theme.Spacing.medium) {
                // A filled dot versus an empty ring, so selection is never color alone.
                Image(systemName: selected ? "circle.inset.filled" : "circle")
                    .foregroundStyle(Theme.Palette.accentText)
                    .accessibilityHidden(true) // Decorative: the selected trait carries the state.
                VStack(alignment: .leading, spacing: Theme.Spacing.tiny) {
                    Text(preference.title)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.Palette.primaryText)
                    Text(preference.explanation)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.secondaryText)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.medium)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(preference.accessibilityIdentifier)
    }

    private var privacySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            header("settings.privacy.title")
            Toggle(isOn: Binding(get: { uiState.reverseGeocodeEnabled }, set: { onReverseGeocodeChanged($0) })) {
                VStack(alignment: .leading, spacing: Theme.Spacing.tiny) {
                    Text(LocalizedStringResource("settings.reverseGeocode.title"))
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.Palette.primaryText)
                    Text(LocalizedStringResource("settings.reverseGeocode.desc"))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.secondaryText)
                }
            }
            .tint(Theme.Palette.accent)
            .padding(Theme.Spacing.medium)
            .frame(minHeight: Theme.Size.minTapTarget)
            .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .accessibilityIdentifier(AccessibilityID.Settings.reverseGeocodeToggle)
        }
    }

    /// One row per shipped document, then Contact Support (which opens the user's mail app).
    private var legalSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            header("settings.legal.title")
            VStack(spacing: 0) {
                ForEach(LegalDocument.all) { document in
                    Button { onOpenLegalDocument(document.id) } label: {
                        HStack(spacing: Theme.Spacing.medium) {
                            VStack(alignment: .leading, spacing: Theme.Spacing.tiny) {
                                Text(document.title)
                                    .font(Theme.Typography.body)
                                    .foregroundStyle(Theme.Palette.primaryText)
                                Text(document.summary)
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(Theme.Palette.secondaryText)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Theme.Palette.secondaryText)
                                .accessibilityHidden(true) // Decorative: the button trait says it opens something.
                        }
                        .padding(Theme.Spacing.medium)
                        .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(AccessibilityID.Settings.legalPrefix + document.id)
                }
                if let mailto = SupportContact.mailtoURL {
                    Link(destination: mailto) {
                        Label {
                            VStack(alignment: .leading, spacing: Theme.Spacing.tiny) {
                                Text(LocalizedStringResource("settings.support.contact"))
                                    .font(Theme.Typography.body)
                                    .foregroundStyle(Theme.Palette.accentText)
                                Text(SupportContact.email)
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(Theme.Palette.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "envelope")
                                .foregroundStyle(Theme.Palette.accentText)
                                .accessibilityHidden(true) // Decorative: the title carries the meaning.
                        }
                        .padding(Theme.Spacing.medium)
                        .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget, alignment: .leading)
                    }
                    .accessibilityIdentifier(AccessibilityID.Settings.contactSupport)
                }
            }
            .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
    }

    private var dataSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            header("settings.data.title")
            Text(LocalizedStringResource("settings.data.summary"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.secondaryText)
            Button(action: onDeleteTapped) {
                Text(LocalizedStringResource("settings.data.deleteAll"))
                    .font(Theme.Typography.button)
                    .foregroundStyle(Theme.Palette.errorText)
                    .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
            }
            .buttonStyle(.bordered)
            .disabled(uiState.isDeleting)
            .accessibilityIdentifier(AccessibilityID.Settings.deleteAll)
            deleteResult
        }
    }

    @ViewBuilder
    private var deleteResult: some View {
        switch uiState.deleteStatus {
        case .idle:
            EmptyView()
        case .deleting:
            HStack(spacing: Theme.Spacing.small) {
                ProgressView()
                    .accessibilityHidden(true) // The text beside it says what is happening.
                Text(LocalizedStringResource("settings.data.deleting"))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.primaryText)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(AccessibilityID.Settings.deleteResult)
        case .deleted:
            Label {
                Text(LocalizedStringResource("settings.data.deleted"))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.primaryText)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.Palette.accentText)
                    .accessibilityHidden(true) // Decorative: the message carries the meaning.
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(AccessibilityID.Settings.deleteResult)
        }
    }

    private func header(_ key: LocalizedStringResource) -> some View {
        Text(key)
            .font(Theme.Typography.screenTitle)
            .foregroundStyle(Theme.Palette.primaryText)
            .accessibilityAddTraits(.isHeader)
    }
}

#if DEBUG
private func settingsPreview(_ state: SettingsUiState) -> some View {
    NavigationStack {
        SettingsContentView(
            uiState: state, onPreferenceSelected: { _ in }, onReverseGeocodeChanged: { _ in },
            onDeleteTapped: {}, onDeleteConfirmed: {}, onDeleteCancelled: {}, onOpenLegalDocument: { _ in }
        )
    }
}

#Preview("Light") { settingsPreview(SettingsUiState()) }
#Preview("Dark") { settingsPreview(SettingsUiState(preference: .confirm, reverseGeocodeEnabled: false)).preferredColorScheme(.dark) }
#Preview("Dark, notifications off") {
    settingsPreview(SettingsUiState(preference: .confirm, notificationsAuthorized: false)).preferredColorScheme(.dark)
}
#Preview("Light, notifications off") {
    settingsPreview(SettingsUiState(preference: .confirm, notificationsAuthorized: false))
}
#Preview("Dark, deleted") {
    settingsPreview(SettingsUiState(deleteStatus: .deleted)).preferredColorScheme(.dark)
}
#Preview("Large text") { settingsPreview(SettingsUiState()).dynamicTypeSize(.accessibility3) }
#endif
