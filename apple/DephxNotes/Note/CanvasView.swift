import SwiftUI
import PencilKit
import DephxKit

/// Toolbar commands for the page (undo, redo, showing and hiding the tool palette, returning
/// focus to the page), bridged from SwiftUI to the one canvas on screen.
@MainActor
final class CanvasCommands: ObservableObject {
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Whether the tool palette is on screen. Follows the system too: kept in sync by the
    /// tool picker observer when PencilKit shows or hides the palette itself.
    @Published fileprivate(set) var isToolPaletteVisible = true

    fileprivate weak var canvas: PKCanvasView?
    fileprivate weak var coordinator: CanvasView.Coordinator?
    private var observers: [NSObjectProtocol] = []

    init() {
        let names: [Notification.Name] = [.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange,
                                          .NSUndoManagerDidRedoChange, .NSUndoManagerCheckpoint]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func undo() {
        canvas?.undoManager?.undo()
        refresh()
    }

    func redo() {
        canvas?.undoManager?.redo()
        refresh()
    }

    /// Hides or shows the tool palette. Writing keeps working with the last tool while it is hidden.
    func setToolPaletteVisible(_ visible: Bool) {
        guard let canvas, let coordinator else { return }
        coordinator.setToolPaletteVisible(visible, for: canvas)
    }

    /// Gives the page keyboard focus again so the tool palette comes back (for example after
    /// editing the title).
    func focusPage() {
        // Wait one turn of the run loop: whatever had focus (the title field, a popover) is still
        // letting go of it, and taking it now would be undone.
        DispatchQueue.main.async { [weak self] in
            guard let self, let canvas, let coordinator else { return }
            coordinator.setToolPaletteVisible(isToolPaletteVisible, for: canvas)
        }
    }

    func refresh() {
        let manager = canvas?.undoManager
        let undo = manager?.canUndo ?? false
        let redo = manager?.canRedo ?? false
        if undo != canUndo { canUndo = undo }
        if redo != canRedo { canRedo = redo }
    }
}

/// The writing page: exactly one `PKCanvasView`, never inside another scroll view.
///
/// The page has a fixed logical width (`paper.canvasWidthPt`) scaled to fit the view, so strokes keep
/// their page position on rotation and on every iPad size.
struct CanvasView: UIViewRepresentable {
    /// Only read when the canvas is created. Later changes come from the writer, reported through
    /// `onDrawingChange`, so the drawing is never reset while open.
    let initialDrawing: PKDrawing
    var paper: PaperConfig
    /// A read-only note can be scrolled and zoomed but not written on.
    var readOnly: Bool = false
    /// Starting zoom relative to fitting the page width (1 = fit).
    var initialZoomFactor: CGFloat = 1
    let commands: CanvasCommands
    var onDrawingChange: (PKDrawing) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(commands: commands, onDrawingChange: onDrawingChange)
    }

    func makeUIView(context: Context) -> PageCanvasView {
        let canvas = PageCanvasView(paper: paper, zoomFactor: initialZoomFactor)
        canvas.drawing = initialDrawing
        // One switch decides whether a finger draws: Draw with Finger in the tool palette, as in
        // Apple Notes. `.default` follows it; with the palette hidden, only Apple Pencil draws.
        canvas.drawingPolicy = .default
        canvas.drawingGestureRecognizer.isEnabled = !readOnly
        canvas.delegate = context.coordinator
        commands.canvas = canvas
        commands.coordinator = context.coordinator

        let coordinator = context.coordinator
        let readOnly = readOnly
        canvas.onAttachedToWindow = { [weak coordinator, weak canvas] in
            // A read-only page shows no tools: there is nothing to write with.
            guard !readOnly, let coordinator, let canvas else { return }
            coordinator.showToolPicker(for: canvas)
        }
        return canvas
    }

    func updateUIView(_ canvas: PageCanvasView, context: Context) {
        context.coordinator.onDrawingChange = onDrawingChange
        canvas.paper = paper
        if canvas.drawingGestureRecognizer.isEnabled == readOnly { canvas.drawingGestureRecognizer.isEnabled = !readOnly }
    }

    static func dismantleUIView(_ canvas: PageCanvasView, coordinator: Coordinator) {
        coordinator.toolPicker.setVisible(false, forFirstResponder: canvas)
        coordinator.toolPicker.removeObserver(canvas)
        coordinator.toolPicker.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, PKToolPickerObserver {
        /// Held strongly: the palette disappears if its picker is released.
        let toolPicker = PKToolPicker()
        let commands: CanvasCommands
        var onDrawingChange: (PKDrawing) -> Void

        init(commands: CanvasCommands, onDrawingChange: @escaping (PKDrawing) -> Void) {
            self.commands = commands
            self.onDrawingChange = onDrawingChange
        }

        func showToolPicker(for canvas: PKCanvasView) {
            toolPicker.addObserver(canvas)
            toolPicker.addObserver(self)
            if #available(iOS 26, *) {
                canvas.pencilKitResponderState.activeToolPicker = toolPicker
            }
            setToolPaletteVisible(commands.isToolPaletteVisible, for: canvas)
        }

        /// Hiding keeps the picker active and the canvas first responder, so the Pencil keeps
        /// drawing with the last tool. On iPadOS 26 the hidden palette is active but offscreen and
        /// can come back by itself when the Pencil is used, as in Apple Notes.
        func setToolPaletteVisible(_ visible: Bool, for canvas: PKCanvasView) {
            if #available(iOS 26, *) {
                canvas.pencilKitResponderState.toolPickerVisibility = visible ? .visible : .hidden
            } else {
                toolPicker.setVisible(visible, forFirstResponder: canvas)
            }
            if !canvas.isFirstResponder { canvas.becomeFirstResponder() }
            if commands.isToolPaletteVisible != visible { commands.isToolPaletteVisible = visible }
        }

