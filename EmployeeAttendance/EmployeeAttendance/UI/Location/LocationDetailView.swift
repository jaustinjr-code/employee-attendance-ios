import SwiftUI

/// Container for the location detail screen (F6). The view model is the one `RootView` shares with the
/// attendance screen, so opening this screen starts no second collector.
struct LocationDetailView: View {
    let viewModel: LocationViewModel
    let onManageWorksites: () -> Void

    var body: some View {
        LocationDetailContentView(uiState: viewModel.uiState, onManageWorksites: onManageWorksites)
            .navigationTitle(Text(LocalizedStringResource("location.detail.title")))
            .navigationBarTitleDisplayMode(.inline)
    }
}
