import Foundation
import PencilKit

/// All vault file operations. The vault folder on disk is the only source of truth: nothing here
/// caches state between calls. Safe to call from any background thread; saves are serialized.
public final class VaultStore: @unchecked Sendable {
    public let root: URL
    private let saveLock = NSLock()

    public static let dephxFolder = ".dephx"
    private static let headerBytes = 4096
    private static let skippedFolders: Set<String> = [".dephx", ".obsidian", ".git", ".trash"]

    public init(root: URL) {
        self.root = root
    }

    var dephxURL: URL { root.appendingPathComponent(Self.dephxFolder) }
    var trashURL: URL { dephxURL.appendingPathComponent("trash") }
    func sidecarURL(_ id: String) -> URL { dephxURL.appendingPathComponent("notes").appendingPathComponent(id) }

    enum Sidecar {
        static let strokes = "strokes.json"
        static let pkdrawing = "drawing.pkdrawing"
        static let meta = "drawing.meta.json"
        static let preview = "preview.svg"
    }

    // MARK: Scanning

    public func scan() throws -> VaultSnapshot {
        var notes: [NoteSummary] = []
        var pending = 0
        var seenIds: Set<String> = []
        let tree = try scanFolder(relativePath: "", name: "All Notes", notes: &notes, pending: &pending, seenIds: &seenIds)
        return VaultSnapshot(root: tree, notes: notes, pendingDownloads: pending)
    }

