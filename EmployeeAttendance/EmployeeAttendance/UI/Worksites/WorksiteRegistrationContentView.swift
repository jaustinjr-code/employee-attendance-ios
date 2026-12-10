import SwiftUI

/// The "Add Worksite" form, stateless: it renders `uiState` and reports edits and taps through
/// closures. Field errors appear only after a save attempt, so the form never scolds before the user
/// has finished.
struct WorksiteRegistrationContentView: View {
    let uiState: WorksiteRegistrationUiState
    let onNameChange: (String) -> Void
    let onRadiusChange: (RadiusOption) -> Void
    let onModeChange: (CaptureMode) -> Void
    let onAddressChange: (String) -> Void
    let onSuggestionSelected: (AddressSuggestion) -> Void
    let onCaptureCurrent: () -> Void
    let onFindAddress: () -> Void
    let onSave: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.large) {
                nameField
                radiusPicker
                modeSection
                statusArea
                if uiState.locationError {
                    errorText(RegistrationField.location.message, id: AccessibilityID.Registration.locationError)
                }
                saveButton
            }
            .padding(Theme.Spacing.large)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.Palette.background)
    }

    // MARK: Fields

    private var nameField: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.tiny) {
            fieldLabel("worksites.field.name")
            TextField(
                text: Binding(get: { uiState.name }, set: { onNameChange($0) }),
                prompt: Text(LocalizedStringResource("worksites.field.name.prompt"))
            ) {
                Text(LocalizedStringResource("worksites.field.name"))
            }
            .textFieldStyle(.roundedBorder)
            .textInputAutocapitalization(.words)
            .submitLabel(.done)
            .frame(minHeight: Theme.Size.minTapTarget)
            .accessibilityIdentifier(AccessibilityID.Registration.nameField)
            if uiState.nameError {
                errorText(RegistrationField.name.message, id: AccessibilityID.Registration.nameError)
            }
        }
    }

    private var radiusPicker: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.tiny) {
            AdaptiveStack(verticalAlignment: .center) {
                fieldLabel("worksites.field.radius")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Picker(selection: Binding(get: { uiState.radiusOption }, set: { onRadiusChange($0) })) {
                    ForEach(RadiusOption.allCases, id: \.self) { option in
                        Text(option.label).tag(option)
                    }
                } label: {
                    Text(LocalizedStringResource("worksites.field.radius"))
                }
                .pickerStyle(.menu)
                .frame(minHeight: Theme.Size.minTapTarget)
                .accessibilityIdentifier(AccessibilityID.Registration.radiusPicker)
            }
            Text(uiState.radiusOption.helper)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.secondaryText)
        }
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            fieldLabel("worksites.field.mode")
            Picker(selection: Binding(get: { uiState.captureMode }, set: { onModeChange($0) })) {
                Text(LocalizedStringResource("worksites.mode.current")).tag(CaptureMode.current)
                Text(LocalizedStringResource("worksites.mode.address")).tag(CaptureMode.address)
            } label: {
                Text(LocalizedStringResource("worksites.field.mode"))
            }
            .pickerStyle(.segmented)
            .frame(minHeight: Theme.Size.minTapTarget)
            .accessibilityIdentifier(AccessibilityID.Registration.modePicker)

            switch uiState.captureMode {
            case .current: currentSection
            case .address: addressSection
            }
        }
    }

    private var currentSection: some View {
        Button(action: onCaptureCurrent) {
            Text(LocalizedStringResource("worksites.capture.button"))
                .font(Theme.Typography.body)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
        }
        .buttonStyle(.bordered)
        .tint(Theme.Palette.accentText)
        .disabled(uiState.isWorking)
        .accessibilityIdentifier(AccessibilityID.Registration.captureButton)
    }

    private var addressSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            TextField(
                text: Binding(get: { uiState.address }, set: { onAddressChange($0) }),
                prompt: Text(LocalizedStringResource("worksites.field.address.prompt"))
            ) {
                Text(LocalizedStringResource("worksites.field.address"))
            }
            .textFieldStyle(.roundedBorder)
            .textContentType(.fullStreetAddress)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .frame(minHeight: Theme.Size.minTapTarget)
            .accessibilityIdentifier(AccessibilityID.Registration.addressField)
            if uiState.addressError {
                errorText(RegistrationField.address.message, id: AccessibilityID.Registration.addressError)
            } else if uiState.addressNeedsLookup {
                Text(LocalizedStringResource("worksites.address.hint"))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.secondaryText)
            }
            ForEach(Array(uiState.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                suggestionRow(suggestion, index: index)
            }
            Button(action: onFindAddress) {
                Text(LocalizedStringResource("worksites.address.find"))
                    .font(Theme.Typography.body)
                    .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
            }
            .buttonStyle(.bordered)
            .tint(Theme.Palette.accentText)
            .disabled(uiState.isWorking || uiState.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier(AccessibilityID.Registration.findAddressButton)
            // Disclosure: looking up an address is a network call.
            Text(LocalizedStringResource("worksites.address.networkNote"))
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.secondaryText)
        }
    }

    private func suggestionRow(_ suggestion: AddressSuggestion, index: Int) -> some View {
        Button {
            onSuggestionSelected(suggestion)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(suggestion.title)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.primaryText)
                if !suggestion.subtitle.isEmpty {
                    Text(suggestion.subtitle)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.secondaryText)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.medium)
            .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("\(AccessibilityID.Registration.suggestion).\(index)")
    }

    // MARK: Status

    @ViewBuilder
    private var statusArea: some View {
        switch uiState.status {
        case .working:
            HStack(spacing: Theme.Spacing.small) {
                ProgressView()
                    .accessibilityHidden(true) // The text beside it says what is happening.
                Text(uiState.captureMode == .current
                     ? LocalizedStringResource("worksites.status.capturing")
                     : LocalizedStringResource("worksites.status.geocoding"))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.primaryText)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(AccessibilityID.Registration.status)
        case .failed(let error):
            Label {
                Text(error.message)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.errorText)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.Palette.errorText)
                    .accessibilityHidden(true) // Decorative: the message carries the meaning.
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(AccessibilityID.Registration.status)
        case .idle:
            if uiState.hasCoordinates { confirmation }
        }
    }

    /// Non-interactive confirmation of the captured location: the address, not raw coordinates, and
    /// for a current-location capture the fix accuracy, so the user can decide whether to retry.
    private var confirmation: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.tiny) {
            Label {
                Text(LocalizedStringResource("worksites.confirmation.title"))
                    .font(Theme.Typography.rowTitle)
                    .foregroundStyle(Theme.Palette.primaryText)
            } icon: {
                Image(systemName: "mappin.circle.fill")
                    .foregroundStyle(Theme.Palette.accentText)
                    .accessibilityHidden(true) // Decorative: the title carries the meaning.
            }
            Group {
                if let resolved = uiState.resolvedAddress {
                    Text(resolved)
                } else {
                    Text(LocalizedStringResource("worksites.confirmation.captured"))
                }
            }
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.primaryText)
            if let accuracy = uiState.capturedAccuracyMeters {
                Text(LocalizedStringResource("worksites.confirmation.accuracy \(DistanceFormatter.format(meters: accuracy))"))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.secondaryText)
                    .accessibilityIdentifier(AccessibilityID.Registration.accuracy)
            }
        }
        .padding(Theme.Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Palette.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Registration.confirmation)
    }

    private var saveButton: some View {
        // Enabled (except mid-capture) so tapping it with an incomplete form reveals the field errors
        // instead of looking inert.
        Button(action: onSave) {
            Text(LocalizedStringResource("worksites.save.button"))
                .font(Theme.Typography.button)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.Palette.accent)
        .foregroundStyle(Theme.Palette.onAccent)
        .disabled(uiState.isWorking)
        .accessibilityIdentifier(AccessibilityID.Registration.saveButton)
    }

    // MARK: Pieces

    private func fieldLabel(_ key: LocalizedStringResource) -> some View {
        Text(key)
            .font(Theme.Typography.rowTitle)
            .foregroundStyle(Theme.Palette.primaryText)
            .accessibilityHidden(true) // The field's own label says the same.
    }

    private func errorText(_ key: LocalizedStringResource, id: String) -> some View {
        Label {
            Text(key)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.errorText)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Theme.Palette.errorText)
                .accessibilityHidden(true) // Decorative: the message carries the meaning.
        }
        .accessibilityIdentifier(id)
    }
}

