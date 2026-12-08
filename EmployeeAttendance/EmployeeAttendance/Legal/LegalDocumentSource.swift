import Foundation

/// Why a document's text could not be read.
nonisolated enum LegalDocumentError: Error, Equatable {
    /// The resource is missing from the bundle or its bytes are not readable UTF-8.
    case unavailable(id: String)
}

/// Reads a `LegalDocument`'s raw text. The seam over `Bundle`, so loading is testable.
///
/// ### Contract (for fakes)
/// `text(for:)` is synchronous and main-actor isolated (the files are small). It returns the document's
/// markdown, or THROWS `LegalDocumentError.unavailable` when it cannot be read. It never returns an empty
/// string for a missing document. A caller shows an "unavailable" state for the error.
protocol LegalDocumentSource: AnyObject {
    func text(for document: LegalDocument) throws(LegalDocumentError) -> String
}

/// `LegalDocumentSource` over the app bundle. Looks for `<resourceName>.md` at the bundle root, where
/// synchronized resource folders copy files, and then in a `Legal` subdirectory.
final class BundleLegalDocumentSource: LegalDocumentSource {
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func text(for document: LegalDocument) throws(LegalDocumentError) -> String {
        let url = bundle.url(forResource: document.resourceName, withExtension: "md")
            ?? bundle.url(forResource: document.resourceName, withExtension: "md", subdirectory: "Legal")
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw .unavailable(id: document.id)
        }
        return text
    }
}
