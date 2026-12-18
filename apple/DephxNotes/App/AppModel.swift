import DephxKit
import Observation
import SwiftUI

/// The library's state: which folder holds the notes, what is in it, and every folder and note action.
/// File work runs off the main thread through `VaultStore`; the disk is always the source of truth,
/// so each action ends with a fresh scan.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case loading
        case welcome
        case reconnect
        case ready
    }

    private(set) var phase: Phase = .loading
    private(set) var store: VaultStore?
    private(set) var root = FolderNode(relativePath: "", name: "All Notes")
    private(set) var notes: [NoteSummary] = []
    private(set) var vaultName = ""
    private(set) var trashed: [TrashedItem] = []
    /// The sidebar selection: a folder path ("" is All Notes) or `recentlyDeleted`.
    var selectedFolder: String? = ""
    var openNote: NoteSummary? {
        didSet { if openNote == nil, oldValue != nil { refresh() } }
    }
    var message: String?
    /// Live preaching assistant session, kept here so recent verse history survives switching notes mid-sermon.
    let preaching = PreachingSession()

    /// Sidebar tag for Recently Deleted. Folder paths never start with ".", so it cannot clash.
    static let recentlyDeleted = ".recently-deleted"

    private var pendingRescans = 0
    private var scanGeneration = 0

    // MARK: Vault

    func start() {
        switch VaultAccess.restore() {
        case .none: phase = .welcome
        case .needsReconnect: phase = .reconnect
        case .ready(let url): connect(url)
        }
    }

    func choose(folder url: URL) {
        do {
            connect(try VaultAccess.remember(pickedFolder: url))
        } catch {
            message = "That folder could not be opened. Try choosing it again."
        }
    }

    func useLocalFolder() {
        connect(VaultAccess.useLocalFolder())
    }

    func changeFolder() {
        VaultAccess.forget()
        store = nil
        notes = []
        trashed = []
        root = FolderNode(relativePath: "", name: "All Notes")
        selectedFolder = ""
        phase = .welcome
    }

    #if DEBUG
    func connectForDebug(_ url: URL, open note: NoteSummary?) {
        connect(url)
        openNote = note
    }
    #endif

    private func connect(_ url: URL) {
        store = VaultStore(root: url)
        let isLocal = url.standardizedFileURL == VaultAccess.localVaultURL.standardizedFileURL
        vaultName = isLocal ? "On My iPad" : url.lastPathComponent
        phase = .ready
        refresh()
    }

    /// Rescans the vault. If iCloud Drive is still bringing files down, scans again shortly after.
    /// Waits while a note is open (closing it rescans), so nothing changes files under the open page,
    /// and only the newest scan's result is shown.
    func refresh() {
        guard let store, openNote == nil else { return }
        scanGeneration += 1
        let generation = scanGeneration
        Task {
            let result = await Task.detached { Result { (try store.scan(), (try? store.trashedItems()) ?? []) } }.value
            guard generation == self.scanGeneration else { return }
            switch result {
            case .success(let (snapshot, trashed)):
                self.root = snapshot.root
                self.notes = snapshot.notes.sorted { $0.modified > $1.modified }
                self.trashed = trashed
                if let selected = self.selectedFolder, selected != Self.recentlyDeleted,
                   !snapshot.root.allFolders.contains(where: { $0.relativePath == selected }) {
                    self.selectedFolder = ""
                }
                if snapshot.pendingDownloads > 0, self.pendingRescans < 10 {
                    self.pendingRescans += 1
                    try? await Task.sleep(for: .seconds(3))
                    if generation == self.scanGeneration { self.refresh() }
                } else {
                    self.pendingRescans = 0
                }
            case .failure:
                self.phase = .reconnect
            }
        }
    }

    /// Runs a vault change off the main thread, then rescans. Failures become a plain message.
    private func perform<T: Sendable>(_ failure: String, _ work: @escaping @Sendable (VaultStore) throws -> T) async -> T? {
        guard let store else { return nil }
        let result = await Task.detached { Result { try work(store) } }.value
        refresh()
        switch result {
        case .success(let value): return value
        case .failure(let error):
            message = (error as? VaultError) == .cannotMoveFolderIntoItself
                ? "A folder cannot be moved into itself."
                : failure
            return nil
        }
    }

    // MARK: Lookups

    var folders: [FolderNode] { root.allFolders }

    /// The folder new notes and folders go into: the selected one, or the top level.
    var currentFolder: String {
        guard let selectedFolder, selectedFolder != Self.recentlyDeleted else { return "" }
        return selectedFolder
    }

    func folder(at path: String) -> FolderNode? {
        root.allFolders.first { $0.relativePath == path }
    }

    /// The vault root ("All Notes") shows every note; other folders show the notes directly inside.
    func notes(in path: String) -> [NoteSummary] {
        path.isEmpty ? notes : notes.filter { $0.folderPath == path }
    }

    /// Notes in a folder and everything below it.
    func noteCount(in path: String) -> Int {
        path.isEmpty ? notes.count : notes.filter { $0.folderPath == path || $0.folderPath.hasPrefix(path + "/") }.count
    }

    func displayName(of path: String) -> String {
        path.isEmpty ? "All Notes" : (folder(at: path)?.name ?? path)
    }

    // MARK: Folder actions

    func createFolder(named name: String, in parent: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folderName = trimmed.isEmpty ? "New Folder" : trimmed
        if let path = await perform("The folder could not be created.", { try $0.createFolder(named: folderName, in: parent) }) {
            selectedFolder = path
        }
    }

    func renameFolder(_ path: String, to name: String) async {
        if let newPath = await perform("The folder could not be renamed.", { try $0.renameFolder(path, to: name) }),
           selectedFolder == path {
            selectedFolder = newPath
        }
    }

    func moveFolder(_ path: String, into destination: String) async {
        if let newPath = await perform("The folder could not be moved.", { try $0.moveFolder(path, into: destination) }),
           selectedFolder == path {
            selectedFolder = newPath
        }
    }

    func trashReport(for path: String) async -> TrashReport? {
        guard let store else { return nil }
        return try? await Task.detached { try store.trashReport(forFolder: path) }.value
    }

    func deleteFolder(_ path: String) async {
        if selectedFolder == path || (selectedFolder ?? "").hasPrefix(path + "/") { selectedFolder = "" }
        _ = await perform("The folder could not be deleted.", { try $0.trashFolder(path) })
    }

    // MARK: Note actions

    func createNote(in folder: String) async {
        let paper = Preferences.defaultPaper
        if let note = await perform("The note could not be created.", { try $0.createNote(title: "Untitled", in: folder, paper: paper) }) {
            openNote = note
        }
    }

    func renameNote(_ note: NoteSummary, to title: String) async {
        _ = await perform("The note could not be renamed.", { try $0.renameNote(note, to: title) })
    }

    func moveNote(_ note: NoteSummary, to folder: String) async {
        _ = await perform("The note could not be moved.", { try $0.moveNote(note, toFolder: folder) })
    }

    func moveNote(id: String, to folder: String) async {
        guard let note = notes.first(where: { $0.id == id }) else { return }
        await moveNote(note, to: folder)
    }

    func deleteNote(_ note: NoteSummary) async {
        _ = await perform("The note could not be deleted.", { try $0.trashNote(note) })
    }

    func noteClosed() {
        openNote = nil
    }

    // MARK: Recently Deleted

    func restore(_ item: TrashedItem) async {
        _ = await perform("\"\(item.name)\" could not be restored.", { try $0.restore(item) })
    }
}

/// Settings kept on this iPad.
enum Preferences {
    static let paperStyleKey = "paper.style"
    static let paperDensityKey = "paper.density"
    static let galleryModeKey = "gallery.mode"
    static let themeKey = "appearance.theme"

    static var defaultPaper: PaperConfig {
        let defaults = UserDefaults.standard
        let style = defaults.string(forKey: paperStyleKey).flatMap(PaperStyle.init(rawValue:)) ?? .lined
        let density = defaults.string(forKey: paperDensityKey).flatMap(PaperDensity.init(rawValue:)) ?? .medium
        return PaperConfig(style: style, density: density)
    }

    static func setDefaultPaper(_ paper: PaperConfig) {
        UserDefaults.standard.set(paper.style.rawValue, forKey: paperStyleKey)
        UserDefaults.standard.set(paper.density.rawValue, forKey: paperDensityKey)
    }
}
