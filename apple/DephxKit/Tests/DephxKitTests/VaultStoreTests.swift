import PencilKit
import XCTest
@testable import DephxKit

final class VaultStoreTests: XCTestCase {
    private var root: URL!
    private var store: VaultStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("vault-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = VaultStore(root: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ text: String, _ path: String) throws {
        try FileIO.write(Data(text.utf8), to: root.appendingPathComponent(path))
    }

    private func read(_ path: String) throws -> String {
        String(decoding: try Data(contentsOf: root.appendingPathComponent(path)), as: UTF8.self)
    }

    private func sampleDrawing(y: CGFloat = 100) -> PKDrawing {
        let points = (0..<20).map { i in
            PKStrokePoint(location: CGPoint(x: 50 + CGFloat(i) * 10, y: y), timeOffset: Double(i) * 0.01,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
        return PKDrawing(strokes: [stroke])
    }

    private func loaded(_ note: NoteSummary) throws -> NoteBundle {
        guard case .loaded(let bundle) = try store.loadNote(note) else {
            XCTFail("expected a loaded note")
            throw VaultError.notFound(note.relativePath)
        }
        return bundle
    }

    // MARK: Scanning

    func testScanFindsNestedFoldersAndOnlyHandwrittenNotes() throws {
        let work = try store.createFolder(named: "Work", in: "")
        let sub = try store.createFolder(named: "Sub", in: work)
        let note = try store.createNote(title: "Ideas", in: sub, paper: .default)
        let obsidian = "---\naliases: [x]\n---\n# Plain\nSome [[link]]\n"
        try write(obsidian, "Work/Plain.md")
        try write("no frontmatter", "Loose.md")
        try write("{}", ".obsidian/workspace.json")
        let plainBefore = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("Work/Plain.md").path)

        let snapshot = try store.scan()

        XCTAssertEqual(snapshot.notes.map(\.relativePath), ["Work/Sub/Ideas.md"])
        XCTAssertEqual(snapshot.notes.first?.id, note.id)
        XCTAssertEqual(snapshot.notes.first?.title, "Ideas")
        XCTAssertEqual(snapshot.notes.first?.folderPath, "Work/Sub")
        XCTAssertEqual(snapshot.root.allFolders.map(\.relativePath), ["", "Work", "Work/Sub"])
        XCTAssertEqual(try read("Work/Plain.md"), obsidian)
        let plainAfter = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("Work/Plain.md").path)
        XCTAssertEqual(plainBefore[.modificationDate] as? Date, plainAfter[.modificationDate] as? Date)
    }

    func testScanLeavesCloudOnlyMarkdownOutAndCountsIt() throws {
        try write("", ".Maybe Obsidian.md.icloud")
        let snapshot = try store.scan()
        XCTAssertTrue(snapshot.notes.isEmpty)
        XCTAssertEqual(snapshot.pendingDownloads, 1)
    }

    func testScanGivesACopiedNoteItsOwnId() throws {
        let note = try store.createNote(title: "Original", in: "", paper: .default)
        _ = try store.saveNote(summary: note, drawing: sampleDrawing(), paper: .default,
                               expectedStrokesHash: try loaded(note).strokesHashAtLoad)
        try FileManager.default.copyItem(at: root.appendingPathComponent("Original.md"),
                                         to: root.appendingPathComponent("Original copy.md"))

        let notes = try store.scan().notes
        XCTAssertEqual(notes.count, 2)
        XCTAssertEqual(Set(notes.map(\.id)).count, 2, "copies must not share ink")
        let copy = try XCTUnwrap(notes.first { $0.title == "Original copy" })
        XCTAssertEqual(try loaded(copy).drawing.strokes.count, 1, "the copy keeps its ink")
        XCTAssertEqual(try store.scan().notes.count, 2, "a second scan finds no duplicates")
    }

    // MARK: Names

    func testCreateAndRenameNeverOverwrite() throws {
        let a = try store.createNote(title: "Ideas", in: "", paper: .default)
        let b = try store.createNote(title: "Ideas", in: "", paper: .default)
        XCTAssertEqual(a.title, "Ideas")
        XCTAssertEqual(b.title, "Ideas 2")
        let renamed = try store.renameNote(b, to: "Ideas")
        XCTAssertEqual(renamed.title, "Ideas 2", "renaming onto an existing name picks a free one")
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertEqual(try store.createFolder(named: "Work", in: ""), "Work")
        XCTAssertEqual(try store.createFolder(named: "Work", in: ""), "Work 2")
    }

