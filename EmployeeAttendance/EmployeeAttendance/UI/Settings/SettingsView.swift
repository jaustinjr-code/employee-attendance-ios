import SwiftUI

/// Container for the settings screen (S1 to S3). `RootView` builds the view model for this destination.
/// It also announces the delete result, which appears below the fold at large text sizes.
struct SettingsView: View {
    let viewModel: SettingsViewModel
    let onOpenLegalDocument: (String) -> Void
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SettingsContentView(
            uiState: viewModel.uiState,
            onPreferenceSelected: viewModel.onPreferenceSelected,
            onReverseGeocodeChanged: viewModel.onReverseGeocodeChanged,
            onDeleteTapped: viewModel.onDeleteTapped,
            onDeleteConfirmed: viewModel.onDeleteConfirmed,
            onDeleteCancelled: viewModel.onDeleteCancelled,
            onOpenLegalDocument: onOpenLegalDocument
        )
        .navigationTitle(Text(LocalizedStringResource("settings.title")))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: viewModel.refreshNotificationAuthorization)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.refreshNotificationAuthorization() }
        }
        .onChange(of: viewModel.uiState.deleteStatus) { _, status in
            if status == .deleted {
                AccessibilityNotification.Announcement(String(localized: "settings.data.deleted")).post()
            }
        }
    }
}
