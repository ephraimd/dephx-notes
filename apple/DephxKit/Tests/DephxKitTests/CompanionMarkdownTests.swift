import XCTest
@testable import DephxKit

final class CompanionMarkdownTests: XCTestCase {
    private let id = "9f41e8c0-7a2b-4d19-8b33-112233445566"
    private let created = Date(timeIntervalSince1970: 1_796_634_000) // 2026-12-07T09:00:00Z
    private let updated = Date(timeIntervalSince1970: 1_796_635_200) // 2026-12-07T09:20:00Z

    private var preview: String { ".dephx/notes/\(id)/preview.svg" }

    // MARK: parse

    func testPlainObsidianNoteWithoutFrontmatterIsIgnored() {
        XCTAssertNil(CompanionMarkdown.parse("# Groceries\n\n- milk\n- eggs\n"))
        XCTAssertNil(CompanionMarkdown.parse(""))
    }

    func testFrontmatterWithoutHandwrittenTypeIsIgnored() {
        XCTAssertNil(CompanionMarkdown.parse("---\nid: abc\naliases: [x]\n---\n\nBody\n"))
        XCTAssertNil(CompanionMarkdown.parse("---\nid: abc\ntype: meeting\n---\n"))
    }

    func testHandwrittenTypeWithoutIdIsIgnored() {
        XCTAssertNil(CompanionMarkdown.parse("---\ntype: handwritten\npaper: lined\n---\n"))
        XCTAssertNil(CompanionMarkdown.parse("---\nid:\ntype: handwritten\n---\n"))
    }

    func testUnclosedFrontmatterIsIgnored() {
        XCTAssertNil(CompanionMarkdown.parse("---\nid: abc\ntype: handwritten\n\n# Title\n"))
    }

    func testParseAcceptsQuotesCommentsCRLFAndFractionalDates() {
        let raw = "---\r\nid: \"abc\"\r\ntype: 'handwritten' # set by the app\r\npaper: grid\r\n"
            + "created: 2026-12-07T09:00:00.250Z\r\nupdated: 2026-12-07T10:20:00+01:00\r\n---\r\n"
        let info = CompanionMarkdown.parse(raw)
        XCTAssertEqual(info?.id, "abc")
        XCTAssertEqual(info?.paper, .grid)
        XCTAssertEqual(info?.created?.timeIntervalSince1970 ?? 0, created.timeIntervalSince1970 + 0.25, accuracy: 0.001)
        XCTAssertEqual(info?.updated, updated)
    }

    func testUnknownOrMissingPaperFallsBackToBlank() {
        XCTAssertEqual(CompanionMarkdown.parse("---\nid: a\ntype: handwritten\npaper: hexagon\n---\n")?.paper, .blank)
        XCTAssertEqual(CompanionMarkdown.parse("---\nid: a\ntype: handwritten\n---\n")?.paper, .blank)
    }

    // MARK: make

    func testMakeProducesTheDocumentedShape() {
        let made = CompanionMarkdown.make(id: id, title: "Sprint Ideas", paper: .lined, created: created,
                                          updated: updated, relativePreviewPath: "../" + preview)
        let expected = """
        ---
        id: \(id)
        type: handwritten
        paper: lined
        created: 2026-12-07T09:00:00Z
        updated: 2026-12-07T09:20:00Z
        ---

        # Sprint Ideas

        ![Handwriting](../\(preview))

        <!-- dephx:pasted-text:start -->
        <!-- dephx:pasted-text:end -->

        <!-- dephx:recognized-text:start -->
        <!-- dephx:recognized-text:end -->

        """
        XCTAssertEqual(made, expected)
    }

    func testMakeThenParse() {
        let made = CompanionMarkdown.make(id: id, title: "T", paper: .dotted, created: created,
                                          updated: updated, relativePreviewPath: preview)
        XCTAssertEqual(CompanionMarkdown.parse(made),
                       CompanionInfo(id: id, paper: .dotted, created: created, updated: updated))
    }

