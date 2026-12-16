import Foundation
import PencilKit

/// The file side of one open note. Saves and renames run one at a time, and each reads the note's
/// current name and last written hash when it runs, not when it was asked for. That keeps a save
/// queued behind a rename from writing the old file name, and a save queued behind another save
/// from mistaking that save for a change made on another device.
public actor NoteSession {
    public private(set) var summary: NoteSummary
    private var strokesHash: String?
    private let store: VaultStore
    private let strokeCache = PencilKitBridge.StrokeCache()
    private var pendingPreviewDocument: StrokeDocument?

    public init(store: VaultStore, summary: NoteSummary, strokesHash: String?) {
        self.store = store
        self.summary = summary
        self.strokesHash = strokesHash
    }

    /// Saves the page. When another device changed the note, this version goes into a copy and the
    /// session carries on saving into that copy, so later saves do not make a copy each.
    /// Pass `writePreview: false` during mid-writing autosaves, then call `flushPreviewIfNeeded()`
    /// when the note closes or moves to the background.
    public func save(drawing: PKDrawing, paper: PaperConfig, textBoxes: [TextBox],
                     writePreview: Bool = true) throws -> SaveResult {
        do {
            let written = try store.saveNoteWithDocument(summary: summary, drawing: drawing, paper: paper,
                                                         textBoxes: textBoxes, expectedStrokesHash: strokesHash,
                                                         writePreview: writePreview, strokeCache: strokeCache)
            strokesHash = written.result.strokesHash
            summary = written.result.summary
            pendingPreviewDocument = (writePreview || written.result.savedAsCopy) ? nil : written.document
            return written.result
        } catch VaultError.partialSave(let written) {
            strokesHash = written
            throw VaultError.partialSave(strokesHash: written)
        }
    }

    /// Writes `preview.svg` once if earlier mid-writing saves skipped it. No-op when already current.
    public func flushPreviewIfNeeded() throws {
        guard let doc = pendingPreviewDocument else { return }
        try store.writePreview(for: summary.id, document: doc)
        pendingPreviewDocument = nil
    }

    /// Keeps the page as a new note when saving the original keeps failing, and carries on in the copy.
    public func saveAsCopy(drawing: PKDrawing, paper: PaperConfig, textBoxes: [TextBox]) throws -> SaveResult {
        let result = try store.saveCopy(of: summary, drawing: drawing, paper: paper,
                                        textBoxes: textBoxes, strokeCache: strokeCache)
        strokesHash = result.strokesHash
        summary = result.summary
        pendingPreviewDocument = nil
        return result
    }

    public func rename(to title: String) throws -> NoteSummary {
        summary = try store.renameNote(summary, to: title)
        return summary
    }
}
