import Foundation

/// What the legal document screen shows.
enum LegalDocumentUiState: Equatable {
    case loading
    case loaded(document: LegalDocument, blocks: [LegalBlock])
    /// The id names no shipped document, or its text could not be read.
    case unavailable
}
