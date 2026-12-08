import DephxKit
import PencilKit
import SwiftUI

/// A full-screen handwritten page with one compact toolbar. Paper first, minimal chrome.
struct NoteScreen: View {
    @Bindable var controller: NoteController
    let folderName: String
    let onClose: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var commands = CanvasCommands()
    @FocusState private var isEditingTitle: Bool
    /// The title is a plain label until tapped, so it never takes focus (and the keyboard) by itself.
    @State private var showsTitleField = false
    @State private var showsPaper = false
    @State private var initialDrawing: PKDrawing
    @State private var closing = false
    @State private var closeFailed = false

    init(controller: NoteController, folderName: String, onClose: @escaping () -> Void) {
        self.controller = controller
        self.folderName = folderName
        self.onClose = onClose
        _initialDrawing = State(initialValue: controller.drawing)
    }

    var body: some View {
        NavigationStack {
            CanvasView(initialDrawing: initialDrawing,
                       paper: controller.paper,
                       readOnly: controller.readOnly,
                       initialZoomFactor: Self.debugZoomFactor,
                       commands: commands,
                       onDrawingChange: { controller.drawingChanged($0) })
                .ignoresSafeArea(.container, edges: .bottom)
                .ignoresSafeArea(.keyboard)
                .background(Color(uiColor: PaperPalette.page).ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .safeAreaInset(edge: .top, spacing: 0) { banner }
                .onChange(of: isEditingTitle) { _, editing in
                    if !editing { finishTitleEditing() }
                }
                .onChange(of: showsPaper) { _, open in
                    if !open { commands.focusPage() }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        Task { await controller.commitTitle() }
                        controller.saveBeforeBackground()
                    }
                }
                .confirmationDialog("Your latest writing is not saved", isPresented: $closeFailed, titleVisibility: .visible) {
                    Button("Try Again") { close() }
                    Button("Save as a New Note") {
                        Task {
                            await controller.saveAsCopy()
                            if controller.saveState == .saved { onClose() }
                        }
                    }
                    Button("Leave Without Saving", role: .destructive) { onClose() }
                    Button("Keep Writing", role: .cancel) {}
                } message: {
                    Text("Leaving now loses what you wrote since the last save.")
                }
        }
    }

    private static var debugZoomFactor: CGFloat {
        #if DEBUG
        DebugLaunchOptions.current().zoomFactor
        #else
        1
        #endif
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: close) {
                Label(folderName, systemImage: "chevron.backward")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(closing)
            .accessibilityLabel("Back to \(folderName)")
        }
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                if showsTitleField {
                    TextField("Title", text: $controller.title)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .focused($isEditingTitle)
                        .submitLabel(.done)
                        // Focus changes inside a toolbar are not always reported, so Return finishes directly.
                        .onSubmit { finishTitleEditing() }
                        .onAppear { isEditingTitle = true }
                        .frame(minWidth: 200, idealWidth: 360, maxWidth: 420)
                } else {
                    Button { showsTitleField = true } label: {
                        Text(controller.title).font(.headline).foregroundStyle(.primary).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .disabled(controller.readOnly)
                    .frame(maxWidth: 420)
                    .accessibilityLabel("Title: \(controller.title)")
                    .accessibilityHint(controller.readOnly ? "" : "Double-tap to rename this note")
                }
                Text(controller.statusText)
                    .font(.caption)
                    .foregroundStyle(controller.saveState == .failed ? Color.red : .secondary)
                    .accessibilityLabel("Save status: \(controller.statusText)")
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { commands.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .disabled(!commands.canUndo || controller.readOnly)
                .keyboardShortcut("z", modifiers: .command)
            Button { commands.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
                .disabled(!commands.canRedo || controller.readOnly)
                .keyboardShortcut("z", modifiers: [.command, .shift])
            PaperPicker(paper: Binding(get: { controller.paper },
                                       set: { controller.setPaper($0.style, $0.density) }),
                        showing: $showsPaper)
                .disabled(controller.readOnly)
            if !controller.readOnly {
                Toggle(isOn: Binding(get: { commands.isToolPaletteVisible },
                                     set: { commands.setToolPaletteVisible($0) })) {
                    Label(commands.isToolPaletteVisible ? "Hide Tools" : "Show Tools",
                          systemImage: "pencil.tip.crop.circle")
                }
                .toggleStyle(.button)
            }
        }
    }

    @ViewBuilder
    private var banner: some View {
        if controller.readOnly {
            NoticeBar(text: "This note opens read only to keep it safe. It was saved by a newer version of Dephx Notes, or part of it could not be read.",
                      symbol: "lock")
        } else if controller.saveState == .failed {
            NoticeBar(text: "Your writing could not be saved. It is still here on the page.", symbol: "exclamationmark.triangle",
                      actionTitle: "Try Again") { Task { await controller.save() } }
        } else if let notice = controller.notice {
            NoticeBar(text: notice, symbol: "doc.on.doc", actionTitle: "OK") { controller.notice = nil }
        }
    }

    private func finishTitleEditing() {
        guard showsTitleField else { return }
        showsTitleField = false
        isEditingTitle = false
        Task { await controller.commitTitle() }
        commands.focusPage()
    }

    private func close() {
        closing = true
        isEditingTitle = false
        showsTitleField = false
        Task {
            await controller.commitTitle()
            if await controller.saveForClose() {
                onClose()
            } else {
                closing = false
                closeFailed = true
            }
        }
    }
}

/// A calm one-line notice under the toolbar.
private struct NoticeBar: View {
    let text: String
    let symbol: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
