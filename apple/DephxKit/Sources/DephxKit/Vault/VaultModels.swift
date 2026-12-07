import Foundation
import PencilKit

/// A folder in the vault. `relativePath` is "" for the vault root.
public struct FolderNode: Identifiable, Hashable, Sendable {
    public var relativePath: String
    public var name: String
    public var children: [FolderNode]
    public var id: String { relativePath }

    public init(relativePath: String, name: String, children: [FolderNode] = []) {
        self.relativePath = relativePath
        self.name = name
        self.children = children
    }

    /// This folder and every folder below it, depth first.
    public var allFolders: [FolderNode] { [self] + children.flatMap(\.allFolders) }
}

/// What the library needs to show a note without opening it.
public struct NoteSummary: Identifiable, Hashable, Sendable {
    public var id: String
    /// Vault-relative path of the companion `.md`, e.g. "Work/Ideas.md".
    public var relativePath: String
    public var title: String
    /// Vault-relative folder path, "" for the root.
    public var folderPath: String
    public var modified: Date
    public var paper: PaperStyle

    public init(id: String, relativePath: String, title: String, folderPath: String, modified: Date, paper: PaperStyle) {
        self.id = id
        self.relativePath = relativePath
        self.title = title
        self.folderPath = folderPath
        self.modified = modified
        self.paper = paper
    }
}

public struct VaultSnapshot: Sendable {
    public var root: FolderNode
    public var notes: [NoteSummary]
    /// Files still coming down from iCloud Drive; a later scan will pick them up.
    public var pendingDownloads: Int
}

public struct TrashReport: Equatable, Sendable {
    public var noteCount: Int
    public var otherFileCount: Int
}

public struct NoteBundle {
    public var summary: NoteSummary
    public var drawing: PKDrawing
    public var document: StrokeDocument
    /// True for a note from a newer app version or a damaged one: shown, never saved over.
    public var readOnly: Bool
    /// SHA-256 of `strokes.json` as it was when opened, so a save can tell if another device changed it.
    public var strokesHashAtLoad: String?
}

public enum NoteLoadResult {
    case loaded(NoteBundle)
    /// The note is still in iCloud Drive only; its download has been started.
    case notDownloaded
}

public struct SaveResult: Sendable {
    public var summary: NoteSummary
    /// Hash of the `strokes.json` just written; pass it as `expectedStrokesHash` on the next save.
    public var strokesHash: String
    /// True when the note had changed on another device, so this save went into a new copy instead.
    public var savedAsCopy: Bool
}

/// A deleted note or folder waiting in `.dephx/trash/`, shown as Recently Deleted.
public struct TrashedItem: Identifiable, Hashable, Sendable {
    /// The item's name inside the trash folder, e.g. "20261208-101500-Ideas.md".
    public var fileName: String
    /// The name the person knew it by, e.g. "Ideas".
    public var name: String
    public var isFolder: Bool
    public var deletedAt: Date
    public var id: String { fileName }
}

public enum VaultError: Error, Equatable {
    case notFound(String)
    case cannotMoveFolderIntoItself
    case cannotTrashVaultRoot
    case readOnlyNote
    /// The newest version of a note file is still coming down from iCloud Drive; try again shortly.
    case stillDownloading
    /// The save stopped part way. `strokes.json` was written with this hash, so the next save of the
    /// same note must expect it rather than treat it as a change from another device.
    case partialSave(strokesHash: String)
}
