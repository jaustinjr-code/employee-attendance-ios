import Foundation

/// One rendered unit of a legal document.
nonisolated enum LegalBlock: Sendable, Equatable {
    /// A heading. `level` 1 is the document title, 2 a section, 3 a subsection.
    case heading(level: Int, text: String)
    case paragraph(String)
    case bullet(String)
}

/// Parses the small Markdown subset legal documents are written in, with Android's rules
/// (`parseLegalText`): `#`, `##`, `###` headings, `- ` or `* ` bullets, and paragraphs separated by blank
/// lines. Consecutive non-blank lines join into one paragraph (or continue the bullet above them), so the
/// source can be hard-wrapped.
///
/// Anything else (emphasis, links, numbered lists, deeper headings, a marker with no space after it) is
/// kept as LITERAL text. That is deliberate and is why this does not use `AttributedString(markdown:)`:
/// legal wording must reach the reader verbatim, so an unsupported construct should look wrong in review,
/// not silently lose characters.
nonisolated enum LegalText {
    static func parse(_ source: String) -> [LegalBlock] {
        var blocks: [LegalBlock] = []
        // The block being accumulated: lines joined with spaces until a blank line or a new block.
        var pending: String?
        var pendingIsBullet = false

        func flush() {
            if let text = pending?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                blocks.append(pendingIsBullet ? .bullet(text) : .paragraph(text))
            }
            pending = nil
            pendingIsBullet = false
        }

        for rawLine in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                flush()
            } else if let heading = heading(in: line) {
                flush()
                blocks.append(.heading(level: heading.level, text: heading.text))
            } else if let bullet = bullet(in: line) {
                flush()
                pending = bullet
                pendingIsBullet = true
            } else if let current = pending {
                pending = current + " " + line
            } else {
                pending = line
            }
        }
        flush()
        return blocks
    }

    /// `^(#{1,3})\s+(.*)$`: one to three `#`, then whitespace.
    private static func heading(in line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...3).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard let first = rest.first, first.isWhitespace else { return nil }
        let text = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return (hashes, text)
    }

    /// `^[-*]\s+(.*)$`: a dash or star, then whitespace.
    private static func bullet(in line: String) -> String? {
        guard let marker = line.first, marker == "-" || marker == "*" else { return nil }
        let rest = line.dropFirst()
        guard let first = rest.first, first.isWhitespace else { return nil }
        return rest.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
