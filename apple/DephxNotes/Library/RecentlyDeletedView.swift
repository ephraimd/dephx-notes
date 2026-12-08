import DephxKit
import SwiftUI

/// Deleted notes and folders, newest first, each with Restore. Nothing here is ever erased by the app.
struct RecentlyDeletedView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.trashed.isEmpty {
                ContentUnavailableView("Nothing Deleted", systemImage: "trash",
                                       description: Text("Notes and folders you delete appear here, so you can restore them."))
            } else {
                List {
                    Section {
                        ForEach(model.trashed) { item in
                            HStack(spacing: 12) {
                                Image(systemName: item.isFolder ? "folder" : "doc.richtext")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).font(.body)
                                    Text("Deleted \(item.deletedAt.formatted(.relative(presentation: .named)))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Restore") { Task { await model.restore(item) } }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("Restore \(item.name)")
                            }
                            .padding(.vertical, 4)
                            .accessibilityElement(children: .combine)
                        }
                    } footer: {
                        Text("Restored notes and folders go back to the top of your notes.")
                    }
                }
            }
        }
        .navigationTitle("Recently Deleted")
    }
}
