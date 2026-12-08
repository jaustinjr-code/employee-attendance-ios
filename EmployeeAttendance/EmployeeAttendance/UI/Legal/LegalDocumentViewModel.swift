import Foundation
import Observation
import OSLog

/// Loads and parses the legal document a route names. The read is a small synchronous bundle read, but it
/// happens in an owned task so the screen starts in `loading` and the state machine is the same as for any
/// other source (Android parity: `LegalDocumentViewModel`).
@Observable
final class LegalDocumentViewModel {
    private(set) var uiState = LegalDocumentUiState.loading

    @ObservationIgnored private let source: any LegalDocumentSource
    @ObservationIgnored private let logger = AppLog.logger("LegalDocument")
    /// The load in flight. Cancelled in `deinit`.
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    static func make(_ container: AppContainer, documentId: String) -> LegalDocumentViewModel {
        LegalDocumentViewModel(documentId: documentId, source: container.legalDocumentSource)
    }

    init(documentId: String?, source: any LegalDocumentSource) {
        self.source = source
        guard let document = LegalDocument.document(withId: documentId) else {
            logger.warning("no legal document with id \(documentId ?? "nil", privacy: .public)")
            uiState = .unavailable
            return
        }
        loadTask = Task { [weak self] in
            self?.load(document)
        }
    }

    isolated deinit {
        loadTask?.cancel()
    }

    private func load(_ document: LegalDocument) {
        guard !Task.isCancelled else { return }
        do {
            uiState = .loaded(document: document, blocks: LegalText.parse(try source.text(for: document)))
        } catch {
            logger.warning("could not read legal document \(document.id, privacy: .public)")
            uiState = .unavailable
        }
        loadTask = nil
    }
}
