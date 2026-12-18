import DephxKit
import SwiftUI

/// Searchable dropdown/sheet for choosing KJV (offline) or any BibleGateway translation
/// (AMPC, NIV, TPT, NKJV, NLT, ESV, and more) for a specific verse.
struct TranslationPickerSheet: View {
    let reference: String
    let onSelect: (BibleTranslation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [BibleTranslation] {
        BibleTranslationCatalog.search(query)
    }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section("Offline") {
                        row(BibleTranslationCatalog.kjv)
                    }
                    Section("Popular on BibleGateway") {
                        ForEach(BibleTranslationCatalog.all.filter { $0.isPinned && !$0.isOffline }) { item in
                            row(item)
                        }
                    }
                    Section("More Translations") {
                        ForEach(BibleTranslationCatalog.all.filter { !$0.isPinned }) { item in
                            row(item)
                        }
                    }
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    Section("Matching Translations") {
                        ForEach(filtered) { item in
                            row(item)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search AMPC, NIV, TPT, NKJV...")
            .navigationTitle(reference)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .frame(minWidth: 320, idealWidth: 360, minHeight: 420, idealHeight: 480)
    }

    private func row(_ item: BibleTranslation) -> some View {
        Button {
            dismiss()
            onSelect(item)
        } label: {
            HStack(spacing: 12) {
                Text(item.code)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.tint)
                    .frame(width: 68, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Text(item.isOffline ? "Instant offline text" : "Opens on BibleGateway")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !item.isOffline {
                    Image(systemName: "arrow.up.right.square")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
