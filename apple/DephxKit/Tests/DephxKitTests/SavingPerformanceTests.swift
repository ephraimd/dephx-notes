import PencilKit
import XCTest
@testable import DephxKit

final class SavingPerformanceTests: XCTestCase {
    private var root: URL!
    private var store: VaultStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("perf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = VaultStore(root: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeStroke(index: Int, pointCount: Int = 30, color: PlatformColor = .black,
                            transform: CGAffineTransform = .identity) -> PKStroke {
        let baseY = CGFloat(index) * 18
        let points = (0..<pointCount).map { j in
            PKStrokePoint(location: CGPoint(x: 40 + CGFloat(j) * 10, y: baseY + sin(CGFloat(j)) * 4),
                          timeOffset: Double(j) * 0.01,
                          size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: 0.7,
                          azimuth: 0.3, altitude: 1.1)
        }
        return PKStroke(ink: PKInk(.fountainPen, color: color),
                        path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 1_000_000 + Double(index))),
                        transform: transform, mask: nil, randomSeed: UInt32(index + 1))
    }

    private func bundle(_ note: NoteSummary) throws -> NoteBundle {
        guard case .loaded(let b) = try store.loadNote(note) else { throw VaultError.notFound("not loaded") }
        return b
    }

    private func sidecar(_ note: NoteSummary, _ name: String) -> URL {
        root.appendingPathComponent(".dephx/notes/\(note.id)/\(name)")
    }

    func testStrokeCacheMatchesUncachedByteForByteAcrossEdits() throws {
        let cache = PencilKitBridge.StrokeCache()
        var strokes = (0..<10).map { makeStroke(index: $0) }

        // Initial conversion fills cache.
        let d1 = PKDrawing(strokes: strokes)
        let encoded1 = try cache.encodeDocument(from: d1, noteId: "n", paper: .default, textBoxes: [])
        let fresh1 = PencilKitBridge.document(from: d1, noteId: "n", paper: .default, textBoxes: [])
        XCTAssertEqual(encoded1.json, try fresh1.encodedJSON())
        XCTAssertEqual(cache.count, 10)

        // Append a stroke, lasso-move one stroke, recolor one stroke, and delete one stroke.
        strokes.append(makeStroke(index: 10))
        strokes[2].transform = CGAffineTransform(translationX: 45, y: 80)
        strokes[3].ink = PKInk(.marker, color: .systemRed)
        strokes.remove(at: 0)

        let d2 = PKDrawing(strokes: strokes)
        let encoded2 = try cache.encodeDocument(from: d2, noteId: "n", paper: .default, textBoxes: [])
        let fresh2 = PencilKitBridge.document(from: d2, noteId: "n", paper: .default, textBoxes: [])
        XCTAssertEqual(encoded2.json, try fresh2.encodedJSON())
        // Erased stroke was evicted so cache stays bounded to the current drawing.
        XCTAssertEqual(cache.count, 10)
    }

    func testDeferredPreviewSkipsSVGDuringWritingAndWritesItOnFlush() async throws {
        let note = try store.createNote(title: "Deferred", in: "", paper: .default)
        let initialPreview = try Data(contentsOf: sidecar(note, "preview.svg"))
        let session = NoteSession(store: store, summary: note, strokesHash: try bundle(note).strokesHashAtLoad)

        // Mid-writing save skips regenerating preview.svg, while still saving strokes.json and pkdrawing.
        let d = PKDrawing(strokes: (0..<5).map { makeStroke(index: $0) })
        _ = try await session.save(drawing: d, paper: .default, textBoxes: [], writePreview: false)
        XCTAssertEqual(try Data(contentsOf: sidecar(note, "preview.svg")), initialPreview,
                       "preview.svg must not be rewritten during mid-writing save")
        XCTAssertEqual(try bundle(note).drawing.strokes.count, 5)
        let strokesBeforeFlush = try Data(contentsOf: sidecar(note, "strokes.json"))

        // Flushing preview on note close writes only preview.svg without rewriting strokes.json.
        try await session.flushPreviewIfNeeded()
        let flushedPreview = try Data(contentsOf: sidecar(note, "preview.svg"))
        XCTAssertNotEqual(flushedPreview, initialPreview)
        XCTAssertTrue(String(decoding: flushedPreview, as: UTF8.self).contains("<path "))
        XCTAssertEqual(try Data(contentsOf: sidecar(note, "strokes.json")), strokesBeforeFlush)
    }

    func testConflictCopyAlwaysWritesPreviewEvenWhenDeferredRequested() async throws {
        let note = try store.createNote(title: "Shared", in: "", paper: .default)
        let opened = try bundle(note).strokesHashAtLoad
        let session = NoteSession(store: store, summary: note, strokesHash: opened)
        // Simulate another device editing the note on disk.
        _ = try store.saveNote(summary: note, drawing: PKDrawing(strokes: [makeStroke(index: 0)]),
                               paper: .default, expectedStrokesHash: opened)

        let result = try await session.save(drawing: PKDrawing(strokes: [makeStroke(index: 1), makeStroke(index: 2)]),
                                            paper: .default, textBoxes: [], writePreview: false)
        XCTAssertTrue(result.savedAsCopy)
        let copyPreview = try String(contentsOf: sidecar(result.summary, "preview.svg"), encoding: .utf8)
        XCTAssertTrue(copyPreview.contains("<path "), "a newly created conflict copy must always have its preview")
    }

    func testPeekSchemaVersionHandlesPrefixAndLateKeyOrdering() {
        let early = Data(#"{"schema_version": 2, "note_id": "a", "strokes": []}"#.utf8)
        XCTAssertEqual(StrokeDocument.peekSchemaVersion(early), 2)

        let padding = String(repeating: " ", count: 1500)
        let late = Data("{\"note_id\":\"a\",\"strokes\":[],\(padding)\"schema_version\":3}".utf8)
        XCTAssertEqual(StrokeDocument.peekSchemaVersion(late), 3)
    }

    func testLongNoteMidWritingSaveAndPreviewFlush() async throws {
        let strokes = (0..<500).map { makeStroke(index: $0) }
        let note = try store.createNote(title: "Long Note", in: "", paper: .default)
        let session = NoteSession(store: store, summary: note, strokesHash: try bundle(note).strokesHashAtLoad)

        let d1 = PKDrawing(strokes: strokes)
        _ = try await session.save(drawing: d1, paper: .default, textBoxes: [], writePreview: false)
        var d2 = d1
        d2.strokes.append(makeStroke(index: 500))
        _ = try await session.save(drawing: d2, paper: .default, textBoxes: [], writePreview: false)
        try await session.flushPreviewIfNeeded()

        XCTAssertEqual(try bundle(note).drawing.strokes.count, 501)
        let svg = try String(contentsOf: sidecar(note, "preview.svg"), encoding: .utf8)
        XCTAssertTrue(svg.contains("<path "))
    }
}
