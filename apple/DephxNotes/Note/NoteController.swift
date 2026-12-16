import DephxKit
import Observation
import OSLog
import PencilKit
import UIKit

/// One open note: its ink, paper and title, and when to save them. Saves run off the main thread
/// through a `NoteSession`, one at a time and in order, 3 seconds after the last change, when the
/// note closes, and when the app goes to the background. The external preview picture is only
/// redrawn when closing or leaving the app so mid-writing saves stay fast and light.
@MainActor
@Observable
final class NoteController {
    enum SaveState: Equatable {
        case saved
        case unsaved
        case saving
        case failed
    }

    private(set) var summary: NoteSummary
    private(set) var drawing: PKDrawing
    private(set) var paper: PaperConfig
    var title: String
    let readOnly: Bool
    private(set) var saveState: SaveState = .saved
    /// A one-time notice, e.g. that this version went into a copy because another device changed the note.
    var notice: String?

    @ObservationIgnored private let session: NoteSession
    @ObservationIgnored private var textBoxes: [TextBox]
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var previewPending = false

    static let saveDelay: Duration = .milliseconds(3000)
    private static let log = Logger(subsystem: "com.dephx.notes", category: "note")

    init(bundle: NoteBundle, store: VaultStore) {
        summary = bundle.summary
        drawing = bundle.drawing
        paper = bundle.document.paper
        title = bundle.summary.title
        readOnly = bundle.readOnly
        textBoxes = bundle.document.textBoxes
        session = NoteSession(store: store, summary: bundle.summary, strokesHash: bundle.strokesHashAtLoad)
    }

    enum Opening {
        case ready(NoteController)
        case notDownloaded
        case failed
    }

    static func open(_ note: NoteSummary, store: VaultStore) async -> Opening {
        let result = await Task.detached { try? store.loadNote(note) }.value
        switch result {
        case .loaded(let bundle)?: return .ready(NoteController(bundle: bundle, store: store))
        case .notDownloaded?: return .notDownloaded
        case nil: return .failed
        }
    }

    // MARK: Changes

    func drawingChanged(_ newDrawing: PKDrawing) {
        drawing = newDrawing
        markDirty()
    }

    func setPaper(_ style: PaperStyle, _ density: PaperDensity) {
        guard style != paper.style || density != paper.density else { return }
        paper = paper.with(style: style, density: density)
        markDirty()
    }

    private func markDirty() {
        guard !readOnly else { return }
        revision += 1
        saveState = .unsaved
        scheduleSave()
    }

    private func scheduleSave() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            await self?.save(includePreview: false)
        }
    }

    /// Renames the note's file to match the title. Called when the person finishes editing the title.
    func commitTitle() async {
        guard !readOnly else { title = summary.title; return }
        guard FileIO.cleanTitle(title) != summary.title else { title = summary.title; return }
        do {
            summary = try await session.rename(to: title)
        } catch {
            Self.log.error("Rename failed: \(String(describing: error), privacy: .public)")
        }
        title = summary.title
    }

    // MARK: Saving

    /// Saves now if anything changed. Safe to call repeatedly: the session runs saves in order and
    /// each one uses the note's latest name and file state.
    func save(includePreview: Bool = true) async {
        debounce?.cancel()
        guard !readOnly else { return }
        if saveState == .saved {
            if includePreview, previewPending {
                do {
                    try await session.flushPreviewIfNeeded()
                    previewPending = false
                } catch {
                    Self.log.error("Preview update failed: \(String(describing: error), privacy: .public)")
                }
            }
            return
        }
        await write(includesPreview: includePreview) { session, drawing, paper, boxes in
            try await session.save(drawing: drawing, paper: paper, textBoxes: boxes, writePreview: includePreview)
        }
    }

    /// Keeps the page as a new note when the original cannot be saved.
    func saveAsCopy() async {
        debounce?.cancel()
        guard !readOnly else { return }
        await write(includesPreview: true) { session, drawing, paper, boxes in
            try await session.saveAsCopy(drawing: drawing, paper: paper, textBoxes: boxes)
        }
    }

    private func write(includesPreview: Bool,
                       _ work: (NoteSession, PKDrawing, PaperConfig, [TextBox]) async throws -> SaveResult) async {
        let savingRevision = revision
        saveState = .saving
        do {
            let result = try await work(session, drawing, paper, textBoxes)
            previewPending = !(includesPreview || result.savedAsCopy)
            if result.savedAsCopy, result.summary.id != summary.id {
                notice = "Your writing is saved as \"\(result.summary.title)\" in the same folder, and you are now writing in it."
                title = result.summary.title
            }
            summary = result.summary
            // Changes made while this save ran still need saving.
            if revision == savingRevision {
                saveState = .saved
            } else {
                saveState = .unsaved
                scheduleSave()
            }
        } catch {
            Self.log.error("Save failed: \(String(describing: error), privacy: .public)")
            saveState = .failed
        }
    }

    /// Saves until nothing is left unsaved, for closing the note. Returns false if saving failed.
    func saveForClose() async -> Bool {
        for _ in 0..<5 {
            await save(includePreview: true)
            if saveState == .saved || readOnly { return true }
            if saveState == .failed { return false }
        }
        return saveState == .saved
    }

    /// Saves while the app moves to the background, asking iPadOS for time to finish.
    func saveBeforeBackground() {
        guard !readOnly, saveState != .saved || previewPending else { return }
        let task = BackgroundTime()
        task.begin()
        Task {
            await save(includePreview: true)
            task.end()
        }
    }

    var statusText: String {
        if readOnly { return "Read only" }
        switch saveState {
        case .saved: return "Saved"
        case .unsaved, .saving: return "Saving"
        case .failed: return "Not saved"
        }
    }
}

/// Extra time from iPadOS to finish a save after the app leaves the screen. Ends exactly once.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    func begin() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Save note") { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
