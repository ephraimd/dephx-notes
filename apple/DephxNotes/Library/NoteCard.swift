import DephxKit
import SwiftUI

/// What the person chose to do with a note from its long-press menu.
enum NoteAction: Identifiable, Equatable {
    case rename(NoteSummary)
    case move(NoteSummary)
    case delete(NoteSummary)

    var id: String {
        switch self {
        case .rename(let n): "rename:\(n.id)"
        case .move(let n): "move:\(n.id)"
        case .delete(let n): "delete:\(n.id)"
        }
    }
}

/// A grid card: the top of the page, the title, and when it was last changed.
struct NoteCard: View {
    @Environment(AppModel.self) private var model
    let note: NoteSummary
    /// Shown under the date when the card is outside its own folder (in All Notes).
    var folderName: String?
    @Binding var action: NoteAction?

    var body: some View {
        Button { model.openNote = note } label: {
            VStack(alignment: .leading, spacing: 8) {
                NoteThumbnail(note: note)
                    .aspectRatio(1 / ThumbnailCache.pageAspect, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(.separator).opacity(0.6)))
                    .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                Text(note.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(note.id) {
            Label(note.title, systemImage: "doc.richtext").padding(8).background(.regularMaterial, in: Capsule())
        }
        .contextMenu { NoteMenu(note: note, action: $action) }
        .accessibilityLabel("\(note.title), \(subtitle)")
    }

    private var subtitle: String {
        let date = RelativeDay.string(note.modified)
        if let folderName { return "\(date) · \(folderName)" }
        return date
    }
}

/// A list row: small thumbnail, title, date.
struct NoteRow: View {
    @Environment(AppModel.self) private var model
    let note: NoteSummary
    var folderName: String?
    @Binding var action: NoteAction?

    var body: some View {
        Button { model.openNote = note } label: {
            HStack(spacing: 14) {
                NoteThumbnail(note: note)
                    .frame(width: 52, height: 52 * ThumbnailCache.pageAspect)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(.separator).opacity(0.6)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(note.title).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(folderName.map { "\(RelativeDay.string(note.modified)) · \($0)" } ?? RelativeDay.string(note.modified))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(note.id)
        .contextMenu { NoteMenu(note: note, action: $action) }
    }
}

struct NoteMenu: View {
    let note: NoteSummary
    @Binding var action: NoteAction?

    var body: some View {
        Button { action = .rename(note) } label: { Label("Rename", systemImage: "pencil") }
        Button { action = .move(note) } label: { Label("Move to Folder", systemImage: "folder") }
        Divider()
        Button(role: .destructive) { action = .delete(note) } label: { Label("Delete", systemImage: "trash") }
    }
}

struct NoteThumbnail: View {
    @Environment(AppModel.self) private var model
    let note: NoteSummary
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.white
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .task(id: "\(note.id)-\(note.modified.timeIntervalSince1970)") {
            guard let store = model.store else { return }
            image = await ThumbnailCache.shared.image(for: note, store: store)
        }
        .accessibilityHidden(true)
    }
}

enum RelativeDay {
    static func string(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today, \(date.formatted(date: .omitted, time: .shortened))"
        }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
