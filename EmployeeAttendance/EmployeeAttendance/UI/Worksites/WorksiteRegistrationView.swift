import SwiftUI

/// Container for the "Add Worksite" form (W3). `onSaved` pops the screen once the worksite is
/// registered. It also announces changes the user cannot see while using VoiceOver (WCAG 4.1.3):
/// capture status, field errors, and how many suggestions appeared.
struct WorksiteRegistrationView: View {
    let viewModel: WorksiteRegistrationViewModel
    let onSaved: () -> Void

    var body: some View {
        WorksiteRegistrationContentView(
            uiState: viewModel.uiState,
            onNameChange: viewModel.onNameChange,
            onRadiusChange: viewModel.onRadiusOptionChange,
            onModeChange: viewModel.onCaptureModeChange,
            onAddressChange: viewModel.onAddressChange,
            onSuggestionSelected: viewModel.onSuggestionSelected,
            onCaptureCurrent: viewModel.onCaptureCurrent,
            onFindAddress: viewModel.onFindAddress,
            onSave: viewModel.onSave
        )
        .navigationTitle(Text(LocalizedStringResource("worksites.registration.title")))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: viewModel.onDisappear)
        .onChange(of: viewModel.uiState.saved) { _, saved in
            if saved { onSaved() }
        }
        .onChange(of: viewModel.uiState.status) { _, status in
            announce(status)
        }
        .onChange(of: viewModel.uiState.fieldErrors) { old, new in
            // Only errors that just appeared: an edit that clears one needs no announcement.
            // One announcement: VoiceOver reads only the last of several posted at once.
            let added = [RegistrationField.name, .address, .location].filter { new.contains($0) && !old.contains($0) }
            if !added.isEmpty {
                AccessibilityNotification.Announcement(added.map { String(localized: $0.message) }.joined(separator: " ")).post()
            }
        }
        .onChange(of: viewModel.uiState.suggestions.count) { _, count in
            if count > 0 { post(LocalizedStringResource("worksites.suggestions.available \(count)")) }
        }
    }

    private func announce(_ status: CaptureStatus) {
        switch status {
        case .idle: break
        case .working:
            post(viewModel.uiState.captureMode == .current
                 ? LocalizedStringResource("worksites.status.capturing")
                 : LocalizedStringResource("worksites.status.geocoding"))
        case .failed(let error): post(error.message)
        }
    }

    private func post(_ message: LocalizedStringResource) {
        AccessibilityNotification.Announcement(String(localized: message)).post()
    }
}