    func testMakeKeepsTitleOnOneLine() {
        let made = CompanionMarkdown.make(id: id, title: "Line one\nLine two", paper: .blank, created: created,
                                          updated: updated, relativePreviewPath: preview)
        XCTAssertTrue(made.contains("\n# Line one Line two\n"))
    }

    // MARK: patch

    private let userEdited = """
    ---
    aliases:
      - Sprint
      - Ideas board
    id: old-id
    type: handwritten
    cssclasses: [wide-page]
    paper: lined
    created: 2026-12-07T09:00:00Z
    custom_key: 42
    updated: 2026-12-07T09:20:00Z
    ---

    Some prose the user typed above the title in Obsidian.

    # Old Title

    ![Handwriting](../.dephx/notes/old-id/preview.svg)

    A paragraph between the preview and the markers.

    <!-- dephx:pasted-text:start -->
    pasted
    <!-- dephx:pasted-text:end -->

    <!-- dephx:recognized-text:start -->
    recognized
    <!-- dephx:recognized-text:end -->

    ## User section after the markers
    - [ ] a task
    # A later heading the app must not touch

    """

    private func patchUserEdited() -> String {
        CompanionMarkdown.patch(userEdited, id: id, title: "New Title", paper: .grid, updated: updated,
                                relativePreviewPath: "../../" + preview)
    }

    func testPatchPreservesUnknownKeysInOrderAndUserProse() {
        let patched = patchUserEdited()
        let expected = """
        ---
        aliases:
          - Sprint
          - Ideas board
        id: \(id)
        type: handwritten
        cssclasses: [wide-page]
        paper: grid
        created: 2026-12-07T09:00:00Z
        custom_key: 42
        updated: 2026-12-07T09:20:00Z
        ---

        Some prose the user typed above the title in Obsidian.

        # New Title

        ![Handwriting](../../\(preview))

        A paragraph between the preview and the markers.

        <!-- dephx:pasted-text:start -->
        pasted
        <!-- dephx:pasted-text:end -->

        <!-- dephx:recognized-text:start -->
        recognized
        <!-- dephx:recognized-text:end -->

        ## User section after the markers
        - [ ] a task
        # A later heading the app must not touch

        """
        XCTAssertEqual(patched, expected)
    }

    func testPatchUpdatesTitlePaperPreviewAndUpdatedButKeepsCreated() {
        let later = updated.addingTimeInterval(3600)
        let made = CompanionMarkdown.make(id: id, title: "Old", paper: .lined, created: created,
                                          updated: updated, relativePreviewPath: preview)
        let patched = CompanionMarkdown.patch(made, id: id, title: "New", paper: .dotted, updated: later,
                                              relativePreviewPath: "../" + preview)
        XCTAssertEqual(patched, CompanionMarkdown.make(id: id, title: "New", paper: .dotted, created: created,
                                                       updated: later, relativePreviewPath: "../" + preview))
        XCTAssertEqual(CompanionMarkdown.parse(patched),
                       CompanionInfo(id: id, paper: .dotted, created: created, updated: later))
    }

    func testPatchWithSameValuesChangesNothing() {
        let made = CompanionMarkdown.make(id: id, title: "Same", paper: .grid, created: created,
                                          updated: updated, relativePreviewPath: preview)
        XCTAssertEqual(CompanionMarkdown.patch(made, id: id, title: "Same", paper: .grid, updated: updated,
                                               relativePreviewPath: preview), made)
    }

    func testPatchAddsMissingManagedPartsInCanonicalPlaces() {
        let raw = "---\ntags: [a]\ntype: handwritten\ncreated: 2026-12-07T09:00:00Z\n---\nUser text.\n"
        let patched = CompanionMarkdown.patch(raw, id: id, title: "Added", paper: .lined, updated: updated,
                                              relativePreviewPath: preview)
        let expected = """
        ---
        id: \(id)
        tags: [a]
        type: handwritten
        paper: lined
        created: 2026-12-07T09:00:00Z
        updated: 2026-12-07T09:20:00Z
        ---

        # Added

        ![Handwriting](\(preview))

        User text.

        """
        XCTAssertEqual(patched, expected)
    }

