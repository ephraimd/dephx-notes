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

    public init(store: VaultStore, summary: NoteSummary, strokesHash: String?) {
        self.store = store
        self.summary = summary
        self.strokesHash = strokesHash
    }

    /// Saves the page. When another device changed the note, this version goes into a copy and the
    /// session carries on saving into that copy, so later saves do not make a copy each.
    public func save(drawing: PKDrawing, paper: PaperConfig, textBoxes: [TextBox]) throws -> SaveResult {
        do {
            let result = try store.saveNote(summary: summary, drawing: drawing, paper: paper,
                                            textBoxes: textBoxes, expectedStrokesHash: strokesHash)
            strokesHash = result.strokesHash
            summary = result.summary
            return result
        } catch VaultError.partialSave(let written) {
            strokesHash = written
            throw VaultError.partialSave(strokesHash: written)
        }
    }

    /// Keeps the page as a new note when saving the original keeps failing, and carries on in the copy.
    public func saveAsCopy(drawing: PKDrawing, paper: PaperConfig, textBoxes: [TextBox]) throws -> SaveResult {
        let result = try store.saveCopy(of: summary, drawing: drawing, paper: paper, textBoxes: textBoxes)
        strokesHash = result.strokesHash
        summary = result.summary
        return result
    }

    public func rename(to title: String) throws -> NoteSummary {
        summary = try store.renameNote(summary, to: title)
        return summary
    }
}
