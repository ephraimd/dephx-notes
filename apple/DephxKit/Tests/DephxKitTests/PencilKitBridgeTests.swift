import PencilKit
import XCTest
@testable import DephxKit

#if canImport(UIKit)
import UIKit
private typealias TestColor = UIColor
#else
import AppKit
private typealias TestColor = NSColor
#endif

final class PencilKitBridgeTests: XCTestCase {
    private let paper = PaperConfig(style: .lined, density: .medium)

    // MARK: - Helpers

    private func makePoints(count: Int = 5, step: Double = 10.123456) -> [PKStrokePoint] {
        (0..<count).map { i in
            PKStrokePoint(location: CGPoint(x: 20.123456 + Double(i) * step, y: 40.987654 + Double(i) * 2),
                          timeOffset: Double(i) * 0.0123456,
                          size: CGSize(width: 3.456789, height: 3.456789),
                          opacity: 0.876543,
                          force: 0.543219,
                          azimuth: 0.321987,
                          altitude: 1.123456,
                          secondaryScale: 1)
        }
    }

    private func makeStroke(_ ink: PKInk.InkType,
                            color: TestColor = TestColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1),
                            points: [PKStrokePoint]? = nil,
                            transform: CGAffineTransform = .identity,
                            seed: UInt32 = 99) -> PKStroke {
        let path = PKStrokePath(controlPoints: points ?? makePoints(), creationDate: Date())
        return PKStroke(ink: PKInk(ink, color: color), path: path, transform: transform, mask: nil, randomSeed: seed)
    }

    private func allInkTypes() -> [PKInk.InkType] {
        var inks: [PKInk.InkType] = [.pen, .monoline, .fountainPen, .watercolor, .pencil, .marker, .crayon]
        if #available(iOS 26, macOS 26, *) { inks.append(.reed) }
        return inks
    }

    /// Writes a drawing out through strokes.json bytes and reads it back, the way a save and reopen would.
    private func roundTrip(_ drawing: PKDrawing) throws -> (StrokeDocument, PKDrawing) {
        let doc = PencilKitBridge.document(from: drawing, noteId: "n", paper: paper, textBoxes: [])
        let decoded = try StrokeDocument.decode(doc.encodedJSON())
        return (decoded, PencilKitBridge.drawing(from: decoded))
    }

    private func srgb(_ color: TestColor) -> [Double] {
        PencilKitBridge.lightSRGBComponents(of: color)
    }

    // MARK: - Round trip

    func testRoundTripEveryInk() throws {
        for ink in allInkTypes() {
            let original = makeStroke(ink)
            let (doc, rebuilt) = try roundTrip(PKDrawing(strokes: [original]))
            XCTAssertEqual(doc.strokes.count, 1, "\(ink)")
            XCTAssertEqual(doc.strokes[0].inkIdentifier, ink.rawValue)
            XCTAssertEqual(doc.strokes[0].tool, PencilKitBridge.toolName(for: ink))
            XCTAssertEqual(rebuilt.strokes.count, 1, "\(ink)")
            let stroke = rebuilt.strokes[0]
            XCTAssertEqual(stroke.ink.inkType, ink)

            let before = srgb(original.ink.color), after = srgb(stroke.ink.color)
            for i in 0..<4 { XCTAssertEqual(before[i], after[i], accuracy: 0.01, "\(ink) color \(i)") }

            XCTAssertEqual(stroke.path.count, original.path.count, "\(ink)")
            for (a, b) in zip(original.path, stroke.path) {
                XCTAssertEqual(a.location.x, b.location.x, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.location.y, b.location.y, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.force, b.force, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.size.width, b.size.width, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.size.height, b.size.height, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.opacity, b.opacity, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.altitude, b.altitude, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.azimuth, b.azimuth, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.timeOffset, b.timeOffset, accuracy: 0.01, "\(ink)")
                XCTAssertEqual(a.secondaryScale, b.secondaryScale, accuracy: 0.01, "\(ink)")
            }
        }
    }

    func testToolNames() {
        XCTAssertEqual(PencilKitBridge.toolName(for: .pen), "pen")
        XCTAssertEqual(PencilKitBridge.toolName(for: .monoline), "monoline")
        XCTAssertEqual(PencilKitBridge.toolName(for: .fountainPen), "fountain_pen")
        XCTAssertEqual(PencilKitBridge.toolName(for: .watercolor), "watercolor")
        XCTAssertEqual(PencilKitBridge.toolName(for: .pencil), "pencil")
        XCTAssertEqual(PencilKitBridge.toolName(for: .marker), "marker")
        XCTAssertEqual(PencilKitBridge.toolName(for: .crayon), "crayon")
        if #available(iOS 26, macOS 26, *) {
            XCTAssertEqual(PencilKitBridge.toolName(for: .reed), "reed")
        }
    }

    func testInkLookupPrefersIdentifierThenToolThenPen() {
        XCTAssertEqual(PencilKitBridge.inkType(identifier: PKInk.InkType.crayon.rawValue, tool: "pen"), .crayon)
        XCTAssertEqual(PencilKitBridge.inkType(identifier: "com.example.future-ink", tool: "marker"), .marker)
        XCTAssertEqual(PencilKitBridge.inkType(identifier: "", tool: "fountain_pen"), .fountainPen)
        XCTAssertEqual(PencilKitBridge.inkType(identifier: "com.example.future-ink", tool: "other"), .pen)
    }

    func testTransformAndRandomSeedRoundTrip() throws {
        let transform = CGAffineTransform(a: 0.9, b: 0.1, c: -0.1, d: 0.9, tx: 30.5, ty: 40.25)
        let (doc, rebuilt) = try roundTrip(PKDrawing(strokes: [makeStroke(.pencil, transform: transform, seed: 123_456)]))
        XCTAssertEqual(doc.strokes[0].transform, [0.9, 0.1, -0.1, 0.9, 30.5, 40.25])
        XCTAssertEqual(doc.strokes[0].randomSeed, 123_456)
        let stroke = rebuilt.strokes[0]
        XCTAssertEqual(stroke.transform.a, 0.9, accuracy: 1e-6)
        XCTAssertEqual(stroke.transform.b, 0.1, accuracy: 1e-6)
        XCTAssertEqual(stroke.transform.c, -0.1, accuracy: 1e-6)
        XCTAssertEqual(stroke.transform.d, 0.9, accuracy: 1e-6)
        XCTAssertEqual(stroke.transform.tx, 30.5, accuracy: 1e-6)
        XCTAssertEqual(stroke.transform.ty, 40.25, accuracy: 1e-6)
        XCTAssertEqual(stroke.randomSeed, 123_456)
    }

    func testDocumentCarriesNoteDetails() {
        let box = TextBox(id: "tb", x: 1, y: 2, width: 3, height: 4, text: "hi")
        let doc = PencilKitBridge.document(from: PKDrawing(strokes: [makeStroke(.pen)]), noteId: "note-7",
                                           paper: paper, textBoxes: [box])
        XCTAssertEqual(doc.noteId, "note-7")
        XCTAssertEqual(doc.paper, paper)
        XCTAssertEqual(doc.textBoxes, [box])
        XCTAssertEqual(doc.schemaVersion, StrokeDocument.currentSchemaVersion)
        XCTAssertEqual(doc.strokes[0].points[0].count, PointField.count)
        XCTAssertEqual(doc.strokes[0].baseWidthPt, 3.46, accuracy: 0.01)
    }

    func testColorIsLightAppearanceSRGB() {
        #if canImport(UIKit)
        let dynamic = UIColor { $0.userInterfaceStyle == .dark ? .blue : .red }
        #else
        let dynamic = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .blue : .red
        }
        #endif
        // Resolve while the surrounding appearance is dark, so the test proves light is forced.
        var rgba: [Double] = []
        #if canImport(UIKit)
        UITraitCollection(userInterfaceStyle: .dark).performAsCurrent {
            rgba = PencilKitBridge.lightSRGBComponents(of: dynamic)
        }
        #else
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            rgba = PencilKitBridge.lightSRGBComponents(of: dynamic)
        }
        #endif
        XCTAssertEqual(rgba[0], 1, accuracy: 0.01)
        XCTAssertEqual(rgba[1], 0, accuracy: 0.01)
        XCTAssertEqual(rgba[2], 0, accuracy: 0.01)
        XCTAssertEqual(rgba[3], 1, accuracy: 0.01)
    }

    // MARK: - Masked strokes (pixel eraser)

    func testMaskedStrokeBecomesVisiblePiecesWithoutMask() throws {
        let points = (0..<10).map { i in
            PKStrokePoint(location: CGPoint(x: Double(i) * 10, y: 0), timeOffset: Double(i) * 0.01,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1,
                          secondaryScale: 1)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date())
        #if canImport(UIKit)
        let mask = UIBezierPath(rect: CGRect(x: -5, y: -10, width: 30, height: 20))
        mask.append(UIBezierPath(rect: CGRect(x: 55, y: -10, width: 50, height: 20)))
        #else
        let mask = NSBezierPath(rect: CGRect(x: -5, y: -10, width: 30, height: 20))
        mask.append(NSBezierPath(rect: CGRect(x: 55, y: -10, width: 50, height: 20)))
        #endif
        let masked = PKStroke(ink: PKInk(.pen, color: .black), path: path, transform: .identity, mask: mask,
                              randomSeed: 5)
        XCTAssertEqual(masked.maskedPathRanges.count, 2, "precondition: the mask leaves two visible pieces")

        let (doc, rebuilt) = try roundTrip(PKDrawing(strokes: [masked]))
        XCTAssertEqual(doc.strokes.count, 2)
        XCTAssertEqual(rebuilt.strokes.count, 2)
        for stroke in rebuilt.strokes { XCTAssertNil(stroke.mask) }

        let firstX = doc.strokes[0].points.map { $0[PointField.x] }
        let secondX = doc.strokes[1].points.map { $0[PointField.x] }
        XCTAssertEqual(firstX.first ?? -1, 0, accuracy: 0.5)
        XCTAssertEqual(firstX.last ?? -1, 25, accuracy: 0.5)
        XCTAssertEqual(secondX.first ?? -1, 55, accuracy: 0.5)
        XCTAssertEqual(secondX.last ?? -1, 90, accuracy: 0.5)
        XCTAssertTrue(firstX.allSatisfy { $0 <= 25.5 })
        XCTAssertTrue(secondX.allSatisfy { $0 >= 54.5 })
        XCTAssertEqual(doc.strokes[1].randomSeed, 5)
    }

    func testFullyErasedStrokeIsDropped() {
        let path = PKStrokePath(controlPoints: makePoints(), creationDate: Date())
        #if canImport(UIKit)
        let mask = UIBezierPath(rect: CGRect(x: 5000, y: 5000, width: 1, height: 1))
        #else
        let mask = NSBezierPath(rect: CGRect(x: 5000, y: 5000, width: 1, height: 1))
        #endif
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: path, transform: .identity, mask: mask)
        let doc = PencilKitBridge.document(from: PKDrawing(strokes: [stroke]), noteId: "n", paper: paper, textBoxes: [])
        XCTAssertTrue(doc.strokes.isEmpty)
    }

    // MARK: - Points, rounding, size

    func testRoundingKeepsLocationWithinOneHundredth() {
        let doc = PencilKitBridge.document(from: PKDrawing(strokes: [makeStroke(.pen)]), noteId: "n",
                                           paper: paper, textBoxes: [])
        let original = makePoints()
        for (point, source) in zip(doc.strokes[0].points, original) {
            XCTAssertEqual(point[PointField.x], source.location.x, accuracy: 0.01)
            XCTAssertEqual(point[PointField.y], source.location.y, accuracy: 0.01)
            for field in [PointField.x, PointField.y, PointField.width, PointField.height] {
                let scaled = point[field] * 100
                XCTAssertEqual(scaled, scaled.rounded(), accuracy: 1e-6, "field \(field) has more than 2 decimals")
            }
            for field in [PointField.force, PointField.altitude, PointField.azimuth, PointField.time,
                          PointField.opacity, PointField.secondaryScale, PointField.threshold] {
                let scaled = point[field] * 1000
                XCTAssertEqual(scaled, scaled.rounded(), accuracy: 1e-6, "field \(field) has more than 3 decimals")
            }
        }
    }

    func testHundredPointStrokeStaysSmall() throws {
        let stroke = makeStroke(.fountainPen, points: makePoints(count: 100, step: 3.333333))
        let doc = PencilKitBridge.document(from: PKDrawing(strokes: [stroke]), noteId: "n", paper: paper, textBoxes: [])
        XCTAssertLessThan(try doc.encodedJSON().count, 12_000)
    }

    func testShortPointTuplesUseDocumentedDefaults() {
        let record = StrokeRecord(tool: "pen", inkIdentifier: "", colorRGBA: [0, 0, 0, 1], baseWidthPt: 2,
                                  transform: [1, 0, 0, 1, 0, 0], randomSeed: nil,
                                  points: [[1, 2, 0.5, 1.1, 0.3, 2.5, 0], [3, 4, 0.5, 1.1, 0.3, 2.5, 0.1]])
        let drawing = PencilKitBridge.drawing(from: StrokeDocument(noteId: "n", paper: paper, strokes: [record]))
        XCTAssertEqual(drawing.strokes.count, 1)
        let point = drawing.strokes[0].path[0]
        XCTAssertEqual(point.size.height, 2.5, accuracy: 0.01)
        XCTAssertEqual(point.opacity, 1, accuracy: 0.01)
        XCTAssertEqual(point.secondaryScale, 1, accuracy: 0.01)
    }

    func testPointConstructionWithoutThresholdIsThePreIOS26Path() {
        let tuple = [1, 2, 0.5, 1.1, 0.3, 2.5, 0.2, 3.5, 0.75, 1.5, 0.4]
        let point = PencilKitBridge.strokePoint(from: tuple, useThreshold: false)
        XCTAssertEqual(point.location.x, 1, accuracy: 1e-6)
        XCTAssertEqual(point.location.y, 2, accuracy: 1e-6)
        XCTAssertEqual(point.force, 0.5, accuracy: 1e-3)
        XCTAssertEqual(point.altitude, 1.1, accuracy: 1e-3)
        XCTAssertEqual(point.azimuth, 0.3, accuracy: 1e-3)
        XCTAssertEqual(point.size.width, 2.5, accuracy: 1e-3)
        XCTAssertEqual(point.size.height, 3.5, accuracy: 1e-3)
        XCTAssertEqual(point.timeOffset, 0.2, accuracy: 1e-3)
        XCTAssertEqual(point.opacity, 0.75, accuracy: 1e-3)
        XCTAssertEqual(point.secondaryScale, 1.5, accuracy: 1e-3)
        if #available(iOS 26, macOS 26, *) {
            XCTAssertEqual(point.threshold, 0, accuracy: 1e-6, "the fallback path must not carry threshold")
            let withThreshold = PencilKitBridge.strokePoint(from: tuple, useThreshold: true)
            XCTAssertEqual(withThreshold.threshold, 0.4, accuracy: 1e-3)
            XCTAssertEqual(withThreshold.secondaryScale, 1.5, accuracy: 1e-3)
        }
    }

    // MARK: - Reopening rules

    private func sampleDocumentJSON(strokeCount: Int = 1) throws -> Data {
        let drawing = PKDrawing(strokes: (0..<strokeCount).map { _ in makeStroke(.pen) })
        return try PencilKitBridge.document(from: drawing, noteId: "n", paper: paper, textBoxes: []).encodedJSON()
    }

    /// A cache that differs from strokes.json (three strokes), so a test can tell which one was loaded.
    private func cacheData() -> Data {
        PKDrawing(strokes: [makeStroke(.marker), makeStroke(.marker), makeStroke(.marker)]).dataRepresentation()
    }

    func testReopenUsesCacheWhenHashMatches() throws {
        let json = try sampleDocumentJSON()
        let result = PencilKitBridge.reopen(strokesJSON: json, pkdrawing: cacheData(),
                                            cachedHash: Hashing.sha256Hex(json))
        XCTAssertEqual(result.source, .cache)
        XCTAssertEqual(result.drawing.strokes.count, 3)
        XCTAssertNotNil(result.document)
        XCTAssertFalse(result.readOnly)
    }

    func testReopenRebuildsWhenCacheIsStale() throws {
        let json = try sampleDocumentJSON()
        let result = PencilKitBridge.reopen(strokesJSON: json, pkdrawing: cacheData(), cachedHash: "deadbeef")
        XCTAssertEqual(result.source, .rebuiltFromStrokes)
        XCTAssertEqual(result.drawing.strokes.count, 1)
        XCTAssertFalse(result.readOnly)
    }

    func testReopenRebuildsWhenCacheIsMissing() throws {
        let json = try sampleDocumentJSON()
        for (cache, hash) in [(nil, Hashing.sha256Hex(json)), (nil, nil), (cacheData(), nil)] as [(Data?, String?)] {
            let result = PencilKitBridge.reopen(strokesJSON: json, pkdrawing: cache, cachedHash: hash)
            XCTAssertEqual(result.source, .rebuiltFromStrokes)
            XCTAssertEqual(result.drawing.strokes.count, 1)
            XCTAssertFalse(result.readOnly)
        }
    }

    func testReopenRebuildsWhenCacheIsCorrupt() throws {
        let json = try sampleDocumentJSON()
        let result = PencilKitBridge.reopen(strokesJSON: json, pkdrawing: Data("garbage".utf8),
                                            cachedHash: Hashing.sha256Hex(json))
        XCTAssertEqual(result.source, .rebuiltFromStrokes)
        XCTAssertEqual(result.drawing.strokes.count, 1)
    }

    func testUnreadableStrokesJSONIsReadOnly() {
        let broken = Data("{ not json".utf8)
        let withCache = PencilKitBridge.reopen(strokesJSON: broken, pkdrawing: cacheData(), cachedHash: nil)
        XCTAssertTrue(withCache.readOnly)
        XCTAssertNil(withCache.document)
        XCTAssertEqual(withCache.drawing.strokes.count, 3)

        let withoutCache = PencilKitBridge.reopen(strokesJSON: broken, pkdrawing: nil, cachedHash: nil)
        XCTAssertTrue(withoutCache.readOnly)
        XCTAssertTrue(withoutCache.drawing.strokes.isEmpty)
    }

    func testNewerSchemaIsReadOnly() throws {
        var doc = try StrokeDocument.decode(sampleDocumentJSON())
        doc.schemaVersion = StrokeDocument.currentSchemaVersion + 1
        let json = try doc.encodedJSON()
        let result = PencilKitBridge.reopen(strokesJSON: json, pkdrawing: nil, cachedHash: nil)
        XCTAssertTrue(result.readOnly)
        XCTAssertEqual(result.drawing.strokes.count, 1, "the ink is still shown, just not editable")

        let undecodable = Data(#"{"schema_version":2,"note_id":"n","strokes":"a future shape"}"#.utf8)
        XCTAssertTrue(PencilKitBridge.reopen(strokesJSON: undecodable, pkdrawing: nil, cachedHash: nil).readOnly)
    }

    func testLegacyCacheWithoutStrokesJSON() {
        let result = PencilKitBridge.reopen(strokesJSON: nil, pkdrawing: cacheData(), cachedHash: nil)
        XCTAssertEqual(result.source, .legacyCacheOnly)
        XCTAssertEqual(result.drawing.strokes.count, 3)
        XCTAssertNil(result.document)
        XCTAssertFalse(result.readOnly)
    }

    func testNothingPresentGivesEmptyDrawing() {
        let result = PencilKitBridge.reopen(strokesJSON: nil, pkdrawing: nil, cachedHash: nil)
        XCTAssertEqual(result.source, .empty)
        XCTAssertTrue(result.drawing.strokes.isEmpty)
        XCTAssertNil(result.document)
        XCTAssertFalse(result.readOnly)
    }
}