#if DEBUG
private extension WorksiteRegistrationUiState {
    static let previewEmpty = WorksiteRegistrationUiState()

    static let previewCaptured = WorksiteRegistrationUiState(
        name: "Downtown Office", latitude: 37.7749, longitude: -122.4194,
        resolvedAddress: "123 Market St, San Francisco", capturedAccuracyMeters: 12
    )

    static let previewAddress = WorksiteRegistrationUiState(
        name: "Warehouse", captureMode: .address, address: "100 Test",
        suggestions: [AddressSuggestion(id: "1", title: "100 Test Street", subtitle: "Springfield")]
    )

    static let previewErrors = WorksiteRegistrationUiState(
        captureMode: .address, fieldErrors: [.name, .address, .location]
    )

    static let previewFailed = WorksiteRegistrationUiState(status: .failed(.captureTimeout))
}

private func registrationPreview(_ state: WorksiteRegistrationUiState) -> some View {
    NavigationStack {
        WorksiteRegistrationContentView(
            uiState: state, onNameChange: { _ in }, onRadiusChange: { _ in }, onModeChange: { _ in },
            onAddressChange: { _ in }, onSuggestionSelected: { _ in }, onCaptureCurrent: {},
            onFindAddress: {}, onSave: {}
        )
    }
}

#Preview("Light") { registrationPreview(.previewCaptured) }
#Preview("Dark") { registrationPreview(.previewCaptured).preferredColorScheme(.dark) }
#Preview("Light, address") { registrationPreview(.previewAddress) }
#Preview("Dark, errors") { registrationPreview(.previewErrors).preferredColorScheme(.dark) }
#Preview("Light, failed") { registrationPreview(.previewFailed) }
#Preview("AX5") {
    registrationPreview(.previewCaptured).dynamicTypeSize(.accessibility5)
}
#Preview("Dark, large text") {
    registrationPreview(.previewCaptured).dynamicTypeSize(.accessibility3).preferredColorScheme(.dark)
}
#endif
