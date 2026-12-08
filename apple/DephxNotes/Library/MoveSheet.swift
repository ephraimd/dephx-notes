import DephxKit
import SwiftUI

/// Pick a destination folder for a note or a folder. The current folder is shown but cannot be picked;
/// when moving a folder, it and everything inside it are left out.
struct MoveSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: String
    let currentFolder: String
    /// The folder being moved, if any: it cannot go inside itself.
    var movingFolder: String?
    let onMove: (String) -> Void
    @State private var selection: String?

    var body: some View {
        NavigationStack {
            List(selection: $selection) {
                Section("Choose a folder") {
                    ForEach(rows, id: \.path) { row in
                        HStack {
                            Label(row.name, systemImage: row.path.isEmpty ? "square.grid.2x2" : "folder")
                                .padding(.leading, CGFloat(row.depth) * 24)
                                .opacity(row.path == currentFolder ? 0.4 : 1)
                            Spacer()
                            if row.path == currentFolder {
                                Text("Current folder").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        // No fixed text colour on rows: a selected row must keep its white text.
                        .disabled(row.path == currentFolder)
                        .tag(row.path)
                        .selectionDisabled(row.path == currentFolder)
                    }
                }
            }
            .environment(\.editMode, .constant(.inactive))
            .navigationTitle("Move \"\(title)\"")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Move") {
                        if let selection { onMove(selection) }
                        dismiss()
                    }
                    .disabled(selection == nil || selection == currentFolder)
                }
            }
        }
    }

    private struct Row { let path: String; let name: String; let depth: Int }

    private var rows: [Row] {
        var result: [Row] = [Row(path: "", name: "All Notes (top level)", depth: 0)]
        func walk(_ folders: [FolderNode], depth: Int) {
            for folder in folders {
                if let movingFolder, folder.relativePath == movingFolder || folder.relativePath.hasPrefix(movingFolder + "/") {
                    continue
                }
                result.append(Row(path: folder.relativePath, name: folder.name, depth: depth))
                walk(folder.children, depth: depth + 1)
            }
        }
        walk(model.root.children, depth: 1)
        return result
    }
}
