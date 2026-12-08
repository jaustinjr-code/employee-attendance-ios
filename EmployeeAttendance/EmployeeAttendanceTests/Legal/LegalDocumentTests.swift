import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct LegalDocumentTests {
    /// The app bundle. Hosted unit tests run inside the app, but `Bundle.main` is explicit about it.
    private let source = BundleLegalDocumentSource(bundle: Bundle(for: DefaultAppContainer.self))

    @Test func idsAreUnique() {
        let ids = LegalDocument.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func everyDocumentResolvesFromItsOwnId() {
        for document in LegalDocument.all {
            #expect(LegalDocument.document(withId: document.id) == document)
        }
    }

    @Test func anUnknownOrMissingIdResolvesToNothing() {
        #expect(LegalDocument.document(withId: "not-a-document") == nil)
        #expect(LegalDocument.document(withId: nil) == nil)
    }

    @Test func theRegistryListsThePrivacyPolicyThenSupport() {
        #expect(LegalDocument.all == [.privacyPolicy, .support])
    }

    @Test func everyDocumentIsInTheBundleAndOpensWithAnH1AndAnEffectiveDate() throws {
        for document in LegalDocument.all {
            let text = try source.text(for: document)
            let blocks = LegalText.parse(text)
            guard case let .heading(level, title)? = blocks.first else {
                Issue.record("\(document.id) does not start with a heading")
                continue
            }
            #expect(level == 1, "\(document.id) must start with a level-1 heading")
            #expect(!title.isEmpty)
            guard case let .paragraph(date)? = blocks.dropFirst().first else {
                Issue.record("\(document.id) has no effective date under its title")
                continue
            }
            #expect(date == "Effective date: 2026-12-04")
        }
    }

    @Test func aMissingDocumentThrowsUnavailable() {
        let missing = LegalDocument(
            id: "gone", title: "Gone", summary: "Gone", resourceName: "does_not_exist"
        )
        #expect(throws: LegalDocumentError.unavailable(id: "gone")) { try source.text(for: missing) }
    }

    @Test func theFakeSourceThrowsForAnUnlistedDocument() {
        let fake = FakeLegalDocumentSource(texts: [LegalDocument.support.id: "# Help"])
        #expect((try? fake.text(for: .support)) == "# Help")
        #expect(throws: LegalDocumentError.unavailable(id: "privacy-policy")) { try fake.text(for: .privacyPolicy) }
    }

    @Test func theSupportEmailIsWrittenOnceAndBuildsAMailtoLink() throws {
        #expect(SupportContact.email == "jaustinjr.connect@gmail.com")
        #expect(SupportContact.mailtoURL?.absoluteString == "mailto:jaustinjr.connect@gmail.com")
        #expect(try source.text(for: .privacyPolicy).contains("Apple Maps"))
        // The documents quote the same address.
        for document in LegalDocument.all {
            #expect(try source.text(for: document).contains(SupportContact.email))
        }
    }

    @Test func thePrivacyPolicyStatesWhatEraseAllRemovesAndKeeps() throws {
        let text = try source.text(for: .privacyPolicy)
        #expect(text.contains("Delete All Data"))
        #expect(text.contains("\"Always\" access"))
    }
}
