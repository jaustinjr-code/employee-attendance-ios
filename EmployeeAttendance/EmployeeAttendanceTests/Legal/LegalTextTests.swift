import Foundation
import Testing
@testable import EmployeeAttendance

struct LegalTextTests {
    @Test func headingsBulletsAndParagraphsAreRecognised() {
        let source = """
        # Title

        Intro paragraph.

        ## Section

        ### Subsection

        - first
        * second
        """

        #expect(LegalText.parse(source) == [
            .heading(level: 1, text: "Title"),
            .paragraph("Intro paragraph."),
            .heading(level: 2, text: "Section"),
            .heading(level: 3, text: "Subsection"),
            .bullet("first"),
            .bullet("second"),
        ])
    }

    @Test func hardWrappedLinesJoinIntoOneParagraphOrBullet() {
        let source = """
        A paragraph that
        wraps across lines.
        - a bullet that
          continues here
        Next line after a bullet continues it too.
        """

        #expect(LegalText.parse(source) == [
            .paragraph("A paragraph that wraps across lines."),
            .bullet("a bullet that continues here Next line after a bullet continues it too."),
        ])
    }

    @Test func aBlankLineEndsAParagraph() {
        #expect(LegalText.parse("one\n\n\ntwo\n") == [.paragraph("one"), .paragraph("two")])
    }

    @Test func aHeadingDirectlyAfterTextEndsTheParagraph() {
        #expect(LegalText.parse("text\n## Next") == [.paragraph("text"), .heading(level: 2, text: "Next")])
    }

    @Test func unsupportedMarkupIsKeptVerbatimRatherThanDropped() {
        #expect(LegalText.parse("#### Deep **bold** 1. numbered") == [.paragraph("#### Deep **bold** 1. numbered")])
    }

    @Test func markersWithoutAFollowingSpaceAreText() {
        #expect(LegalText.parse("#hashtag\n-dash") == [.paragraph("#hashtag -dash")])
    }

    @Test func emptyInputYieldsNoBlocks() {
        #expect(LegalText.parse("").isEmpty)
        #expect(LegalText.parse("\n  \n").isEmpty)
    }

    @Test func windowsLineEndingsParseLikeUnixOnes() {
        #expect(LegalText.parse("# T\r\n\r\ntext\r\n- b\r\n") == [.heading(level: 1, text: "T"), .paragraph("text"), .bullet("b")])
    }

    @Test func aHardWrappedParagraphWithWindowsLineEndingsJoinsIntoOne() {
        // A CRLF must not count as two line breaks (a blank line), or the paragraph would split.
        #expect(LegalText.parse("# T\r\n\r\nA paragraph that\r\nwraps across lines.\r\n- bullet that\r\n  continues\r\n") == [
            .heading(level: 1, text: "T"),
            .paragraph("A paragraph that wraps across lines."),
            .bullet("bullet that continues"),
        ])
    }

    @Test func aLoneMarkerWithNoTextIsLiteral() {
        #expect(LegalText.parse("-\n#") == [.paragraph("- #")])
    }
}
