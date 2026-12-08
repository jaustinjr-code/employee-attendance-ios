import SwiftUI

/// Container for the worksite list (W1). The view model is created by `RootView` for this
/// destination. `onAdd` pushes the registration route.
struct WorksitesView: View {
    let viewModel: WorksitesViewModel
    let onAdd: () -> Void

    var body: some View {
        WorksitesContentView(
            uiState: viewModel.uiState,
            onAdd: onAdd,
            onSetActive: viewModel.onSetActive(id:),
            onConfirmSwitchActive: viewModel.onConfirmSwitchActive(id:),
            onDismissSwitch: viewModel.onDismissSwitch,
            onRemove: viewModel.onRemove(id:),
            onConfirmRemove: viewModel.onConfirmRemove(id:),
            onDismissRemove: viewModel.onDismissRemove
        )
        .navigationTitle(Text(LocalizedStringResource("worksites.title")))
        .navigationBarTitleDisplayMode(.inline)
    }
}
