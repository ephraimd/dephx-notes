import DephxKit
import SwiftUI

/// One folder's contents: its subfolders as tiles, then its notes as a grid (default) or a list,
/// newest first. "All Notes" shows every note in the vault.
struct FolderGallery: View {
    @Environment(AppModel.self) private var model
    let path: String
    @Binding var folderAction: FolderAction?
    @Binding var noteAction: NoteAction?
    @AppStorage(Preferences.galleryModeKey) private var mode = "grid"

    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: 20, alignment: .top)]

    var body: some View {
        let notes = model.notes(in: path)
        let subfolders = model.folder(at: path)?.children ?? []
        Group {
            if notes.isEmpty && subfolders.isEmpty {
                ContentUnavailableView {
                    Label("No notes here yet", systemImage: "pencil.and.scribble")
                } description: {
                    Text("Notes you write in this folder will show up here.")
                } actions: {
                    Button("New Note") { Task { await model.createNote(in: path) } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if !path.isEmpty {
                            Text(breadcrumb).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if !subfolders.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(subfolders) { folder in
                                        SubfolderTile(folder: folder, count: model.noteCount(in: folder.relativePath),
                                                      action: $folderAction)
                                    }
                                }
                            }
                            // The shelf runs to the screen edges, so a tile cut off at the edge reads
                            // as "scroll for more" rather than as a layout mistake.
                            .contentMargins(.horizontal, 32, for: .scrollContent)
                            .padding(.horizontal, -32)
                        }
                        if notes.isEmpty {
                            Text("No notes in this folder yet.").foregroundStyle(.secondary)
                        } else if mode == "list" {
                            LazyVStack(spacing: 0) {
                                ForEach(notes) { note in
                                    NoteRow(note: note, folderName: folderLabel(note), action: $noteAction)
                                    Divider()
                                }
                            }
                        } else {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                                ForEach(notes) { note in
                                    NoteCard(note: note, folderName: folderLabel(note), action: $noteAction)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 16)
                }
                .refreshable { model.refresh() }
            }
        }
        .navigationTitle(model.displayName(of: path))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Picker("View", selection: $mode) {
                    Label("Grid", systemImage: "square.grid.2x2").tag("grid")
                    Label("List", systemImage: "list.bullet").tag("list")
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Button {
                    Task { await model.createNote(in: path) }
                } label: {
                    Label("New Note", systemImage: "square.and.pencil")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("n", modifiers: .command)
            }
        }
    }

    private var breadcrumb: String {
        (["All Notes"] + path.split(separator: "/").map(String.init)).joined(separator: " / ")
    }

    /// In All Notes, say which folder each note is in.
    private func folderLabel(_ note: NoteSummary) -> String? {
        guard path.isEmpty, !note.folderPath.isEmpty else { return nil }
        return model.displayName(of: note.folderPath)
    }
}

private struct SubfolderTile: View {
    @Environment(AppModel.self) private var model
    let folder: FolderNode
    let count: Int
    @Binding var action: FolderAction?

    var body: some View {
        Button { model.selectedFolder = folder.relativePath } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.title2)
                    .foregroundStyle(.tint.opacity(0.85))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(count == 1 ? "1 note" : "\(count) notes").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .frame(width: 220, height: 64, alignment: .leading)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(.separator).opacity(0.6)))
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14))
        .contextMenu { FolderMenu(path: folder.relativePath, action: $action) }
        .dropDestination(for: String.self) { ids, _ in
            Task { for id in ids { await model.moveNote(id: id, to: folder.relativePath) } }
            return !ids.isEmpty
        }
    }
}
