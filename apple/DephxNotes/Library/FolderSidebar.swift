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
                .contextMenu { menu(for: "") }
                .dropDestination(for: String.self) { ids, _ in drop(ids, into: "") } isTargeted: { dropTarget = $0 ? "" : nil }
            OutlineGroup(model.root.children, id: \.relativePath, children: \.childrenOrNil) { folder in
                FolderRow(path: folder.relativePath, name: folder.name, symbol: "folder",
                          count: model.noteCount(in: folder.relativePath),
                          isDropTarget: dropTarget == folder.relativePath)
                    .tag(folder.relativePath)
                    .contextMenu { menu(for: folder.relativePath) }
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
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(model.isLocalVault ? "Saved as regular files on this iPad" : "Saved as regular files in \(model.vaultName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    folderAction = .create(model.currentFolder)
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus").font(.headline)
                }
                .frame(minHeight: 44)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
    }

    @ViewBuilder
    private func menu(for path: String) -> some View {
        Button { folderAction = .create(path) } label: {
            Label(path.isEmpty ? "New Folder" : "New Subfolder", systemImage: "folder.badge.plus")
        }
        if !path.isEmpty {
            Button { folderAction = .rename(path) } label: { Label("Rename", systemImage: "pencil") }
            Button { folderAction = .move(path) } label: { Label("Move", systemImage: "folder") }
            Divider()
            Button(role: .destructive) { folderAction = .delete(path) } label: { Label("Delete Folder", systemImage: "trash") }
        }
    }

    private func drop(_ ids: [String], into path: String) -> Bool {
        dropTarget = nil
        guard !ids.isEmpty else { return false }
        Task { for id in ids { await model.moveNote(id: id, to: path) } }
        return true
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
