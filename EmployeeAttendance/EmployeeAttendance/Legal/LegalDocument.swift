import Foundation

/// The support contact, in ONE place. Settings' Contact Support row and the legal documents use it.
nonisolated enum SupportContact {
    static let email = "jaustinjr.connect@gmail.com"

    /// `mailto:` link for the support address, or `nil` if it cannot be built. A caller hides the Contact
    /// Support row when it is `nil`.
    static var mailtoURL: URL? {
        URL(string: "mailto:\(email)")
    }
}

/// Every legal document the app ships, in the order Settings' Legal section lists them (parity: Android
/// `LegalDocument`). The registry is `LegalDocument.all`: adding a document is a new entry here plus a
/// markdown file under `Resources/Legal/`, and the Settings row, navigation, and loading pick it up.
///
/// The text is a bundle resource, not a string-catalog entry, so it stays one reviewable file per document
/// in the subset `LegalText.parse` understands.
///
/// `id` is what the navigation route carries. It is stable, so renaming or reordering entries cannot
/// break a restored navigation path. Never change an existing id.
///
/// ### String keys (for the String Catalog)
///
/// | Key | English value |
/// | --- | --- |
/// | `legal.privacyPolicy.title` | `Privacy Policy` |
/// | `legal.privacyPolicy.summary` | `How Employee Attendance uses and protects your information.` |
/// | `legal.support.title` | `Help and Support` |
/// | `legal.support.summary` | `Location permissions, automatic clock in, and how to reach us.` |
nonisolated struct LegalDocument: Sendable, Equatable, Identifiable {
    /// Stable route argument.
    let id: String
    /// The Settings row's title.
    let title: LocalizedStringResource
    /// The Settings row's one-line description.
    let summary: LocalizedStringResource
    /// The bundle resource name, without the `.md` extension. It lives in `Resources/Legal/`.
    let resourceName: String

    static let privacyPolicy = LegalDocument(
        id: "privacy-policy",
        title: LocalizedStringResource("legal.privacyPolicy.title", defaultValue: "Privacy Policy"),
        summary: LocalizedStringResource(
            "legal.privacyPolicy.summary",
            defaultValue: "How Employee Attendance uses and protects your information."
        ),
        resourceName: "privacy_policy"
    )

    static let support = LegalDocument(
        id: "support",
        title: LocalizedStringResource("legal.support.title", defaultValue: "Help and Support"),
        summary: LocalizedStringResource(
            "legal.support.summary",
            defaultValue: "Location permissions, automatic clock in, and how to reach us."
        ),
        resourceName: "support"
    )

    /// Every shipped document, in display order.
    static let all: [LegalDocument] = [.privacyPolicy, .support]

    /// The document whose `id` is `id`, or `nil` if no shipped document has it.
    static func document(withId id: String?) -> LegalDocument? {
        all.first { $0.id == id }
    }

    static func == (lhs: LegalDocument, rhs: LegalDocument) -> Bool { lhs.id == rhs.id }
}
