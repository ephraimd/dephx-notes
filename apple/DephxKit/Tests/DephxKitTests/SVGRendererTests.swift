import XCTest
@testable import DephxKit

final class SVGRendererTests: XCTestCase {
    private func stroke(_ points: [[Double]], transform: [Double] = [1, 0, 0, 1, 0, 0],
                        color: [Double] = [0, 0, 0, 1], width: Double = 2) -> StrokeRecord {
        StrokeRecord(tool: "pen", inkIdentifier: "com.apple.ink.pen", colorRGBA: color, baseWidthPt: width,
                     transform: transform, randomSeed: nil, points: points)
    }

    private func point(_ x: Double, _ y: Double, opacity: Double = 1) -> [Double] {
        [x, y, 0.5, 1, 0, 2, 0, 2, opacity, 1, 0]
    }

    private func document(paper: PaperConfig = PaperConfig(style: .blank, density: .medium),
                          strokes: [StrokeRecord] = [], textBoxes: [TextBox] = []) -> StrokeDocument {
        StrokeDocument(noteId: "n", paper: paper, strokes: strokes, textBoxes: textBoxes)
    }

    private func count(_ needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    func testNumbersUseAtMostTwoDecimals() {
        XCTAssertEqual(SVGRenderer.number(2), "2")
        XCTAssertEqual(SVGRenderer.number(2.5), "2.5")
        XCTAssertEqual(SVGRenderer.number(1.0 / 3.0), "0.33")
        XCTAssertEqual(SVGRenderer.number(0.375), "0.38")
        XCTAssertEqual(SVGRenderer.number(-12.346), "-12.35")
        XCTAssertEqual(SVGRenderer.number(-0.001), "0")
        XCTAssertEqual(SVGRenderer.number(0.05), "0.05")
        XCTAssertEqual(SVGRenderer.number(.nan), "0")
    }

    func testEscapesTextBoxContent() {
        let box = TextBox(id: "t", x: 10, y: 20, width: 200, height: 40, text: "a<b & \"c\" 'd'>", fontSizePt: 17)
        let svg = SVGRenderer.render(document(textBoxes: [box]), includePaper: false)
        XCTAssertTrue(svg.contains("a&lt;b &amp; &quot;c&quot; &apos;d&apos;&gt;"), svg)
        XCTAssertFalse(svg.contains("a<b"))
        XCTAssertTrue(svg.contains("font-size=\"17\""))
    }

    func testOneTspanPerTextLine() {
        let box = TextBox(id: "t", x: 10, y: 20, width: 200, height: 80, text: "one\ntwo\r\nthree", fontSizePt: 20)
        let svg = SVGRenderer.render(document(textBoxes: [box]), includePaper: false)
        XCTAssertEqual(count("<text ", in: svg), 1)
        XCTAssertEqual(count("<tspan ", in: svg), 3)
        XCTAssertTrue(svg.contains("<tspan x=\"10\" y=\"40\">one</tspan>"), svg)
        XCTAssertTrue(svg.contains("<tspan x=\"10\" y=\"66\">two</tspan>"), svg)
    }

    func testDropsCharactersXMLCannotHold() {
        let box = TextBox(id: "t", x: 0, y: 0, width: 10, height: 10, text: "a\u{0}b\u{7}c", fontSizePt: 17)
        XCTAssertTrue(SVGRenderer.render(document(textBoxes: [box]), includePaper: false).contains(">abc</tspan>"))
    }

    func testOnePathPerStroke() {
        let doc = document(strokes: [stroke([point(1, 1), point(2, 2)]),
                                     stroke([point(3, 3)]),
                                     stroke([point(4, 4), point(5, 5), point(6, 6)])])
        let svg = SVGRenderer.render(doc, includePaper: true)
        XCTAssertEqual(count("<path ", in: svg), 3)
        XCTAssertTrue(svg.contains("d=\"M3 3 L3 3\""), "a single point still draws a dot")
    }

    func testStrokeWithoutPointsDrawsNothing() {
        XCTAssertEqual(count("<path ", in: SVGRenderer.render(document(strokes: [stroke([])]), includePaper: false)), 0)
    }

    func testTransformIsApplied() {
        let moved = stroke([point(10, 20), point(30, 40)], transform: [1, 0, 0, 1, 100, 50])
        let rotated = stroke([point(10, 20)], transform: [0, 1, -1, 0, 0, 0])
        let svg = SVGRenderer.render(document(strokes: [moved, rotated]), includePaper: false)
        XCTAssertTrue(svg.contains("d=\"M110 70 L130 90\""), svg)
        XCTAssertTrue(svg.contains("d=\"M-20 10 L-20 10\""), svg)
    }

    func testStrokeStyleUsesColorWidthAndOpacity() {
        let s = stroke([point(0, 0, opacity: 1), point(1, 1, opacity: 0.5)],
                       color: [0.1, 0.1, 0.12, 0.5], width: 2.5)
        let svg = SVGRenderer.render(document(strokes: [s]), includePaper: false)
        XCTAssertTrue(svg.contains("stroke=\"rgb(26,26,31)\" stroke-opacity=\"0.38\" stroke-width=\"2.5\""), svg)
        XCTAssertTrue(svg.contains("stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\""), svg)
    }

    func testSevenFieldPointsUseFullOpacity() {
        let s = stroke([[0, 0, 0.5, 1, 0, 2, 0], [1, 1, 0.5, 1, 0, 2, 0.1]], color: [0, 0, 0, 1])
        XCTAssertTrue(SVGRenderer.render(document(strokes: [s]), includePaper: false).contains("stroke-opacity=\"1\""))
    }

    func testViewBoxUsesContentHeight() {
        XCTAssertTrue(SVGRenderer.render(document(), includePaper: false).contains("viewBox=\"0 0 820 200\""))
        let tall = document(paper: PaperConfig(style: .blank, density: .medium, canvasHeightPt: 1500))
        XCTAssertTrue(SVGRenderer.render(tall, includePaper: false).contains("viewBox=\"0 0 820 1500\""))
        let inked = document(strokes: [stroke([point(5, 500), point(6, 480)])])
        XCTAssertTrue(SVGRenderer.render(inked, includePaper: false).contains("viewBox=\"0 0 820 540\""))
        let boxed = document(textBoxes: [TextBox(id: "t", x: 0, y: 900, width: 10, height: 50, text: "x")])
        XCTAssertTrue(SVGRenderer.render(boxed, includePaper: false).contains("viewBox=\"0 0 820 990\""))
    }

    func testDrawsWhiteBackground() {
        XCTAssertTrue(SVGRenderer.render(document(), includePaper: false)
            .contains("<rect x=\"0\" y=\"0\" width=\"820\" height=\"200\" fill=\"#ffffff\"/>"))
    }

    func testLinedPaperDrawsOneLinePerSpacing() {
        let paper = PaperConfig(style: .lined, density: .medium, canvasHeightPt: 1000) // spacing 32
        let svg = SVGRenderer.render(document(paper: paper), includePaper: true)
        XCTAssertEqual(count("<line ", in: svg), Int(1000 / 32))
        XCTAssertTrue(svg.contains("<line x1=\"0\" y1=\"32\" x2=\"820\" y2=\"32\"/>"), svg)
        XCTAssertEqual(count("<line ", in: SVGRenderer.render(document(paper: paper), includePaper: false)), 0)
    }

    func testGridPaperDrawsBothDirections() {
        let paper = PaperConfig(style: .grid, density: .medium, canvasHeightPt: 1000) // spacing 28
        let svg = SVGRenderer.render(document(paper: paper), includePaper: true)
        XCTAssertEqual(count("<line ", in: svg), Int(1000 / 28) + Int(820 / 28))
        XCTAssertTrue(svg.contains("<line x1=\"28\" y1=\"0\" x2=\"28\" y2=\"1000\"/>"), svg)
    }

    func testDottedPaperDrawsDotsAtIntersections() {
        let paper = PaperConfig(style: .dotted, density: .wide, canvasHeightPt: 1000) // spacing 40
        let svg = SVGRenderer.render(document(paper: paper), includePaper: true)
        XCTAssertEqual(count("<circle ", in: svg), Int(1000 / 40 - 1) * Int(820 / 40))
        XCTAssertEqual(count("<line ", in: svg), 0)
    }

    func testBlankPaperDrawsNoPattern() {
        let svg = SVGRenderer.render(document(paper: PaperConfig(style: .blank, density: .medium, canvasHeightPt: 900)),
                                     includePaper: true)
        XCTAssertEqual(count("<line ", in: svg) + count("<circle ", in: svg), 0)
    }

    func testOutputIsDeterministic() {
        let doc = document(paper: PaperConfig(style: .grid, density: .narrow, canvasHeightPt: 600),
                           strokes: [stroke([point(1.234, 5.678), point(9.1011, 12.1314)], color: [0.3, 0.6, 0.9, 1])],
                           textBoxes: [TextBox(id: "t", x: 1, y: 2, width: 3, height: 4, text: "hi")])
        XCTAssertEqual(SVGRenderer.render(doc, includePaper: true), SVGRenderer.render(doc, includePaper: true))
    }
}