    func testPatchWithoutFrontmatterPrependsOne() {
        let patched = CompanionMarkdown.patch("# Old\n\nBody\n", id: id, title: "New", paper: .blank,
                                              updated: updated, relativePreviewPath: preview)
        XCTAssertEqual(patched, """
        ---
        id: \(id)
        type: handwritten
        paper: blank
        updated: 2026-12-07T09:20:00Z
        ---

        # New

        ![Handwriting](\(preview))

        Body

        """)
    }

    func testPatchReplacesMultiLineManagedValueAndIgnoresHeadingInCodeFence() {
        let raw = "---\nid: x\ntype: handwritten\npaper:\n  - lined\n  - grid\nkeep: yes\n---\n\n"
            + "```\n# not a heading\n```\n\n# Real\n"
        let patched = CompanionMarkdown.patch(raw, id: "x", title: "T", paper: .grid, updated: updated,
                                              relativePreviewPath: preview)
        XCTAssertTrue(patched.contains("\npaper: grid\nupdated: 2026-12-07T09:20:00Z\nkeep: yes\n"), patched)
        XCTAssertTrue(patched.contains("```\n# not a heading\n```\n\n# T\n"), patched)
        XCTAssertFalse(patched.contains("  - lined"))
    }

    func testPatchPreservesCRLFLineEndings() {
        let raw = "---\r\nid: x\r\ntype: handwritten\r\npaper: lined\r\nfoo: bar\r\n---\r\n\r\n# Old\r\n\r\nBody\r\n"
        let patched = CompanionMarkdown.patch(raw, id: "x", title: "New", paper: .lined, updated: updated,
                                              relativePreviewPath: preview)
        XCTAssertFalse(patched.replacingOccurrences(of: "\r\n", with: "").contains("\n"), patched)
        XCTAssertTrue(patched.contains("paper: lined\r\nupdated: 2026-12-07T09:20:00Z\r\nfoo: bar\r\n---\r\n\r\n# New\r\n"),
                      patched)
        XCTAssertTrue(patched.hasSuffix("Body\r\n"))
    }

    // MARK: preview path

    func testPreviewPathAddsOneParentPerFolderLevel() {
        XCTAssertEqual(CompanionMarkdown.previewPath(noteRelativePath: "A.md", noteId: "n1"),
                       ".dephx/notes/n1/preview.svg")
        XCTAssertEqual(CompanionMarkdown.previewPath(noteRelativePath: "Work/A.md", noteId: "n1"),
                       "../.dephx/notes/n1/preview.svg")
        XCTAssertEqual(CompanionMarkdown.previewPath(noteRelativePath: "W/S/A.md", noteId: "n1"),
                       "../../.dephx/notes/n1/preview.svg")
        XCTAssertEqual(CompanionMarkdown.previewPath(noteRelativePath: "/W//S/./A.md", noteId: "n1"),
                       "../../.dephx/notes/n1/preview.svg")
    }

    // MARK: header

    private func prefix(_ raw: String) -> String {
        String(decoding: Data(raw.utf8).prefix(CompanionMarkdown.headerByteCount), as: UTF8.self)
    }

    func testParseHeaderReadsA4KBPrefixOfALongNote() {
        var raw = CompanionMarkdown.make(id: id, title: "Long", paper: .lined, created: created,
                                         updated: updated, relativePreviewPath: preview)
        raw += String(repeating: "Recognized text that goes on for a while. Ünïcödé ✍️\n", count: 300)
        XCTAssertGreaterThan(raw.utf8.count, 4096)
        XCTAssertEqual(CompanionMarkdown.parseHeader(prefix(raw)),
                       CompanionInfo(id: id, paper: .lined, created: created, updated: updated))
    }

    func testParseHeaderReturnsNilWhenFrontmatterIsLongerThanThePrefix() {
        let aliases = (0..<400).map { "  - alias number \($0)" }.joined(separator: "\n")
        let raw = "---\nid: \(id)\ntype: handwritten\naliases:\n\(aliases)\npaper: lined\n---\n\n# T\n"
        XCTAssertNotNil(CompanionMarkdown.parse(raw))
        XCTAssertNil(CompanionMarkdown.parseHeader(prefix(raw)))
    }
}
