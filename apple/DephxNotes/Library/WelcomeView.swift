import SwiftUI

/// First launch, or when the chosen folder can no longer be opened.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    var reconnect = false
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Image(systemName: "pencil.and.scribble")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(reconnect ? "Reconnect your notes folder" : "Write by hand. Keep the files.")
                    .font(.largeTitle.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text(reconnect
                     ? "The folder your notes were in can no longer be opened. It may have been moved or renamed. Choose it again and everything will be where you left it."
                     : "Choose where your notes live. Every note is saved as regular files in that folder, so you can see them in the Files app and keep them even without this app.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 12) {
                ChoiceButton(symbol: "icloud", title: reconnect ? "Reconnect Folder" : "Choose a Folder",
                             detail: "Pick a folder in iCloud Drive to see your notes on other devices too.",
                             prominent: true) { picking = true }
                ChoiceButton(symbol: "ipad", title: "Keep Notes on This iPad",
                             detail: "Saved in On My iPad, Dephx Notes. You can switch later in Settings.",
                             prominent: false) { model.useLocalFolder() }
            }
        }
        .padding(40)
        .frame(maxWidth: 520)
        .background(.background, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.separator))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.secondarySystemBackground))
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.choose(folder: url) }
        }
    }
}

private struct ChoiceButton: View {
    let symbol: String
    let title: String
    let detail: String
    let prominent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(minHeight: 88)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(prominent ? Color.accentColor : Color(.separator), lineWidth: prominent ? 2 : 1))
    }
}
