import XCTest
@testable import DephxKit

final class FormatTests: XCTestCase {
    private func sampleDocument() -> StrokeDocument {
        StrokeDocument(
            noteId: "note-1",
            paper: PaperConfig(style: .grid, density: .wide),
            strokes: [StrokeRecord(tool: "pen", inkIdentifier: "com.apple.ink.pen",
                                   colorRGBA: [0.1, 0.2, 0.3, 1], baseWidthPt: 2.5,
                                   transform: [1, 0, 0, 1, 0, 0], randomSeed: 42,
                                   points: [[1, 2, 0.5, 1.1, 0.3, 2.5, 0, 2.5, 1, 1, 0]])],
            textBoxes: [TextBox(id: "tb", x: 10, y: 20, width: 100, height: 40, text: "hi")]
        )
    }

    func testJSONUsesContractKeys() throws {
        let json = String(decoding: try sampleDocument().encodedJSON(), as: UTF8.self)
        for key in ["\"schema_version\":1", "\"note_id\"", "\"line_spacing_pt\":40", "\"canvas_width_pt\":820",
                    "\"ink_identifier\"", "\"color_rgba\"", "\"base_width_pt\"", "\"random_seed\":42",
                    "\"text_boxes\"", "\"font_size_pt\":17", "\"style\":\"grid\"", "\"density\":\"wide\""] {
            XCTAssertTrue(json.contains(key), "missing \(key) in \(json)")
        }
    }

    func testRoundTripDecode() throws {
        let doc = sampleDocument()
        XCTAssertEqual(try StrokeDocument.decode(doc.encodedJSON()), doc)
    }

    func testEncodingIsDeterministic() throws {
        XCTAssertEqual(try sampleDocument().encodedJSON(), try sampleDocument().encodedJSON())
    }

    func testUnknownPaperValuesFallBackInsteadOfFailing() throws {
        let json = #"{"schema_version":1,"note_id":"n","paper":{"style":"hexagon","density":"huge"},"strokes":[]}"#
        let doc = try StrokeDocument.decode(Data(json.utf8))
        XCTAssertEqual(doc.paper.style, .blank)
        XCTAssertEqual(doc.paper.density, .medium)
        XCTAssertEqual(doc.paper.canvasWidthPt, PaperMetrics.defaultCanvasWidth)
        XCTAssertEqual(doc.textBoxes, [])
    }

    func testShortPointTuplesUseDocumentedDefaults() {
        let seven: [Double] = [1, 2, 0.5, 1, 0, 3, 0.1]
        XCTAssertEqual(PointField.value(seven, PointField.height), 3)
        XCTAssertEqual(PointField.value(seven, PointField.opacity), 1)
        XCTAssertEqual(PointField.value(seven, PointField.secondaryScale), 1)
        XCTAssertEqual(PointField.value(seven, PointField.threshold), 0)
    }

    func testSpacingPresets() {
        for style in [PaperStyle.lined, .grid, .dotted] {
            let n = PaperMetrics.spacing(style: style, density: .narrow)
            let m = PaperMetrics.spacing(style: style, density: .medium)
            let w = PaperMetrics.spacing(style: style, density: .wide)
            XCTAssertLessThan(n, m)
            XCTAssertLessThan(m, w)
        }
        XCTAssertEqual(PaperMetrics.spacing(style: .blank, density: .wide), 0)
        XCTAssertEqual(PaperConfig(style: .lined, density: .medium).lineSpacingPt, 32)
    }

    func testCanvasScaleFitsWidth() {
        XCTAssertEqual(PaperMetrics.canvasScale(viewWidth: 1180, canvasWidth: 820), 1180.0 / 820.0, accuracy: 1e-9)
        XCTAssertEqual(PaperMetrics.canvasScale(viewWidth: 820, canvasWidth: 820), 1)
        XCTAssertEqual(PaperMetrics.canvasScale(viewWidth: 0, canvasWidth: 820), 1)
    }

    func testSha256() {
        XCTAssertEqual(Hashing.sha256Hex(Data("abc".utf8)),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