        func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
            // The palette also hides whenever the page loses focus (a menu opens, the title is edited).
            // That is not the person hiding it, so only changes while the page has focus count.
            guard commands.canvas?.isFirstResponder == true else { return }
            if commands.isToolPaletteVisible != toolPicker.isVisible {
                commands.isToolPaletteVisible = toolPicker.isVisible
            }
        }

        /// Writing on the page takes focus back, so the palette returns as the person left it.
        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            if !canvasView.isFirstResponder { canvasView.becomeFirstResponder() }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            // Called after a stroke ends (and after undo, redo, lasso edits), never mid-stroke,
            // so growing the page here can never move the page under the hand.
            (canvasView as? PageCanvasView)?.growPageForInk()
            onDrawingChange(canvasView.drawing)
            commands.refresh()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            (scrollView as? PageCanvasView)?.updatePaper()
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            (scrollView as? PageCanvasView)?.zoomDidChange()
        }
    }
}

/// `PKCanvasView` that keeps a fixed-width page fitted to its bounds, grows the page downward,
/// and keeps the paper pattern locked to the ink.
final class PageCanvasView: PKCanvasView {
    var paper: PaperConfig {
        didSet {
            guard paper != oldValue else { return }
            paperView.paper = paper
            updatePaper()
        }
    }

    var onAttachedToWindow: (() -> Void)?

    private let paperView: PaperView
    private let pageWidth: CGFloat
    /// Current page height in page points. Only grows while the note is open.
    private(set) var pageHeight: CGFloat = 0
    private var fitScale: CGFloat = 0
    private var laidOutSize: CGSize = .zero
    private let startZoomFactor: CGFloat

    init(paper: PaperConfig, zoomFactor: CGFloat) {
        self.paper = paper
        self.paperView = PaperView(paper: paper)
        self.pageWidth = CGFloat(paper.canvasWidthPt)
        self.startZoomFactor = min(max(zoomFactor, 1), PageGeometry.maxZoomFactor)
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        maximumSupportedContentVersion = .latest
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        alwaysBounceHorizontal = false
        bouncesZoom = true
        insertSubview(paperView, at: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onAttachedToWindow?() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        fitPageToWidth()
    }

    private var inkMaxY: CGFloat? {
        let bounds = drawing.bounds
        return bounds.isNull ? nil : bounds.maxY
    }

    private var viewportHeightInPagePoints: CGFloat {
        bounds.height / max(zoomScale, 0.0001)
    }

    /// First layout and every size change (rotation, Split View, Stage Manager).
    private func fitPageToWidth() {
        let newFit = PageGeometry.fitScale(viewWidth: bounds.width, pageWidth: pageWidth)
        let target: PageGeometry.Viewport
        if fitScale == 0 {
            target = .init(zoomScale: newFit * startZoomFactor, contentOffset: .zero)
        } else {
            target = PageGeometry.refit(zoomScale: zoomScale, contentOffset: contentOffset,
                                        oldFit: fitScale, newFit: newFit)
        }
        fitScale = newFit
        minimumZoomScale = newFit
        maximumZoomScale = newFit * PageGeometry.maxZoomFactor
        setZoomScale(target.zoomScale, animated: false)

        pageHeight = PageGeometry.grownPageHeight(current: pageHeight, inkMaxY: inkMaxY,
                                                  viewportHeight: viewportHeightInPagePoints)
        applyContentSize()
        contentOffset = PageGeometry.clampedOffset(target.contentOffset, contentSize: contentSize,
                                                   viewSize: bounds.size)
        updatePaper()
        debugLog("fit width=\(bounds.width) fit=\(newFit) zoom=\(zoomScale) pageHeight=\(pageHeight) contentSize=\(contentSize)")
    }

    func zoomDidChange() {
        applyContentSize()
        updatePaper()
    }

    /// Grows the page after a stroke ends so there is always at least one screen below the lowest ink.
    func growPageForInk() {
        let grown = PageGeometry.grownPageHeight(current: pageHeight, inkMaxY: inkMaxY,
                                                 viewportHeight: viewportHeightInPagePoints)
        guard grown > pageHeight else { return }
        pageHeight = grown
        let offset = contentOffset
        applyContentSize()
        contentOffset = offset
        debugLog("grew pageHeight=\(pageHeight) inkMaxY=\(inkMaxY ?? -1) contentSize=\(contentSize)")
    }

    private func applyContentSize() {
        let size = CGSize(width: pageWidth * zoomScale, height: pageHeight * zoomScale)
        if contentSize != size { contentSize = size }
    }

    func updatePaper() {
        paperView.cover(visible: CGRect(origin: contentOffset, size: bounds.size), zoomScale: zoomScale)
        // PencilKit owns the other subviews; make sure the paper stays behind all of them.
        if subviews.first !== paperView { sendSubviewToBack(paperView) }
    }

    private func debugLog(_ message: @autoclosure () -> String) {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "debugLog") { print("[canvas] \(message())") }
        #endif
    }
}