    private func scanFolder(relativePath: String, name: String, notes: inout [NoteSummary],
                            pending: inout Int, seenIds: inout Set<String>) throws -> FolderNode {
        let url = try FileIO.safeChild(relativePath, of: root)
        let entries = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var children: [FolderNode] = []
        for entry in entries {
            let entryName = entry.lastPathComponent
            let childPath = relativePath.isEmpty ? entryName : "\(relativePath)/\(entryName)"
            if let realName = FileIO.realName(ofPlaceholder: entryName) {
                // A cloud-only file. A `.md` cannot be identified until it arrives, so it is left out
                // of this scan (it may be an Obsidian note) and its download is started.
                if realName.lowercased().hasSuffix(".md") {
                    FileIO.startDownload(url.appendingPathComponent(realName))
                    pending += 1
                }
                continue
            }
            if entryName.hasPrefix(".") || Self.skippedFolders.contains(entryName) { continue }
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                children.append(try scanFolder(relativePath: childPath, name: entryName,
                                               notes: &notes, pending: &pending, seenIds: &seenIds))
                continue
            }
            guard entryName.lowercased().hasSuffix(".md"),
                  let info = CompanionMarkdown.parseHeader(Self.readHeader(entry)) else { continue }
            var noteId = info.id
            if seenIds.contains(noteId) {
                // A copied note (for example duplicated in the Files app) must not share ink.
                noteId = (try? giveNewId(noteRelativePath: childPath, oldId: noteId, paper: info.paper)) ?? noteId
            }
            seenIds.insert(noteId)
            let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            notes.append(NoteSummary(id: noteId, relativePath: childPath,
                                     title: String(entryName.dropLast(3)), folderPath: relativePath,
                                     modified: modified, paper: info.paper))
        }
        return FolderNode(relativePath: relativePath, name: name, children: children)
    }

    private static func readHeader(_ url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: headerBytes)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private func giveNewId(noteRelativePath: String, oldId: String, paper: PaperStyle) throws -> String {
        let newId = UUID().uuidString.lowercased()
        let oldSidecar = sidecarURL(oldId)
        if FileManager.default.fileExists(atPath: oldSidecar.path) {
            try FileIO.copy(oldSidecar, to: sidecarURL(newId))
            // The copied strokes.json still names the old note; rewrite it with the new id.
            let strokesURL = sidecarURL(newId).appendingPathComponent(Sidecar.strokes)
            if let data = try? FileIO.read(strokesURL), var doc = try? StrokeDocument.decode(data) {
                doc.noteId = newId
                let newData = try doc.encodedJSON()
                try FileIO.write(newData, to: strokesURL)
                // The cache no longer matches, so the next open rebuilds from strokes.json.
                try? FileManager.default.removeItem(at: sidecarURL(newId).appendingPathComponent(Sidecar.meta))
            }
        }
        let mdURL = try FileIO.safeChild(noteRelativePath, of: root)
        let raw = String(decoding: try FileIO.read(mdURL), as: UTF8.self)
        let title = String(mdURL.lastPathComponent.dropLast(3))
        let patched = CompanionMarkdown.patch(raw, id: newId, title: title, paper: paper, updated: Date(),
                                              relativePreviewPath: CompanionMarkdown.previewPath(noteRelativePath: noteRelativePath, noteId: newId))
        try FileIO.write(Data(patched.utf8), to: mdURL)
        return newId
    }

    // MARK: Folders

    /// Creates a folder and returns its relative path. Never replaces an existing folder.
    public func createFolder(named name: String, in parentPath: String) throws -> String {
        let parent = try FileIO.safeChild(parentPath, of: root)
        let folderName = FileIO.uniqueName(base: FileIO.cleanTitle(name), ext: nil, in: parent)
        try FileManager.default.createDirectory(at: parent.appendingPathComponent(folderName), withIntermediateDirectories: true)
        return Self.join(parentPath, folderName)
    }

    public func renameFolder(_ path: String, to name: String) throws -> String {
        guard !path.isEmpty else { throw VaultError.cannotTrashVaultRoot }
        let source = try FileIO.safeChild(path, of: root)
        let parentPath = Self.parent(of: path)
        let cleaned = FileIO.cleanTitle(name)
        if cleaned == source.lastPathComponent { return path }
        let newName = FileIO.uniqueName(base: cleaned, ext: nil, in: source.deletingLastPathComponent(),
                                        excluding: source.lastPathComponent)
        if newName == source.lastPathComponent { return path }
        try FileIO.move(source, to: source.deletingLastPathComponent().appendingPathComponent(newName))
        return Self.join(parentPath, newName)
    }

    /// Moves a folder (with everything in it) into another folder and returns its new path.
    public func moveFolder(_ path: String, into destinationPath: String) throws -> String {
        guard !path.isEmpty else { throw VaultError.cannotTrashVaultRoot }
        if destinationPath == path || destinationPath.hasPrefix(path + "/") {
            throw VaultError.cannotMoveFolderIntoItself
        }
        if Self.parent(of: path) == destinationPath { return path }
        let source = try FileIO.safeChild(path, of: root)
        let destination = try FileIO.safeChild(destinationPath, of: root)
        let newName = FileIO.uniqueName(base: source.lastPathComponent, ext: nil, in: destination)
        try FileIO.move(source, to: destination.appendingPathComponent(newName))
        let newPath = Self.join(destinationPath, newName)
        // Folder depth may have changed, so every preview link inside needs fixing.
        try fixPreviewPaths(inFolder: newPath)
        return newPath
    }

    public func trashReport(forFolder path: String) throws -> TrashReport {
        let url = try FileIO.safeChild(path, of: root)
        var notes = 0
        var others = 0
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey])
        while let item = enumerator?.nextObject() as? URL {
            if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { continue }
            let name = item.lastPathComponent
            if name == ".DS_Store" { continue }
            if name.lowercased().hasSuffix(".md"), CompanionMarkdown.parseHeader(Self.readHeader(item)) != nil {
                notes += 1
            } else {
                others += 1
            }
        }
        return TrashReport(noteCount: notes, otherFileCount: others)
    }

    /// Moves a folder and everything in it to `.dephx/trash/`. Nothing is destroyed.
    public func trashFolder(_ path: String) throws {
        guard !path.isEmpty else { throw VaultError.cannotTrashVaultRoot }
        try moveToTrash(try FileIO.safeChild(path, of: root))
    }

    // MARK: Notes

    public func createNote(title: String, in folderPath: String, paper: PaperConfig) throws -> NoteSummary {
        let folder = try FileIO.safeChild(folderPath, of: root)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileName = FileIO.uniqueName(base: FileIO.cleanTitle(title), ext: "md", in: folder)
        let summary = NoteSummary(id: UUID().uuidString.lowercased(), relativePath: Self.join(folderPath, fileName),
                                  title: String(fileName.dropLast(3)), folderPath: folderPath,
                                  modified: Date(), paper: paper.style)
        writeVaultReadmeIfNeeded()
        let result = try writeNoteFiles(summary: summary, drawing: PKDrawing(), paper: paper, textBoxes: [], created: Date())
        return result.summary
    }

    public func renameNote(_ note: NoteSummary, to title: String) throws -> NoteSummary {
        let source = try FileIO.safeChild(note.relativePath, of: root)
        let cleaned = FileIO.cleanTitle(title)
        if cleaned == note.title { return note }
        let folder = source.deletingLastPathComponent()
        let fileName = FileIO.uniqueName(base: cleaned, ext: "md", in: folder, excluding: source.lastPathComponent)
        if fileName == source.lastPathComponent { return note }
        let destination = folder.appendingPathComponent(fileName)
        try FileIO.move(source, to: destination)
        var renamed = note
        renamed.relativePath = Self.join(note.folderPath, fileName)
        renamed.title = String(fileName.dropLast(3))
        try patchCompanion(renamed)
        return renamed
    }

    public func moveNote(_ note: NoteSummary, toFolder folderPath: String) throws -> NoteSummary {
        if note.folderPath == folderPath { return note }
        let source = try FileIO.safeChild(note.relativePath, of: root)
        let destinationFolder = try FileIO.safeChild(folderPath, of: root)
        let fileName = FileIO.uniqueName(base: note.title, ext: "md", in: destinationFolder)
        try FileIO.move(source, to: destinationFolder.appendingPathComponent(fileName))
        var moved = note
        moved.relativePath = Self.join(folderPath, fileName)
        moved.folderPath = folderPath
        moved.title = String(fileName.dropLast(3))
        try patchCompanion(moved)
        return moved
    }

    /// Moves the note's `.md` to the trash. Its ink stays in `.dephx/notes/`, so moving the
    /// `.md` back restores the note completely.
    public func trashNote(_ note: NoteSummary) throws {
        try moveToTrash(try FileIO.safeChild(note.relativePath, of: root))
    }

    public func loadNote(_ note: NoteSummary) throws -> NoteLoadResult {
        let mdURL = try FileIO.safeChild(note.relativePath, of: root)
        let sidecar = sidecarURL(note.id)
        let strokesURL = sidecar.appendingPathComponent(Sidecar.strokes)
        for url in [mdURL, strokesURL] where FileIO.downloadState(of: url) == .notDownloaded {
            FileIO.startDownload(mdURL)
            for name in [Sidecar.strokes, Sidecar.pkdrawing, Sidecar.meta] {
                FileIO.startDownload(sidecar.appendingPathComponent(name))
            }
            return .notDownloaded
        }
        let strokesData = FileIO.downloadState(of: strokesURL) == .current ? try? FileIO.read(strokesURL) : nil
        let pkURL = sidecar.appendingPathComponent(Sidecar.pkdrawing)
        let pkData = FileIO.downloadState(of: pkURL) == .current ? try? FileIO.read(pkURL) : nil
        let cachedHash = (try? FileIO.read(sidecar.appendingPathComponent(Sidecar.meta)))
            .flatMap { try? JSONDecoder().decode(DrawingMeta.self, from: $0) }?.strokesSha256
        let reopened = PencilKitBridge.reopen(strokesJSON: strokesData, pkdrawing: pkData, cachedHash: cachedHash)
        let companion = (try? FileIO.read(mdURL)).flatMap { CompanionMarkdown.parse(String(decoding: $0, as: UTF8.self)) }
        let fallbackPaper = PaperConfig(style: companion?.paper ?? note.paper, density: .medium)
        let document = reopened.document ?? StrokeDocument(noteId: note.id, paper: fallbackPaper)
        return .loaded(NoteBundle(summary: note, drawing: reopened.drawing, document: document,
                                  readOnly: reopened.readOnly,
                                  strokesHashAtLoad: strokesData.map(Hashing.sha256Hex)))
    }

    /// Saves a note. If `strokes.json` changed on disk since the note was opened (another device
    /// edited it), the save goes into a new copy of the note instead of overwriting that change.
    public func saveNote(summary: NoteSummary, drawing: PKDrawing, paper: PaperConfig,
                         textBoxes: [TextBox] = [], expectedStrokesHash: String?) throws -> SaveResult {
        saveLock.lock()
        defer { saveLock.unlock() }
        let strokesURL = sidecarURL(summary.id).appendingPathComponent(Sidecar.strokes)
        let onDisk = try? FileIO.read(strokesURL)
        if let onDisk, let doc = try? StrokeDocument.decode(onDisk), doc.schemaVersion > StrokeDocument.currentSchemaVersion {
            throw VaultError.readOnlyNote
        }
        if let onDisk, Hashing.sha256Hex(onDisk) != expectedStrokesHash {
            let folder = try FileIO.safeChild(summary.folderPath, of: root)
            let fileName = FileIO.uniqueName(base: summary.title, ext: "md", in: folder)
            let copy = NoteSummary(id: UUID().uuidString.lowercased(), relativePath: Self.join(summary.folderPath, fileName),
                                   title: String(fileName.dropLast(3)), folderPath: summary.folderPath,
                                   modified: Date(), paper: paper.style)
            var result = try writeNoteFiles(summary: copy, drawing: drawing, paper: paper, textBoxes: textBoxes, created: Date())
            result.savedAsCopy = true
            return result
        }
        let mdURL = try FileIO.safeChild(summary.relativePath, of: root)
        let created = (try? FileIO.read(mdURL))
            .flatMap { CompanionMarkdown.parse(String(decoding: $0, as: UTF8.self)) }?.created ?? Date()
        return try writeNoteFiles(summary: summary, drawing: drawing, paper: paper, textBoxes: textBoxes, created: created)
    }

    /// Writes all five files in the order the format requires: the meta file comes after the cache
    /// it vouches for, so an interrupted save only ever leaves a stale cache.
    private func writeNoteFiles(summary: NoteSummary, drawing: PKDrawing, paper: PaperConfig,
                                textBoxes: [TextBox], created: Date) throws -> SaveResult {
        var document = PencilKitBridge.document(from: drawing, noteId: summary.id, paper: paper, textBoxes: textBoxes)
        let lowestInk = drawing.strokes.isEmpty ? 0 : Double(drawing.bounds.maxY)
        document.paper.canvasHeightPt = max(paper.canvasHeightPt, lowestInk)
        let strokesData = try document.encodedJSON()
        let hash = Hashing.sha256Hex(strokesData)
        let sidecar = sidecarURL(summary.id)
        try FileIO.write(strokesData, to: sidecar.appendingPathComponent(Sidecar.strokes))
        try FileIO.write(drawing.dataRepresentation(), to: sidecar.appendingPathComponent(Sidecar.pkdrawing))
        try FileIO.write(try JSONEncoder.sorted.encode(DrawingMeta(strokesSha256: hash)),
                         to: sidecar.appendingPathComponent(Sidecar.meta))
        try FileIO.write(Data(SVGRenderer.render(document, includePaper: true).utf8),
                         to: sidecar.appendingPathComponent(Sidecar.preview))
        let now = Date()
        var saved = summary
        saved.modified = now
        saved.paper = paper.style
        let mdURL = try FileIO.safeChild(summary.relativePath, of: root)
        let previewPath = CompanionMarkdown.previewPath(noteRelativePath: summary.relativePath, noteId: summary.id)
        let markdown: String
        if let existing = try? FileIO.read(mdURL) {
            markdown = CompanionMarkdown.patch(String(decoding: existing, as: UTF8.self), id: summary.id, title: summary.title,
                                               paper: paper.style, updated: now, relativePreviewPath: previewPath)
        } else {
            markdown = CompanionMarkdown.make(id: summary.id, title: summary.title, paper: paper.style,
                                              created: created, updated: now, relativePreviewPath: previewPath)
        }
        try FileIO.write(Data(markdown.utf8), to: mdURL)
        return SaveResult(summary: saved, strokesHash: hash, savedAsCopy: false)
    }

    // MARK: Vault README

    public func writeVaultReadmeIfNeeded() {
        let url = dephxURL.appendingPathComponent("README.md")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        let text = """
        # Dephx Notes data

        This folder belongs to Dephx Notes. Each handwritten note is a `.md` file in your folders,
        and its ink lives in `notes/<note id>/`:

        - `strokes.json`: the handwriting in an open format any app can read (schema_version 1).
        - `preview.svg`: a picture of the page that opens in any browser.
        - `drawing.pkdrawing` and `drawing.meta.json`: a fast-loading copy for Apple devices.

        Deleted notes and folders are moved to `trash/`. Move a `.md` back into a folder to restore it.

        """
        try? FileIO.write(Data(text.utf8), to: url)
    }

    // MARK: Helpers

    private func patchCompanion(_ note: NoteSummary) throws {
        let url = try FileIO.safeChild(note.relativePath, of: root)
        let raw = String(decoding: try FileIO.read(url), as: UTF8.self)
        let patched = CompanionMarkdown.patch(raw, id: note.id, title: note.title, paper: note.paper, updated: Date(),
                                              relativePreviewPath: CompanionMarkdown.previewPath(noteRelativePath: note.relativePath, noteId: note.id))
        try FileIO.write(Data(patched.utf8), to: url)
    }

    private func fixPreviewPaths(inFolder path: String) throws {
        let folder = try FileIO.safeChild(path, of: root)
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        while let item = enumerator?.nextObject() as? URL {
            guard item.pathExtension.lowercased() == "md",
                  let raw = try? FileIO.read(item),
                  let info = CompanionMarkdown.parse(String(decoding: raw, as: UTF8.self)) else { continue }
            let relative = String(item.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
            let note = NoteSummary(id: info.id, relativePath: relative, title: String(item.lastPathComponent.dropLast(3)),
                                   folderPath: Self.parent(of: relative), modified: Date(), paper: info.paper)
            try patchCompanion(note)
        }
    }

    private func moveToTrash(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw VaultError.notFound(url.lastPathComponent) }
        try FileManager.default.createDirectory(at: trashURL, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = "\(formatter.string(from: Date()))-\(url.deletingPathExtension().lastPathComponent)"
        let ext = url.pathExtension.isEmpty ? nil : url.pathExtension
        try FileIO.move(url, to: trashURL.appendingPathComponent(FileIO.uniqueName(base: base, ext: ext, in: trashURL)))
    }

    static func join(_ folder: String, _ name: String) -> String {
        folder.isEmpty ? name : "\(folder)/\(name)"
    }

    static func parent(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }
}

struct DrawingMeta: Codable {
    var strokesSha256: String
    enum CodingKeys: String, CodingKey { case strokesSha256 = "strokes_sha256" }
}

extension JSONEncoder {
    static var sorted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}
