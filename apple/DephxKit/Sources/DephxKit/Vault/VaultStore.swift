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
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .ubiquitousItemDownloadingStatusKey]
        let entries = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [])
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
                // A folder that cannot be read is left out; the rest of the library still shows.
                if let child = try? scanFolder(relativePath: childPath, name: entryName,
                                               notes: &notes, pending: &pending, seenIds: &seenIds) {
                    children.append(child)
                }
                continue
            }
            guard entryName.lowercased().hasSuffix(".md") else { continue }
            if (try? entry.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus) == .notDownloaded {
                // Reading a cloud-only file would wait for the whole download; ask for it and list it next scan.
                FileIO.startDownload(entry)
                pending += 1
                continue
            }
            guard let info = CompanionMarkdown.parseHeader(Self.readHeader(entry)) else { continue }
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
        let written = try writeNoteFiles(summary: summary, drawing: PKDrawing(), paper: paper, textBoxes: [],
                                         companion: nil, created: Date(), writePreview: true, strokeCache: nil)
        return written.result.summary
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
        let pkURL = sidecar.appendingPathComponent(Sidecar.pkdrawing)
        let mdState = FileIO.downloadState(of: mdURL)
        let strokesState = FileIO.downloadState(of: strokesURL)
        let pkState = FileIO.downloadState(of: pkURL)
        if mdState == .missing { throw VaultError.notFound(note.relativePath) }
        // Every note this app makes has its ink written with it, so missing ink has not arrived yet.
        // Opening it as a blank page could save over the real ink when it lands.
        let inkNotHereYet = strokesState == .missing && pkState != .current
        if mdState == .notDownloaded || strokesState == .notDownloaded || inkNotHereYet {
            FileIO.startDownload(mdURL)
            for name in [Sidecar.strokes, Sidecar.pkdrawing, Sidecar.meta] {
                FileIO.startDownload(sidecar.appendingPathComponent(name))
            }
            return .notDownloaded
        }
        var strokesData: Data?
        var strokesUnreadable = false
        if strokesState == .current {
            do { strokesData = try FileIO.read(strokesURL) } catch { strokesUnreadable = true }
        }
        let meta = (try? FileIO.read(sidecar.appendingPathComponent(Sidecar.meta)))
            .flatMap { try? JSONDecoder().decode(DrawingMeta.self, from: $0) }
        var pkData = pkState == .current ? try? FileIO.read(pkURL) : nil
        // The fast-load copy is used only if the meta vouches for these exact bytes. Sync can deliver a
        // new strokes.json and meta before the new copy, and the old copy must never be shown as current.
        if strokesData != nil, let cache = pkData, meta?.pkdrawingSha256 != Hashing.sha256Hex(cache) {
            pkData = nil
        }
        let reopened = PencilKitBridge.reopen(strokesJSON: strokesData, pkdrawing: pkData, cachedHash: meta?.strokesSha256)
        let companion = (try? FileIO.read(mdURL)).flatMap { CompanionMarkdown.parse(String(decoding: $0, as: UTF8.self)) }
        let fallbackPaper = PaperConfig(style: companion?.paper ?? note.paper, density: .medium)
        let document = reopened.document ?? StrokeDocument(noteId: note.id, paper: fallbackPaper)
        return .loaded(NoteBundle(summary: note, drawing: reopened.drawing, document: document,
                                  readOnly: reopened.readOnly || strokesUnreadable,
                                  strokesHashAtLoad: strokesData.map(Hashing.sha256Hex)))
    }

    /// Saves a note. If `strokes.json` changed on disk since the note was opened (another device
    /// edited it), the save goes into a new copy of the note instead of overwriting that change.
    /// Never recreates or replaces a companion `.md` that is missing or cannot be read.
    /// Pass `writePreview: false` during mid-writing autosaves to skip redrawing `preview.svg`
    /// until the note closes or moves to the background.
    public func saveNote(summary: NoteSummary, drawing: PKDrawing, paper: PaperConfig,
                         textBoxes: [TextBox] = [], expectedStrokesHash: String?,
                         writePreview: Bool = true,
                         strokeCache: PencilKitBridge.StrokeCache? = nil) throws -> SaveResult {
        try saveNoteWithDocument(summary: summary, drawing: drawing, paper: paper, textBoxes: textBoxes,
                                 expectedStrokesHash: expectedStrokesHash, writePreview: writePreview,
                                 strokeCache: strokeCache).result
    }

    func saveNoteWithDocument(summary: NoteSummary, drawing: PKDrawing, paper: PaperConfig,
                              textBoxes: [TextBox] = [], expectedStrokesHash: String?,
                              writePreview: Bool = true,
                              strokeCache: PencilKitBridge.StrokeCache? = nil) throws -> (result: SaveResult, document: StrokeDocument) {
        saveLock.lock()
        defer { saveLock.unlock() }
        let strokesURL = sidecarURL(summary.id).appendingPathComponent(Sidecar.strokes)
        let onDisk: Data?
        switch FileIO.downloadState(of: strokesURL) {
        case .missing: onDisk = nil
        case .notDownloaded: throw VaultError.stillDownloading
        case .current: onDisk = try FileIO.read(strokesURL)
        }
        if let onDisk, let version = StrokeDocument.peekSchemaVersion(onDisk), version > StrokeDocument.currentSchemaVersion {
            throw VaultError.readOnlyNote
        }
        if let onDisk, Hashing.sha256Hex(onDisk) != expectedStrokesHash {
            return try writeCopy(of: summary, drawing: drawing, paper: paper, textBoxes: textBoxes, strokeCache: strokeCache)
        }
        // Read before writing anything: if the note was renamed, moved or locked elsewhere, stop here.
        let companion = try FileIO.read(try FileIO.safeChild(summary.relativePath, of: root))
        return try writeNoteFiles(summary: summary, drawing: drawing, paper: paper, textBoxes: textBoxes,
                                  companion: companion, created: Date(), writePreview: writePreview,
                                  strokeCache: strokeCache)
    }

    /// Saves the page as a new note next to the original ("Ideas 2"), leaving the original untouched.
    public func saveCopy(of summary: NoteSummary, drawing: PKDrawing, paper: PaperConfig,
                         textBoxes: [TextBox] = [],
                         strokeCache: PencilKitBridge.StrokeCache? = nil) throws -> SaveResult {
        saveLock.lock()
        defer { saveLock.unlock() }
        return try writeCopy(of: summary, drawing: drawing, paper: paper, textBoxes: textBoxes, strokeCache: strokeCache).result
    }

    /// Renders and writes only `preview.svg` for a note whose strokes are already saved on disk.
    public func writePreview(for noteId: String, document: StrokeDocument) throws {
        saveLock.lock()
        defer { saveLock.unlock() }
        try FileIO.write(Data(SVGRenderer.render(document, includePaper: true).utf8),
                         to: sidecarURL(noteId).appendingPathComponent(Sidecar.preview))
    }

    private func writeCopy(of summary: NoteSummary, drawing: PKDrawing, paper: PaperConfig,
                           textBoxes: [TextBox],
                           strokeCache: PencilKitBridge.StrokeCache?) throws -> (result: SaveResult, document: StrokeDocument) {
        let folder = try FileIO.safeChild(summary.folderPath, of: root)
        let fileName = FileIO.uniqueName(base: summary.title, ext: "md", in: folder)
        let copy = NoteSummary(id: UUID().uuidString.lowercased(), relativePath: Self.join(summary.folderPath, fileName),
                               title: String(fileName.dropLast(3)), folderPath: summary.folderPath,
                               modified: Date(), paper: paper.style)
        var written = try writeNoteFiles(summary: copy, drawing: drawing, paper: paper, textBoxes: textBoxes,
                                         companion: nil, created: Date(), writePreview: true,
                                         strokeCache: strokeCache)
        written.result.savedAsCopy = true
        return written
    }

    /// Writes the note's files in the order the format requires: the meta file comes after the cache
    /// it vouches for, so an interrupted save only ever leaves a stale cache. `companion` is the
    /// current `.md`, or nil for a brand new note.
    private func writeNoteFiles(summary: NoteSummary, drawing: PKDrawing, paper: PaperConfig,
                                textBoxes: [TextBox], companion: Data?, created: Date,
                                writePreview: Bool,
                                strokeCache: PencilKitBridge.StrokeCache?) throws -> (result: SaveResult, document: StrokeDocument) {
        var finalPaper = paper
        let lowestInk = drawing.strokes.isEmpty ? 0 : Double(drawing.bounds.maxY)
        finalPaper.canvasHeightPt = max(paper.canvasHeightPt, lowestInk)
        let document: StrokeDocument
        let strokesData: Data
        if let strokeCache {
            let encoded = try strokeCache.encodeDocument(from: drawing, noteId: summary.id, paper: finalPaper, textBoxes: textBoxes)
            document = encoded.document
            strokesData = encoded.json
        } else {
            document = PencilKitBridge.document(from: drawing, noteId: summary.id, paper: finalPaper, textBoxes: textBoxes)
            strokesData = try document.encodedJSON()
        }
        let hash = Hashing.sha256Hex(strokesData)
        let sidecar = sidecarURL(summary.id)
        try FileIO.write(strokesData, to: sidecar.appendingPathComponent(Sidecar.strokes))
        let now = Date()
        do {
            let cache = drawing.dataRepresentation()
            try FileIO.write(cache, to: sidecar.appendingPathComponent(Sidecar.pkdrawing))
            try FileIO.write(try JSONEncoder.sorted.encode(DrawingMeta(strokesSha256: hash, pkdrawingSha256: Hashing.sha256Hex(cache))),
                             to: sidecar.appendingPathComponent(Sidecar.meta))
            if writePreview {
                try FileIO.write(Data(SVGRenderer.render(document, includePaper: true).utf8),
                                 to: sidecar.appendingPathComponent(Sidecar.preview))
            }
            let mdURL = try FileIO.safeChild(summary.relativePath, of: root)
            let previewPath = CompanionMarkdown.previewPath(noteRelativePath: summary.relativePath, noteId: summary.id)
            let markdown: String
            if let companion {
                markdown = CompanionMarkdown.patch(String(decoding: companion, as: UTF8.self), id: summary.id, title: summary.title,
                                                   paper: paper.style, updated: now, relativePreviewPath: previewPath)
            } else {
                markdown = CompanionMarkdown.make(id: summary.id, title: summary.title, paper: paper.style,
                                                  created: created, updated: now, relativePreviewPath: previewPath)
            }
            try FileIO.write(Data(markdown.utf8), to: mdURL)
        } catch {
            throw VaultError.partialSave(strokesHash: hash)
        }
        var saved = summary
        saved.modified = now
        saved.paper = paper.style
        return (SaveResult(summary: saved, strokesHash: hash, savedAsCopy: false), document)
    }

    // MARK: Recently Deleted

    /// Notes and folders in `.dephx/trash/`, newest first.
    public func trashedItems() throws -> [TrashedItem] {
        guard FileManager.default.fileExists(atPath: trashURL.path) else { return [] }
        let entries = try FileManager.default.contentsOfDirectory(
            at: trashURL, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [])
        let items: [TrashedItem] = entries.compactMap { url in
            let fileName = url.lastPathComponent
            if fileName.hasPrefix(".") { return nil }
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if !isFolder && url.pathExtension.lowercased() != "md" { return nil }
            var name = isFolder ? fileName : String(fileName.dropLast(3))
            var deletedAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            if let stamp = Self.trashStamp.date(from: String(name.prefix(15))), name.count > 16,
               name[name.index(name.startIndex, offsetBy: 15)] == "-" {
                deletedAt = stamp
                name = String(name.dropFirst(16))
            }
            return TrashedItem(fileName: fileName, name: name, isFolder: isFolder, deletedAt: deletedAt)
        }
        return items.sorted { $0.deletedAt > $1.deletedAt }
    }

    /// Puts a deleted note or folder back at the top of the library and returns its new path.
    /// Never replaces anything: a name already in use gets a number.
    @discardableResult
    public func restore(_ item: TrashedItem) throws -> String {
        let source = trashURL.appendingPathComponent(item.fileName)
        guard FileManager.default.fileExists(atPath: source.path) else { throw VaultError.notFound(item.name) }
        let newName = FileIO.uniqueName(base: item.name, ext: item.isFolder ? nil : "md", in: root)
        try FileIO.move(source, to: root.appendingPathComponent(newName))
        if item.isFolder {
            try fixPreviewPaths(inFolder: newName)
        } else {
            try repairCompanion(at: root.appendingPathComponent(newName))
        }
        return newName
    }

    private static let trashStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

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

        Deleted notes and folders are moved to `trash/`. Restore them from Recently Deleted in the app,
        or move a `.md` back into a folder.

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
            if item.pathExtension.lowercased() == "md" { try repairCompanion(at: item) }
        }
    }

    /// Rewrites the title and preview link of an app-made `.md` after it moved. Other files are left alone.
    private func repairCompanion(at url: URL) throws {
        guard let raw = try? FileIO.read(url),
              let info = CompanionMarkdown.parse(String(decoding: raw, as: UTF8.self)) else { return }
        let relative = String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
        let note = NoteSummary(id: info.id, relativePath: relative, title: String(url.lastPathComponent.dropLast(3)),
                               folderPath: Self.parent(of: relative), modified: Date(), paper: info.paper)
        try patchCompanion(note)
    }

    private func moveToTrash(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw VaultError.notFound(url.lastPathComponent) }
        try FileManager.default.createDirectory(at: trashURL, withIntermediateDirectories: true)
        let base = "\(Self.trashStamp.string(from: Date()))-\(url.deletingPathExtension().lastPathComponent)"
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

/// `drawing.meta.json`: vouches that the fast-load copy matches strokes.json. Both hashes must match
/// before the copy is used; a meta without `pkdrawing_sha256` is treated as stale.
struct DrawingMeta: Codable {
    var strokesSha256: String
    var pkdrawingSha256: String?
    enum CodingKeys: String, CodingKey {
        case strokesSha256 = "strokes_sha256"
        case pkdrawingSha256 = "pkdrawing_sha256"
    }
}

extension JSONEncoder {
    static var sorted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}
