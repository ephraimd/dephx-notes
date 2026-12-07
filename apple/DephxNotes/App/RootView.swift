import DephxKit
import SwiftUI

/// Chooses between the welcome screen and the library, and opens notes over the library.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.phase {
            case .loading:
                ProgressView()
            case .welcome:
                WelcomeView()
            case .reconnect:
                WelcomeView(reconnect: true)
            case .ready:
                LibraryView()
            }
        }
        .tint(.dephxAccent)
        .fullScreenCover(item: $model.openNote) { note in
            if let store = model.store {
                NoteLoader(note: note, store: store)
            }
        }
        .onAppear {
            guard model.phase == .loading else { return }
            #if DEBUG
            if DebugLaunchOptions.current().sample { model.startDebugSample(); return }
            #endif
            model.start()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && model.openNote == nil { model.refresh() }
        }
    }
}

/// Opens a note, waiting for iCloud Drive if it is still downloading.
private struct NoteLoader: View {
    @Environment(AppModel.self) private var model
    let note: NoteSummary
    let store: VaultStore
    @State private var opening: NoteController.Opening?

    var body: some View {
        Group {
            switch opening {
            case .ready(let controller)?:
                NoteScreen(controller: controller, folderName: model.displayName(of: note.folderPath)) { model.noteClosed() }
            case .notDownloaded?:
                waiting("Downloading this note from iCloud Drive", detail: "It will open as soon as it arrives.")
            case .failed?:
                waiting("This note could not be opened", detail: "Check that the folder is still available, then try again.")
            case nil:
                ProgressView()
            }
        }
        .task {
            for _ in 0..<40 {
                let result = await NoteController.open(note, store: store)
                opening = result
                guard case .notDownloaded = result else { return }
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    private func waiting(_ title: String, detail: String) -> some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "icloud.and.arrow.down", description: Text(detail))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { model.noteClosed() } }
                }
        }
    }
}

extension Color {
    /// The one accent: ink blue, a little lighter in Dark Mode so it stays readable.
    static let dephxAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.48, green: 0.62, blue: 0.98, alpha: 1)
            : UIColor(red: 0.14, green: 0.28, blue: 0.72, alpha: 1)
    })
}
