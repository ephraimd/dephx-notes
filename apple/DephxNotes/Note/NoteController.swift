import DephxKit
import Observation
import PencilKit
import UIKit

/// One open note: its ink, paper and title, and when to save them. Saves run off the main thread,
/// one at a time and in order, 1.5 seconds after the last change, when the note closes, and when the
/// app goes to the background.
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

    @ObservationIgnored private let store: VaultStore
    @ObservationIgnored private var expectedHash: String?
    @ObservationIgnored private var textBoxes: [TextBox]
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private let queue = SaveQueue()

    static let saveDelay: Duration = .milliseconds(1500)

    init(bundle: NoteBundle, store: VaultStore) {
        summary = bundle.summary
        drawing = bundle.drawing
        paper = bundle.document.paper
        title = bundle.summary.title
        readOnly = bundle.readOnly
        textBoxes = bundle.document.textBoxes
        expectedHash = bundle.strokesHashAtLoad
        self.store = store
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
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            await self?.save()
        }
    }

    /// Renames the note's file to match the title. Called when the person finishes editing the title.
    func commitTitle() async {
        guard !readOnly else { title = summary.title; return }
        let wanted = title
        let current = summary
        guard FileIO.cleanTitle(wanted) != current.title else { title = current.title; return }
        let store = store
        let renamed = try? await queue.run { try store.renameNote(current, to: wanted) }
        if let renamed { summary = renamed }
        title = summary.title
    }

    // MARK: Saving

    /// Saves now if anything changed. Safe to call repeatedly; saves never overlap.
    func save() async {
        debounce?.cancel()
        guard !readOnly, saveState != .saved else { return }
        let savingRevision = revision
        let snapshot = (summary, drawing, paper, textBoxes, expectedHash)
        let store = store
        saveState = .saving
        do {
            let result = try await queue.run {
                try store.saveNote(summary: snapshot.0, drawing: snapshot.1, paper: snapshot.2,
                                   textBoxes: snapshot.3, expectedStrokesHash: snapshot.4)
            }
            expectedHash = result.strokesHash
            if result.savedAsCopy {
                notice = "This note was changed on another device, so your version was saved as \"\(result.summary.title)\". Both are in this folder."
                summary = result.summary
                title = result.summary.title
            } else {
                summary.modified = result.summary.modified
            }
            // Changes made while this save ran still need saving.
            saveState = revision == savingRevision ? .saved : .unsaved
            if saveState == .unsaved { markDirtyAgain() }
        } catch {
            saveState = .failed
        }
    }

    private func markDirtyAgain() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            await self?.save()
        }
    }

    /// Saves while the app moves to the background, asking iPadOS for time to finish.
    func saveBeforeBackground() {
        guard !readOnly, saveState != .saved else { return }
        let task = BackgroundTime()
        task.begin()
        Task {
            await save()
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

/// Runs vault writes one at a time, in the order they were asked for.
actor SaveQueue {
    func run<T: Sendable>(_ work: @Sendable () throws -> T) throws -> T {
        try work()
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
