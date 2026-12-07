import PencilKit
import XCTest
@testable import DephxKit

/// Regression tests for the v1 review findings that could lose or hide handwriting.
final class SafetyTests: XCTestCase {
    private var root: URL!
    private var store: VaultStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("safety-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = VaultStore(root: root)
    }

    override func tearDownWithError() throws {
        if let enumerator = FileManager.default.enumerator(atPath: root.path) {
            for case let path as String in enumerator {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent(path).path)
            }
        }
        try? FileManager.default.removeItem(at: root)
    }

    private func drawing(strokes count: Int, y: CGFloat = 100) -> PKDrawing {
        PKDrawing(strokes: (0..<count).map { i in
            let points = (0..<10).map { j in
                PKStrokePoint(location: CGPoint(x: 40 + CGFloat(j) * 8, y: y + CGFloat(i) * 30), timeOffset: Double(j) * 0.01,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
        })
    }

    private func bundle(_ note: NoteSummary) throws -> NoteBundle {
        guard case .loaded(let b) = try store.loadNote(note) else { throw VaultError.notFound("not loaded") }
        return b
    }

    private func sidecar(_ note: NoteSummary, _ name: String) -> URL {
        root.appendingPathComponent(".dephx/notes/\(note.id)/\(name)")
    }

    private func lock(_ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
    }

    // Finding 1: a fast-load copy from an older save must never be trusted.
    func testStaleFastLoadCopyIsNotTrusted() throws {
        let note = try store.createNote(title: "Synced", in: "", paper: .default)
        let first = try store.saveNote(summary: note, drawing: drawing(strokes: 1), paper: .default,
                                       expectedStrokesHash: try bundle(note).strokesHashAtLoad)
        let oldCache = try Data(contentsOf: sidecar(note, "drawing.pkdrawing"))
        _ = try store.saveNote(summary: note, drawing: drawing(strokes: 4), paper: .default, expectedStrokesHash: first.strokesHash)
        // iCloud delivered the new strokes.json and meta, but the old fast-load copy is still here.
        try oldCache.write(to: sidecar(note, "drawing.pkdrawing"))
        XCTAssertEqual(try bundle(note).drawing.strokes.count, 4)
    }

    // Finding 2: unreadable is not missing.
    func testUnreadableStrokesOpensReadOnlyAndIsNeverSavedOver() throws {
        let note = try store.createNote(title: "Locked", in: "", paper: .default)
        let saved = try store.saveNote(summary: note, drawing: drawing(strokes: 5), paper: .default,
                                       expectedStrokesHash: try bundle(note).strokesHashAtLoad)
        let strokesURL = sidecar(note, "strokes.json")
        let before = try Data(contentsOf: strokesURL)
        try lock(strokesURL)
        XCTAssertTrue(try bundle(note).readOnly)
        XCTAssertThrowsError(try store.saveNote(summary: note, drawing: drawing(strokes: 1), paper: .default,
                                                expectedStrokesHash: saved.strokesHash))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: strokesURL.path)
        XCTAssertEqual(try Data(contentsOf: strokesURL), before)
    }

    // Finding 3: ink that has not arrived yet is waited for, never shown as a blank page.
    func testMissingInkIsWaitedForNotOpenedBlank() throws {
        let note = try store.createNote(title: "Arriving", in: "", paper: .default)
        _ = try store.saveNote(summary: note, drawing: drawing(strokes: 2), paper: .default,
                               expectedStrokesHash: try bundle(note).strokesHashAtLoad)
        try FileManager.default.removeItem(at: root.appendingPathComponent(".dephx/notes/\(note.id)"))
        guard case .notDownloaded = try store.loadNote(note) else { return XCTFail("must wait for the ink") }
    }

    // Finding 5: the person's own text in the companion is never replaced.
    func testUnreadableCompanionIsNotReplaced() throws {
        let note = try store.createNote(title: "Mine", in: "", paper: .default)
        let hash = try bundle(note).strokesHashAtLoad
        let md = root.appendingPathComponent("Mine.md")
        try (String(contentsOf: md, encoding: .utf8) + "\nMy Obsidian paragraph.\n").write(to: md, atomically: true, encoding: .utf8)
        try lock(md)
        XCTAssertThrowsError(try store.saveNote(summary: note, drawing: drawing(strokes: 1), paper: .default, expectedStrokesHash: hash))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: md.path)
        XCTAssertTrue(try String(contentsOf: md, encoding: .utf8).contains("My Obsidian paragraph."))
    }

    // Finding 6: a save never recreates a companion that was renamed or removed elsewhere.
    func testSaveNeverRecreatesAMissingCompanion() throws {
        let note = try store.createNote(title: "Moved Away", in: "", paper: .default)
        let hash = try bundle(note).strokesHashAtLoad
        try FileManager.default.moveItem(at: root.appendingPathComponent("Moved Away.md"),
                                         to: root.appendingPathComponent("Renamed In Files.md"))
        XCTAssertThrowsError(try store.saveNote(summary: note, drawing: drawing(strokes: 1), paper: .default, expectedStrokesHash: hash))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Moved Away.md").path))
        XCTAssertEqual(try store.scan().notes.count, 1)
    }

    // Finding 7: after a partly finished save, the written hash is known so a retry is not a "conflict".
    func testPartialSaveReportsWhatItWrote() throws {
        let note = try store.createNote(title: "Partial", in: "", paper: .default)
        let hash = try bundle(note).strokesHashAtLoad
        let preview = sidecar(note, "preview.svg")
        try FileManager.default.removeItem(at: preview)
        try FileManager.default.createDirectory(at: preview.appendingPathComponent("blocker"), withIntermediateDirectories: true)
        var written: String?
        do {
            _ = try store.saveNote(summary: note, drawing: drawing(strokes: 2), paper: .default, expectedStrokesHash: hash)
            XCTFail("expected the save to fail")
        } catch VaultError.partialSave(let h) {
            written = h
        }
        XCTAssertEqual(written, Hashing.sha256Hex(try Data(contentsOf: sidecar(note, "strokes.json"))))
        try FileManager.default.removeItem(at: preview)
        let retry = try store.saveNote(summary: note, drawing: drawing(strokes: 2), paper: .default, expectedStrokesHash: written)
        XCTAssertFalse(retry.savedAsCopy)
    }

    // Finding 9: one unreadable folder does not hide the whole library.
    func testScanSkipsAnUnreadableFolder() throws {
        _ = try store.createNote(title: "Visible", in: "", paper: .default)
        let locked = try store.createFolder(named: "Locked", in: "")
        _ = try store.createNote(title: "Inside", in: locked, paper: .default)
        try lock(root.appendingPathComponent(locked))
        XCTAssertEqual(try store.scan().notes.map(\.title), ["Visible"])
    }

    // Finding 10: deleted notes and folders can be brought back inside the app.
    func testRecentlyDeletedListsAndRestores() throws {
        let note = try store.createNote(title: "Gone", in: "", paper: .default)
        _ = try store.saveNote(summary: note, drawing: drawing(strokes: 3), paper: .default,
                               expectedStrokesHash: try bundle(note).strokesHashAtLoad)
        let folder = try store.createFolder(named: "Old Work", in: "")
        _ = try store.createNote(title: "Inside", in: folder, paper: .default)
        try store.trashNote(note)
        try store.trashFolder(folder)

        let items = try store.trashedItems()
        XCTAssertEqual(Set(items.map(\.name)), ["Gone", "Old Work"])
        XCTAssertEqual(items.first { $0.name == "Old Work" }?.isFolder, true)

        _ = try store.createNote(title: "Gone", in: "", paper: .default)
        let restored = try store.restore(try XCTUnwrap(items.first { $0.name == "Gone" }))
        XCTAssertEqual(restored, "Gone 2.md")
        _ = try store.restore(try XCTUnwrap(items.first { $0.name == "Old Work" }))
        let scan = try store.scan()
        XCTAssertEqual(Set(scan.notes.map(\.title)), ["Gone", "Gone 2", "Inside"])
        let back = try XCTUnwrap(scan.notes.first { $0.id == note.id })
        XCTAssertEqual(try bundle(back).drawing.strokes.count, 3)
        XCTAssertTrue(try store.trashedItems().isEmpty)
    }

    func testRestoredNestedNotePointsAtItsPreviewFromTheTop() throws {
        let folder = try store.createFolder(named: "Deep", in: "")
        let note = try store.createNote(title: "Nested", in: folder, paper: .default)
        try store.trashNote(note)
        let restored = try store.restore(try XCTUnwrap(try store.trashedItems().first))
        let md = try String(contentsOf: root.appendingPathComponent(restored), encoding: .utf8)
        XCTAssertTrue(md.contains(CompanionMarkdown.previewPath(noteRelativePath: restored, noteId: note.id)))
        XCTAssertFalse(md.contains(CompanionMarkdown.previewPath(noteRelativePath: note.relativePath, noteId: note.id)))
    }

    // Findings 4, 6 and 7 at the session level: saves read the latest name and hash when they run.
    func testSessionOverlappingSavesMakeNoFalseCopy() async throws {
        let note = try store.createNote(title: "Busy", in: "", paper: .default)
        let session = NoteSession(store: store, summary: note, strokesHash: try bundle(note).strokesHashAtLoad)
        let d1 = drawing(strokes: 1)
        let d2 = drawing(strokes: 2)
        async let a = session.save(drawing: d1, paper: .default, textBoxes: [])
        async let b = session.save(drawing: d2, paper: .default, textBoxes: [])
        let results = try await [a, b]
        XCTAssertFalse(results.contains { $0.savedAsCopy })
        XCTAssertEqual(try store.scan().notes.count, 1)
    }

    func testSessionSaveAfterRenameWritesTheNewFile() async throws {
        let note = try store.createNote(title: "Before", in: "", paper: .default)
        let session = NoteSession(store: store, summary: note, strokesHash: try bundle(note).strokesHashAtLoad)
        _ = try await session.rename(to: "After")
        _ = try await session.save(drawing: drawing(strokes: 2), paper: .default, textBoxes: [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Before.md").path))
        XCTAssertEqual(try store.scan().notes.map(\.title), ["After"])
    }

    func testSessionKeepsSavingIntoTheCopyAfterAConflict() async throws {
        let note = try store.createNote(title: "Shared", in: "", paper: .default)
        let opened = try bundle(note).strokesHashAtLoad
        let session = NoteSession(store: store, summary: note, strokesHash: opened)
        _ = try store.saveNote(summary: note, drawing: drawing(strokes: 3, y: 300), paper: .default, expectedStrokesHash: opened)
        let first = try await session.save(drawing: drawing(strokes: 1), paper: .default, textBoxes: [])
        XCTAssertTrue(first.savedAsCopy)
        let second = try await session.save(drawing: drawing(strokes: 2), paper: .default, textBoxes: [])
        XCTAssertFalse(second.savedAsCopy)
        XCTAssertEqual(try store.scan().notes.count, 2, "one copy, not one per save")
    }

    // Finding 8: when the original cannot be saved, the page can still be kept as a copy.
    func testSessionSaveAsCopyLeavesTheOriginalAlone() async throws {
        let note = try store.createNote(title: "Stuck", in: "", paper: .default)
        let session = NoteSession(store: store, summary: note, strokesHash: try bundle(note).strokesHashAtLoad)
        let original = try Data(contentsOf: sidecar(note, "strokes.json"))
        let result = try await session.saveAsCopy(drawing: drawing(strokes: 2), paper: .default, textBoxes: [])
        XCTAssertEqual(result.summary.title, "Stuck 2")
        XCTAssertEqual(try Data(contentsOf: sidecar(note, "strokes.json")), original)
        XCTAssertEqual(try bundle(result.summary).drawing.strokes.count, 2)
        let next = try await session.save(drawing: drawing(strokes: 3), paper: .default, textBoxes: [])
        XCTAssertEqual(next.summary.id, result.summary.id)
        XCTAssertFalse(next.savedAsCopy)
    }

    func testDownloadedButOutdatedCountsAsNotDownloaded() {
        XCTAssertEqual(FileIO.state(forUbiquitousStatus: .current), .current)
        XCTAssertEqual(FileIO.state(forUbiquitousStatus: .downloaded), .notDownloaded)
        XCTAssertEqual(FileIO.state(forUbiquitousStatus: .notDownloaded), .notDownloaded)
        XCTAssertEqual(FileIO.state(forUbiquitousStatus: nil), .current)
    }
}
