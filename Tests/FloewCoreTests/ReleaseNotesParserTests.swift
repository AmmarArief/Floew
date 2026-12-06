import XCTest
@testable import FloewCore

final class ReleaseNotesParserTests: XCTestCase {
    func testParsesStructuredGitHubMarkdownSections() {
        let markdown = """
        ## Summary
        Faster workspace launching and smoother window snapping on macOS 26.

        ## Added
        - Live English and Bahasa Indonesia language switcher.
        - **Blue menu bar indicator** when a new Floew update is ready.

        ## Changed
        * Simplified the menu bar popover into 3 clear tabs.

        ## Fixed
        - Fixed Settings sidebar alignment across all tabs.
        """

        let parsed = ReleaseNotesParser.parse(markdown: markdown)
        XCTAssertEqual(
            parsed.summary,
            "Faster workspace launching and smoother window snapping on macOS 26."
        )
        XCTAssertEqual(parsed.sections.count, 3)
        XCTAssertEqual(parsed.sections[0].kind, .added)
        XCTAssertEqual(parsed.sections[0].title, "ADDED")
        XCTAssertEqual(parsed.sections[0].items, [
            "Live English and Bahasa Indonesia language switcher.",
            "Blue menu bar indicator when a new Floew update is ready.",
        ])
        XCTAssertEqual(parsed.sections[1].kind, .changed)
        XCTAssertEqual(parsed.sections[1].items, [
            "Simplified the menu bar popover into 3 clear tabs.",
        ])
        XCTAssertEqual(parsed.sections[2].kind, .fixed)
        XCTAssertEqual(parsed.sections[2].items, [
            "Fixed Settings sidebar alignment across all tabs.",
        ])
    }

    func testParsesLeadingParagraphAndBulletListWithoutHeadings() {
        let markdown = """
        Small maintenance release with stability fixes.

        - Improves icon rendering on macOS 26 Tahoe.
        - Reduces memory footprint while idle.
        """

        let parsed = ReleaseNotesParser.parse(markdown: markdown)
        XCTAssertEqual(parsed.summary, "Small maintenance release with stability fixes.")
        XCTAssertEqual(parsed.sections.count, 1)
        XCTAssertEqual(parsed.sections[0].kind, .other)
        XCTAssertEqual(parsed.sections[0].items.count, 2)
    }

    func testEmptyOrNilMarkdownProducesEmptyParsedNotes() {
        XCTAssertTrue(ReleaseNotesParser.parse(markdown: nil).isEmpty)
        XCTAssertTrue(ReleaseNotesParser.parse(markdown: "   \n\n  ").isEmpty)
    }
}
