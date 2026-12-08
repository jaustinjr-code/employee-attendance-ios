import SwiftUI

/// Container for one legal document. The navigation title is the document's title once it is known.
struct LegalDocumentView: View {
    let viewModel: LegalDocumentViewModel

    var body: some View {
        LegalDocumentContentView(uiState: viewModel.uiState)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    private var title: Text {
        if case .loaded(let document, _) = viewModel.uiState { return Text(document.title) }
        return Text(LocalizedStringResource("legal.title.fallback"))
    }
}
