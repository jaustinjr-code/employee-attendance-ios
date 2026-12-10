import SwiftUI
import UIKit

/// Presents the location permission dialogs from `LocationPermissionViewModel` and keeps the
/// authorization fresh across scene changes. Apply it once, high in the hierarchy (`RootView`).
///
/// This is the one view that may leave the app: it opens the Settings page when the view model
/// reports `.openSettings` (overview section 2, the deliberate exception). It reads only the view
/// model's UI state, never a repository.
struct LocationPermissionHost: ViewModifier {
    let viewModel: LocationPermissionViewModel
    /// Hold the dialog back (the launch intro is playing). It shows as soon as this turns false.
    let isHeld: Bool
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .locationPermissionDialogs(
                content: isHeld ? nil : viewModel.uiState.dialog,
                onConfirm: { prompt in
                    if viewModel.onPromptConfirmed(prompt) == .openSettings { openSettings() }
                },
                onDismiss: viewModel.onPromptDismissed
            )
            // The user can change access in Settings while the app is backgrounded, so re-read on
            // every return to the foreground (P8). The delegate push covers changes while active.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { viewModel.onSceneBecameActive() }
            }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

extension View {
    func locationPermissionHost(viewModel: LocationPermissionViewModel, isHeld: Bool = false) -> some View {
        modifier(LocationPermissionHost(viewModel: viewModel, isHeld: isHeld))
    }
}
