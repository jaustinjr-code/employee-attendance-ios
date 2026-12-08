import Foundation
@testable import EmployeeAttendance

/// A `LegalDocumentSource` over a dictionary of ids to text. A document not listed throws, as the contract
/// says.
@MainActor final class FakeLegalDocumentSource: LegalDocumentSource {
    var texts: [String: String]
    private(set) var requestedIds: [String] = []

    init(texts: [String: String] = [:]) {
        self.texts = texts
    }

    func text(for document: LegalDocument) throws(LegalDocumentError) -> String {
        requestedIds.append(document.id)
        guard let text = texts[document.id] else { throw .unavailable(id: document.id) }
        return text
    }
}
