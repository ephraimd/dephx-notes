import SwiftUI
import PencilKit
import DephxKit

/// A full-screen handwritten page with one compact toolbar. Paper first, minimal chrome.
///
/// Holds the note in memory only. Saving arrives with the note controller and vault store.
struct NoteScreen: View {
    @State private var title: String
    @State private var paper: PaperConfig
    @State private var drawWithFinger: Bool
    @StateObject private var commands = CanvasCommands()
    @FocusState private var isEditingTitle: Bool

    private let initialDrawing: PKDrawing
    private let initialZoomFactor: CGFloat
    private let onDrawingChange: (PKDrawing) -> Void

    init(title: String,
         paper: PaperConfig,
         drawing: PKDrawing,
         drawWithFinger: Bool = false,
         initialZoomFactor: CGFloat = 1,
         onDrawingChange: @escaping (PKDrawing) -> Void = { _ in }) {
        _title = State(initialValue: title)
        _paper = State(initialValue: paper)
        _drawWithFinger = State(initialValue: drawWithFinger)
        self.initialDrawing = drawing
        self.initialZoomFactor = initialZoomFactor
        self.onDrawingChange = onDrawingChange
    }

    var body: some View {
        NavigationStack {
            CanvasView(initialDrawing: initialDrawing,
                       paper: paper,
                       drawWithFinger: drawWithFinger,
                       initialZoomFactor: initialZoomFactor,
                       commands: commands,
                       onDrawingChange: onDrawingChange)
                .ignoresSafeArea(.container, edges: .bottom)
                .ignoresSafeArea(.keyboard)
                .background(Color(uiColor: PaperPalette.page).ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .onChange(of: isEditingTitle) { _, editing in
                    if !editing { commands.focusPage() }
                }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            TextField("Title", text: $title)
                .font(.headline)
                .focused($isEditingTitle)
                .submitLabel(.done)
                .onSubmit { isEditingTitle = false }
                .frame(minWidth: 180, idealWidth: 360, maxWidth: 420)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                commands.undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .disabled(!commands.canUndo)

            Button {
                commands.redo()
            } label: {
                Label("Redo", systemImage: "arrow.uturn.forward")
            }
            .disabled(!commands.canRedo)

            PaperPicker(paper: $paper)

            Toggle(isOn: Binding(get: { commands.isToolPaletteVisible },
                                 set: { commands.setToolPaletteVisible($0) })) {
                Label(commands.isToolPaletteVisible ? "Hide Tools" : "Show Tools",
                      systemImage: "pencil.tip.crop.circle")
            }
            .toggleStyle(.button)

            // Temporary: lets the simulator draw without a Pencil. Moves to Settings with the library.
            Toggle(isOn: $drawWithFinger) {
                Label("Draw with Finger", systemImage: "hand.draw")
            }
            .toggleStyle(.button)
        }
        ToolbarItem(placement: .confirmationAction) {
            // Will close the note once the library exists. For now it only finishes title editing.
            Button("Done") { isEditingTitle = false }
                .fontWeight(.semibold)
        }
    }
}
