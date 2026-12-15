import DephxKit
import SwiftUI

/// The library: folder tree on the left, the selected folder's notes on the right, and every
/// rename, move and delete prompt in one place.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var folderAction: FolderAction?
    @State private var noteAction: NoteAction?
    @State private var showSettings = false
    @State private var nameText = ""
    @State private var deleteMessage = ""

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            FolderSidebar(folderAction: $folderAction, showSettings: $showSettings)
        } detail: {
            NavigationStack {
                if model.selectedFolder == AppModel.recentlyDeleted {
                    RecentlyDeletedView()
                } else {
                    FolderGallery(path: model.selectedFolder ?? "", folderAction: $folderAction, noteAction: $noteAction)
                }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: moveFolderBinding) { path in
            MoveSheet(title: model.displayName(of: path), currentFolder: VaultPath.parent(of: path), movingFolder: path) { destination in
                Task { await model.moveFolder(path, into: destination) }
            }
        }
        .sheet(item: moveNoteBinding) { note in
            MoveSheet(title: note.title, currentFolder: note.folderPath) { destination in
                Task { await model.moveNote(note, to: destination) }
            }
        }
        .alert(renameTitle, isPresented: renameShown) {
            TextField("Name", text: $nameText)
            Button("Cancel", role: .cancel) { clearActions() }
            Button(isCreatingFolder ? "Create" : "Rename") { commitRename() }
        }
        .alert(deleteTitle, isPresented: deleteShown) {
            Button("Cancel", role: .cancel) { clearActions() }
            Button("Delete", role: .destructive) { commitDelete() }
        } message: {
            Text(deleteMessage)
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
        .onChange(of: folderAction) { _, action in prepare(folder: action) }
        .onChange(of: noteAction) { _, action in prepare(note: action) }
    }

    // MARK: Preparing prompts

    private func prepare(folder action: FolderAction?) {
        switch action {
        case .create:
            nameText = ""
        case .rename(let path):
            nameText = model.displayName(of: path)
        case .delete(let path):
            deleteMessage = ""
            Task {
                let report = await model.trashReport(for: path)
                let subfolders = max(0, (model.folder(at: path)?.allFolders.count ?? 1) - 1)
                deleteMessage = DeleteCopy.folder(report: report, subfolders: subfolders)
            }
        default:
            break
        }
    }

    private func prepare(note action: NoteAction?) {
        switch action {
        case .rename(let note): nameText = note.title
        case .delete: deleteMessage = DeleteCopy.note
        default: break
        }
    }

    // MARK: Bindings

    private var renameShown: Binding<Bool> {
        Binding(get: {
            if isCreatingFolder { return true }
            if case .rename = folderAction { return true }
            if case .rename = noteAction { return true }
            return false
        }, set: { if !$0 { clearActions() } })
    }

    private var deleteShown: Binding<Bool> {
        Binding(get: {
            // A folder prompt waits for its counts, so it never shows a vague message first.
            if case .delete = folderAction { return !deleteMessage.isEmpty }
            if case .delete = noteAction { return true }
            return false
        }, set: { if !$0 { clearActions() } })
    }

    private var moveFolderBinding: Binding<String?> {
        Binding(get: { if case .move(let p) = folderAction { return p } else { return nil } },
                set: { if $0 == nil { folderAction = nil } })
    }

    private var moveNoteBinding: Binding<NoteSummary?> {
        Binding(get: { if case .move(let n) = noteAction { return n } else { return nil } },
                set: { if $0 == nil { noteAction = nil } })
    }

    private var isCreatingFolder: Bool {
        if case .create = folderAction { return true }
        return false
    }

    private var renameTitle: String {
        if isCreatingFolder { return "New Folder" }
        if case .rename = folderAction { return "Rename Folder" }
        return "Rename Note"
    }

    private var deleteTitle: String {
        if case .delete(let path) = folderAction { return "Delete \"\(model.displayName(of: path))\"?" }
        if case .delete(let note) = noteAction { return "Delete \"\(note.title)\"?" }
        return "Delete?"
    }

    // MARK: Commit

    private func commitRename() {
        let name = nameText
        if case .create(let parent) = folderAction { Task { await model.createFolder(named: name, in: parent) } }
        if case .rename(let path) = folderAction { Task { await model.renameFolder(path, to: name) } }
        if case .rename(let note) = noteAction { Task { await model.renameNote(note, to: name) } }
        clearActions()
    }

    private func commitDelete() {
        if case .delete(let path) = folderAction { Task { await model.deleteFolder(path) } }
        if case .delete(let note) = noteAction { Task { await model.deleteNote(note) } }
        clearActions()
    }

    private func clearActions() {
        folderAction = nil
        noteAction = nil
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}

enum VaultPath {
    static func parent(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }
}

/// Delete prompts say exactly what will move, and that nothing is erased.
enum DeleteCopy {
    static let note = "The note will move to Recently Deleted. You can restore it from there."

    static func folder(report: TrashReport?, subfolders: Int) -> String {
        guard let report else { return "Everything in this folder will move to Recently Deleted. You can restore it from there." }
        if report.noteCount == 0 && report.otherFileCount == 0 && subfolders == 0 {
            return "This folder is empty."
        }
        var parts = [report.noteCount == 1 ? "1 note" : "\(report.noteCount) notes"]
        if subfolders > 0 { parts.append(subfolders == 1 ? "1 subfolder" : "\(subfolders) subfolders") }
        if report.otherFileCount > 0 {
            parts.append(report.otherFileCount == 1 ? "1 other file" : "\(report.otherFileCount) other files")
        }
        let list = parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
        return "\(list) will move to Recently Deleted. Nothing is erased: you can restore the folder from there."
    }
}