    func testOddTitlesBecomeValidNames() throws {
        let note = try store.createNote(title: "Q3/Q4: plan", in: "", paper: .default)
        XCTAssertEqual(note.title, "Q3-Q4- plan")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Q3-Q4- plan.md").path))
        let renamed = try store.renameNote(note, to: "../../escape")
        XCTAssertEqual(renamed.relativePath, "-..-escape.md")
    }

    func testRenameUpdatesTheHeading() throws {
        let note = try store.createNote(title: "Draft", in: "", paper: .default)
        let renamed = try store.renameNote(note, to: "Final")
        XCTAssertTrue(try read("Final.md").contains("# Final"))
        XCTAssertEqual(try store.scan().notes.map(\.id), [renamed.id])
    }

    // MARK: Saving and reopening

    func testSaveWritesAllFiveFilesAndReopens() throws {
        let note = try store.createNote(title: "Ink", in: "", paper: PaperConfig(style: .grid, density: .wide))
        let bundle = try loaded(note)
        let result = try store.saveNote(summary: note, drawing: sampleDrawing(), paper: bundle.document.paper,
                                        expectedStrokesHash: bundle.strokesHashAtLoad)
        XCTAssertFalse(result.savedAsCopy)
        let sidecar = ".dephx/notes/\(note.id)/"
        for name in ["strokes.json", "drawing.pkdrawing", "drawing.meta.json", "preview.svg"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(sidecar + name).path), name)
        }
        XCTAssertTrue(try read(sidecar + "drawing.meta.json").contains(result.strokesHash))
        XCTAssertTrue(try read("Ink.md").contains("paper: grid"))
        XCTAssertTrue(try read(".dephx/README.md").contains("strokes.json"))

        let reopened = try loaded(note)
        XCTAssertEqual(reopened.drawing.strokes.count, 1)
        XCTAssertEqual(reopened.document.paper.style, .grid)
        XCTAssertEqual(reopened.strokesHashAtLoad, result.strokesHash)
        XCTAssertFalse(reopened.readOnly)
    }

    func testHandEditedStrokesFileIsRebuiltOnOpen() throws {
        let note = try store.createNote(title: "Ink", in: "", paper: .default)
        _ = try store.saveNote(summary: note, drawing: sampleDrawing(), paper: .default,
                               expectedStrokesHash: try loaded(note).strokesHashAtLoad)
        let strokesURL = root.appendingPathComponent(".dephx/notes/\(note.id)/strokes.json")
        var doc = try StrokeDocument.decode(Data(contentsOf: strokesURL))
        doc.strokes.append(doc.strokes[0])
        try doc.encodedJSON().write(to: strokesURL)
        XCTAssertEqual(try loaded(note).drawing.strokes.count, 2, "another app's edit wins over the stale cache")
    }

    func testSaveAfterAnotherDeviceChangedTheNoteWritesACopy() throws {
        let note = try store.createNote(title: "Shared", in: "", paper: .default)
        let opened = try loaded(note)
        // Another device saves first.
        let other = try store.saveNote(summary: note, drawing: sampleDrawing(y: 300), paper: .default,
                                       expectedStrokesHash: opened.strokesHashAtLoad)
        XCTAssertFalse(other.savedAsCopy)
        // This device saves with its stale view of the note.
        let mine = try store.saveNote(summary: note, drawing: sampleDrawing(y: 100), paper: .default,
                                      expectedStrokesHash: opened.strokesHashAtLoad)
        XCTAssertTrue(mine.savedAsCopy)
        XCTAssertEqual(mine.summary.title, "Shared 2")
        XCTAssertNotEqual(mine.summary.id, note.id)
        let original = try loaded(note).drawing
        XCTAssertEqual(original.bounds.midY, 300, accuracy: 5, "the other device's ink is untouched")
    }

    func testNewerSchemaIsNeverSavedOver() throws {
        let note = try store.createNote(title: "Future", in: "", paper: .default)
        let strokesURL = root.appendingPathComponent(".dephx/notes/\(note.id)/strokes.json")
        let future = #"{"schema_version":2,"note_id":"\#(note.id)","paper":{"style":"lined","density":"medium"},"strokes":[],"brand_new_field":true}"#
        try Data(future.utf8).write(to: strokesURL)
        let bundle = try loaded(note)
        XCTAssertTrue(bundle.readOnly)
        XCTAssertThrowsError(try store.saveNote(summary: note, drawing: PKDrawing(), paper: .default,
                                                expectedStrokesHash: bundle.strokesHashAtLoad))
        XCTAssertEqual(String(decoding: try Data(contentsOf: strokesURL), as: UTF8.self), future)
    }

    func testCloudOnlyNoteReportsNotDownloaded() throws {
        let note = try store.createNote(title: "Cloud", in: "", paper: .default)
        let strokesURL = root.appendingPathComponent(".dephx/notes/\(note.id)/strokes.json")
        try FileManager.default.moveItem(at: strokesURL, to: FileIO.placeholderURL(for: strokesURL))
        guard case .notDownloaded = try store.loadNote(note) else { return XCTFail("must not open as empty") }
    }

    func testCompanionKeepsUserEditsAcrossSaves() throws {
        let note = try store.createNote(title: "Kept", in: "", paper: .default)
        var raw = try read("Kept.md")
        raw = raw.replacingOccurrences(of: "type: handwritten", with: "type: handwritten\naliases: [k]")
        raw += "\nMy own line from Obsidian.\n"
        try write(raw, "Kept.md")
        _ = try store.saveNote(summary: note, drawing: sampleDrawing(), paper: .default,
                               expectedStrokesHash: try loaded(note).strokesHashAtLoad)
        let after = try read("Kept.md")
        XCTAssertTrue(after.contains("aliases: [k]"))
        XCTAssertTrue(after.contains("My own line from Obsidian."))
    }

    // MARK: Moving

    func testMoveNoteKeepsInkAndFixesPreviewPath() throws {
        let note = try store.createNote(title: "Trip", in: "", paper: .default)
        _ = try store.saveNote(summary: note, drawing: sampleDrawing(), paper: .default,
                               expectedStrokesHash: try loaded(note).strokesHashAtLoad)
        let deep = try store.createFolder(named: "B", in: try store.createFolder(named: "A", in: ""))
        let moved = try store.moveNote(note, toFolder: deep)
        XCTAssertEqual(moved.relativePath, "A/B/Trip.md")
        XCTAssertTrue(try read("A/B/Trip.md").contains("](../../.dephx/notes/\(note.id)/preview.svg)"))
        XCTAssertEqual(try loaded(moved).drawing.strokes.count, 1)
    }

    func testMoveFolderFixesPreviewPathsInside() throws {
        let a = try store.createFolder(named: "A", in: "")
        let b = try store.createFolder(named: "B", in: "")
        let note = try store.createNote(title: "N", in: a, paper: .default)
        let newPath = try store.moveFolder(a, into: b)
        XCTAssertEqual(newPath, "B/A")
        XCTAssertTrue(try read("B/A/N.md").contains("](../../.dephx/notes/\(note.id)/preview.svg)"))
        XCTAssertThrowsError(try store.moveFolder("B", into: "B/A"))
        XCTAssertThrowsError(try store.moveFolder("B", into: "B"))
    }

    // MARK: Trash

    func testTrashFolderCountsNotesAndOtherFilesAndDestroysNothing() throws {
        let work = try store.createFolder(named: "Work", in: "")
        let sub = try store.createFolder(named: "Sub", in: work)
        let n1 = try store.createNote(title: "One", in: work, paper: .default)
        _ = try store.createNote(title: "Two", in: sub, paper: .default)
        try write("# from Obsidian", "Work/Plain.md")
        try write("img", "Work/Sub/photo.png")

        XCTAssertEqual(try store.trashReport(forFolder: work), TrashReport(noteCount: 2, otherFileCount: 2))
        try store.trashFolder(work)

        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Work").path))
        let trashed = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(".dephx/trash").path)
        XCTAssertEqual(trashed.count, 1)
        let trashedWork = root.appendingPathComponent(".dephx/trash/\(trashed[0])")
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashedWork.appendingPathComponent("Plain.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashedWork.appendingPathComponent("Sub/photo.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(".dephx/notes/\(n1.id)/strokes.json").path),
                      "ink stays so the note can be restored")
        XCTAssertTrue(try store.scan().notes.isEmpty)
        XCTAssertThrowsError(try store.trashFolder(""))
    }

    func testTrashNoteThenRestoreByMovingBack() throws {
        let note = try store.createNote(title: "Gone", in: "", paper: .default)
        _ = try store.saveNote(summary: note, drawing: sampleDrawing(), paper: .default,
                               expectedStrokesHash: try loaded(note).strokesHashAtLoad)
        try store.trashNote(note)
        XCTAssertTrue(try store.scan().notes.isEmpty)
        let trashDir = root.appendingPathComponent(".dephx/trash")
        let name = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: trashDir.path).first)
        try FileManager.default.moveItem(at: trashDir.appendingPathComponent(name), to: root.appendingPathComponent("Gone.md"))
        let restored = try XCTUnwrap(try store.scan().notes.first)
        XCTAssertEqual(try loaded(restored).drawing.strokes.count, 1)
    }

    func testRejectsPathTraversal() {
        XCTAssertThrowsError(try store.createFolder(named: "x", in: "../outside"))
        XCTAssertThrowsError(try store.trashFolder("../outside"))
    }
}
