import XCTest
@testable import DephxKit

/// Reads the shared samples in docs/fixtures/. Every implementation of the vault format must read
/// them the same way. To regenerate the expected SVG after an intended renderer change, run the
/// tests once with DEPHX_UPDATE_FIXTURES=1 and review the diff.
final class FixtureTests: XCTestCase {
    private func fixturesDirectory() throws -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while dir.path != "/" {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("docs/vault-format.md").path) {
                return dir.appendingPathComponent("docs/fixtures")
            }
            dir.deleteLastPathComponent()
        }
        throw XCTSkip("repository root not found above \(#filePath)")
    }

    private func data(_ name: String) throws -> Data {
        try Data(contentsOf: fixturesDirectory().appendingPathComponent(name))
    }

    private func document(_ name: String) throws -> StrokeDocument {
        try StrokeDocument.decode(data(name))
    }

    func testEveryStrokesFixtureDecodes() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: fixturesDirectory().path)
            .filter { $0.hasSuffix(".strokes.json") }.sorted()
        XCTAssertEqual(names, ["all-inks.strokes.json", "basic.strokes.json",
                               "newer-schema.strokes.json", "seven-field-points.strokes.json"])
        for name in names { XCTAssertNoThrow(try document(name), name) }
    }

    func testBasicFixture() throws {
        let doc = try document("basic.strokes.json")
        XCTAssertEqual(doc.schemaVersion, 1)
        XCTAssertEqual(doc.paper, PaperConfig(style: .lined, density: .medium, canvasHeightPt: 600))
        XCTAssertEqual(doc.strokes.map(\.tool), ["pen", "pen"])
        XCTAssertTrue(doc.strokes.allSatisfy { $0.points.allSatisfy { $0.count == PointField.count } })
    }

    func testAllInksFixtureKeepsEveryToolAndUnknownInk() throws {
        let doc = try document("all-inks.strokes.json")
        XCTAssertEqual(doc.strokes.map(\.tool), ["pen", "monoline", "fountain_pen", "watercolor", "pencil",
                                                 "marker", "crayon", "reed", "other"])
        XCTAssertEqual(doc.strokes.map(\.inkIdentifier), [
            "com.apple.ink.pen", "com.apple.ink.monoline", "com.apple.ink.fountainpen", "com.apple.ink.watercolor",
            "com.apple.ink.pencil", "com.apple.ink.marker", "com.apple.ink.crayon", "com.apple.ink.reedcalligraphy",
            "com.example.future"
        ])
        XCTAssertEqual(doc.paper.style, .grid)
        XCTAssertNotNil(doc.strokes[4].randomSeed, "pencil keeps its texture seed")
    }

    func testSevenFieldPointsUseDocumentedDefaults() throws {
        let doc = try document("seven-field-points.strokes.json")
        let points = doc.strokes.flatMap(\.points)
        XCTAssertFalse(points.isEmpty)
        for point in points {
            XCTAssertEqual(point.count, PointField.minimumCount)
            XCTAssertEqual(PointField.value(point, PointField.height), point[PointField.width])
            XCTAssertEqual(PointField.value(point, PointField.opacity), 1)
            XCTAssertEqual(PointField.value(point, PointField.secondaryScale), 1)
            XCTAssertEqual(PointField.value(point, PointField.threshold), 0)
        }
    }

    func testNewerSchemaDecodesWithItsVersion() throws {
        let doc = try document("newer-schema.strokes.json")
        XCTAssertEqual(doc.schemaVersion, 2)
        XCTAssertGreaterThan(doc.schemaVersion, StrokeDocument.currentSchemaVersion, "apps must open it read-only")
        XCTAssertEqual(doc.strokes.count, 1)
    }

    func testCompanionWithUserEditsParsesAndPatchKeepsItByteForByte() throws {
        let raw = String(decoding: try data("companion-with-user-edits.md"), as: UTF8.self)
        let id = "9f41e8c0-7a2b-4d19-8b33-112233445566"
        let updated = Date(timeIntervalSince1970: 1_796_635_200) // 2026-12-07T09:20:00Z
        XCTAssertEqual(CompanionMarkdown.parse(raw),
                       CompanionInfo(id: id, paper: .grid, created: Date(timeIntervalSince1970: 1_796_634_000),
                                     updated: updated))
        // The fixture lives at Work/Sprint Ideas.md; patching with its current values must change nothing.
        let unchanged = CompanionMarkdown.patch(raw, id: id, title: "Sprint Ideas", paper: .grid, updated: updated,
                                                relativePreviewPath: CompanionMarkdown.previewPath(
                                                    noteRelativePath: "Work/Sprint Ideas.md", noteId: id))
        XCTAssertEqual(unchanged, raw)
    }

    func testBasicPreviewSVGMatchesCommittedFileByteForByte() throws {
        let rendered = Data(SVGRenderer.render(try document("basic.strokes.json"), includePaper: true).utf8)
        let url = try fixturesDirectory().appendingPathComponent("basic.preview.svg")
        if ProcessInfo.processInfo.environment["DEPHX_UPDATE_FIXTURES"] == "1" {
            try rendered.write(to: url, options: .atomic)
        }
        let committed = try Data(contentsOf: url)
        // Text first for a readable diff; bytes because String equality ignores Unicode normalization.
        XCTAssertEqual(String(decoding: rendered, as: UTF8.self), String(decoding: committed, as: UTF8.self))
        XCTAssertEqual(rendered, committed)
    }
}
