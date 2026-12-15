import DephxKit
import SwiftUI

/// The folder tree. Long-press a folder for New Subfolder, Rename, Move and Delete; drop a note on a
/// folder to move it there.
struct FolderSidebar: View {
    @Environment(AppModel.self) private var model
    @Binding var folderAction: FolderAction?
    @Binding var showSettings: Bool
    @State private var dropTarget: String?

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selectedFolder) {
            FolderRow(path: "", name: "All Notes", symbol: "square.grid.2x2", count: model.noteCount(in: ""),
                      isDropTarget: dropTarget == "", dropLabel: "Move to top level")
                .tag("")
                .contextMenu { FolderMenu(path: "", action: $folderAction) }
                .dropDestination(for: String.self) { ids, _ in drop(ids, into: "") } isTargeted: { dropTarget = $0 ? "" : nil }
            OutlineGroup(model.root.children, id: \.relativePath, children: \.childrenOrNil) { folder in
                FolderRow(path: folder.relativePath, name: folder.name, symbol: "folder",
                          count: model.noteCount(in: folder.relativePath),
                          isDropTarget: dropTarget == folder.relativePath)
                    .tag(folder.relativePath)
                    .contextMenu { FolderMenu(path: folder.relativePath, action: $folderAction) }
                    .dropDestination(for: String.self) { ids, _ in drop(ids, into: folder.relativePath) } isTargeted: {
                        dropTarget = $0 ? folder.relativePath : (dropTarget == folder.relativePath ? nil : dropTarget)
                    }
            }
            Section {
                Label("Recently Deleted", systemImage: "trash")
                    .badge(model.trashed.count)
                    .tag(AppModel.recentlyDeleted)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Folders")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    folderAction = .create(model.currentFolder)
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
                Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
        }
    }

    private func drop(_ ids: [String], into path: String) -> Bool {
        dropTarget = nil
        guard !ids.isEmpty else { return false }
        Task { for id in ids { await model.moveNote(id: id, to: path) } }
        return true
    }
}

/// Long-press menu shared by the folder sidebar and subfolder cards in the folder view.
struct FolderMenu: View {
    let path: String
    @Binding var action: FolderAction?

    var body: some View {
        Button { action = .create(path) } label: {
            Label(path.isEmpty ? "New Folder" : "New Subfolder", systemImage: "folder.badge.plus")
        }
        if !path.isEmpty {
            Button { action = .rename(path) } label: { Label("Rename", systemImage: "pencil") }
            Button { action = .move(path) } label: { Label("Move", systemImage: "folder") }
            Divider()
            Button(role: .destructive) { action = .delete(path) } label: { Label("Delete Folder", systemImage: "trash") }
        }
    }
}

private struct FolderRow: View {
    let path: String
    let name: String
    let symbol: String
    let count: Int
    let isDropTarget: Bool
    var dropLabel = "Drop to move"

    var body: some View {
        HStack {
            Label(name, systemImage: symbol)
            Spacer()
            Text(isDropTarget ? dropLabel : "\(count)")
                .font(.subheadline)
                .fontWeight(isDropTarget ? .semibold : .regular)
                .foregroundStyle(isDropTarget ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .padding(.vertical, 2)
        .listRowBackground(isDropTarget ? RoundedRectangle(cornerRadius: 10).fill(.tint.opacity(0.15)) : nil)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(count) notes")
    }
}

/// A folder action waiting on the person: a name to type, a destination to pick, or a delete to confirm.
enum FolderAction: Identifiable, Equatable {
    /// A new folder inside this parent, created once it has a name.
    case create(String)
    case rename(String)
    case move(String)
    case delete(String)

    var id: String {
        switch self {
        case .create(let p): "create:\(p)"
        case .rename(let p): "rename:\(p)"
        case .move(let p): "move:\(p)"
        case .delete(let p): "delete:\(p)"
        }
    }
}

extension FolderNode {
    /// `nil` for a folder with no subfolders, so the outline shows no disclosure arrow.
    var childrenOrNil: [FolderNode]? { children.isEmpty ? nil : children }
}
