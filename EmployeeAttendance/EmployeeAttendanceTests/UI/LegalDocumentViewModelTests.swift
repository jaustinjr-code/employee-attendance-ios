import Testing
@testable import EmployeeAttendance

@MainActor
struct LegalDocumentViewModelTests {
    private let markdown = """
    # Privacy Policy

    Effective today.

    ## Data

    - Location
    """

    @Test func startsLoadingThenShowsTheParsedBlocks() async {
        let source = FakeLegalDocumentSource(texts: ["privacy-policy": markdown])
        let viewModel = LegalDocumentViewModel(documentId: "privacy-policy", source: source)
        #expect(viewModel.uiState == .loading)
        await settle { viewModel.uiState != .loading }
        #expect(viewModel.uiState == .loaded(document: .privacyPolicy, blocks: [
            .heading(level: 1, text: "Privacy Policy"),
            .paragraph("Effective today."),
            .heading(level: 2, text: "Data"),
            .bullet("Location"),
        ]))
        #expect(source.requestedIds == ["privacy-policy"])
    }

    @Test func anUnreadableDocumentIsUnavailable() async {
        let viewModel = LegalDocumentViewModel(documentId: "privacy-policy", source: FakeLegalDocumentSource())
        await settle { viewModel.uiState != .loading }
        #expect(viewModel.uiState == .unavailable)
    }

    @Test func anUnknownIdIsUnavailableAndReadsNothing() {
        let source = FakeLegalDocumentSource(texts: ["nope": "x"])
        let viewModel = LegalDocumentViewModel(documentId: "nope", source: source)
        #expect(viewModel.uiState == .unavailable)
        #expect(source.requestedIds.isEmpty)
    }

    @Test func aMissingIdIsUnavailable() {
        #expect(LegalDocumentViewModel(documentId: nil, source: FakeLegalDocumentSource()).uiState == .unavailable)
    }

    @Test func everyShippedDocumentLoadsFromTheBundle() async {
        for document in LegalDocument.all {
            let viewModel = LegalDocumentViewModel(documentId: document.id, source: BundleLegalDocumentSource())
            await settle { viewModel.uiState != .loading }
            guard case .loaded(_, let blocks) = viewModel.uiState else {
                Issue.record("\(document.id) did not load")
                continue
            }
            #expect(!blocks.isEmpty)
        }
    }

    @Test func releasesViewModelWhenDropped() {
        weak var weakViewModel: LegalDocumentViewModel?
        do {
            let viewModel = LegalDocumentViewModel(documentId: "privacy-policy", source: FakeLegalDocumentSource())
            weakViewModel = viewModel
        }
        #expect(weakViewModel == nil)
    }
}
