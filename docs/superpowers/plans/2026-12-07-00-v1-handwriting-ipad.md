# Dephx Notes v1 (Handwriting-first iPad) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An iPad app that writes beautifully with Apple Pencil using every Apple Notes tool, organizes handwritten notes in folders and subfolders with an Apple Notes-style grid, lets notes move between folders, offers Lines & Grids paper, and saves every note in the open vault format so future apps can reopen it.

**Scope revision (2026-12-07, user call after plan review):** v1 is the writing and organizing core. Paste text boxes, Copy as Text, copy as image, PDF/PNG/SVG export and search move to **v1.1**. The format already has `text_boxes`, so v1.1 needs no format change. Markdown notes stay in v2.

**Architecture:** A Swift package (`DephxKit`) holds everything that is not UI: the vault format, the PencilKit bridge, folder/note storage, the SVG preview. It builds for iOS and macOS so its tests run fast on the Mac host. A thin iPad app target (`DephxNotes`) holds SwiftUI screens and the single `PKCanvasView`. The file format in `docs/vault-format.md` is the contract; the code is replaceable.

**Tech Stack:** Swift 6.2 toolchain (Swift 5 language mode), SwiftUI, UIKit, PencilKit, CryptoKit, XCTest, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-07-dephx-notes-design.md` (section 0 is the v1 scope). **Format:** `docs/vault-format.md`. **UI reference:** the "Dephx Notes v1 iPad UI" design canvas.

## Global Constraints

- iPadOS 18.0 deployment target, iPad only (`TARGETED_DEVICE_FAMILY = 2`). No entitlements beyond the default sandbox.
- One `PKCanvasView` per note, never nested in another scroll view; canvas grows only after a stroke ends (`canvasViewDrawingDidChange`).
- No file IO, JSON, SVG or thumbnail rendering on the main thread.
- Never modify a `.md` file the app did not create. Deletes go to `<vault>/.dephx/trash/`.
- Every save writes, in this order: `strokes.json`, `drawing.pkdrawing`, `drawing.meta.json`, `preview.svg`, companion `.md`. The meta file is written after the cache it vouches for, so a crash at any point leaves a stale cache that the reopen rules rebuild from `strokes.json`.
- One save at a time per note (a serial queue), so an older save can never land after a newer one.
- APIs newer than iPadOS 18 (`PKInk.InkType.reed`, `PKStrokePoint.threshold`, iOS 26) are used behind `#available`.
- Plain-language UI copy. No em-dashes or en-dashes anywhere.

## Review Focus

1. **iCloud files not downloaded yet:** a note whose `.md` or `strokes.json` is not downloaded must start downloading and never load as empty and then autosave over the real ink. A not-downloaded `.md` cannot be identified, so the scan starts its download and leaves it out until it arrives (it may be a plain Obsidian file). Check `ubiquitousItemDownloadingStatus` as well as the `.<name>.icloud` naming.
2. **Name collisions and odd titles:** creating, renaming or moving a note or folder onto an existing name picks `Name 2`, `Name 3`, never overwrites. Titles with `/`, `:` or leading dots are cleaned into a valid file name, never rejected.
3. **Deleting a folder that holds Obsidian files:** the prompt counts notes and other files separately, and everything moves to the vault trash.
4. **A note from a newer app version, or a damaged one:** `schema_version` above 1 or unreadable `strokes.json` opens read-only and is never overwritten.
5. **Changed on another device:** if `strokes.json` changed on disk since the note was opened, saving writes a copy note ("Title 2") instead of overwriting.
6. **Copied notes:** two `.md` files with the same `id` would share ink. The scan gives the newer-found duplicate a fresh id and copies the sidecar folder.
7. **Rotation and different iPad sizes:** strokes keep their page position because the page has a fixed logical width scaled to the screen.

---

## File Structure

```
apple/
├── project.yml
├── DephxKit/
│   ├── Package.swift                         # platforms: iOS 18, macOS 15
│   ├── Sources/DephxKit/
│   │   ├── Format/StrokeDocument.swift       # DONE: Codable schema v1
│   │   ├── Format/PaperMetrics.swift         # DONE: spacing, canvas scale
│   │   ├── Format/Hashing.swift              # DONE: sha256
│   │   ├── Format/CompanionMarkdown.swift    # create/parse/patch companion .md
│   │   ├── Ink/PencilKitBridge.swift         # PKDrawing <-> StrokeDocument, reopen rules
│   │   ├── Export/SVGRenderer.swift          # preview.svg
│   │   ├── Vault/VaultModels.swift           # FolderNode, NoteSummary, TrashReport, NoteBundle
│   │   ├── Vault/FileIO.swift                # coordinated atomic IO, unique names, title cleaning, iCloud status
│   │   └── Vault/VaultStore.swift            # scan, CRUD, trash, load/save
│   └── Tests/DephxKitTests/...
└── DephxNotes/
    ├── App/DephxNotesApp.swift, AppModel.swift, VaultAccess.swift
    ├── Library/LibraryView.swift, FolderSidebar.swift, FolderGallery.swift, NoteCard.swift,
    │           ThumbnailCache.swift, MoveSheet.swift, SettingsView.swift, WelcomeView.swift
    └── Note/NoteScreen.swift, NoteController.swift, CanvasView.swift, PaperView.swift, PaperPicker.swift
docs/fixtures/                                # sample notes every future app must read identically
```

---

### Task 1: Package scaffold, schema v1, paper metrics (DONE, commit 4c394a5)

`StrokeDocument` encodes compact, key-sorted JSON (deterministic bytes for hashing).

### Task 2: PencilKit bridge and the reopening rules

**Files:** `Ink/PencilKitBridge.swift`, `Tests/DephxKitTests/PencilKitBridgeTests.swift`

**Produces:**
- `PencilKitBridge.document(from drawing: PKDrawing, noteId: String, paper: PaperConfig, textBoxes: [TextBox]) -> StrokeDocument`: light-appearance sRGB color; masked strokes (pixel eraser) split per `maskedPathRanges` into visible sub-strokes; points written as 11-element tuples; values rounded (x, y, width, height to 2 decimals; force, altitude, azimuth, opacity, secondary_scale, threshold, time_offset to 3) so files stay small.
- `PencilKitBridge.drawing(from doc: StrokeDocument) -> PKDrawing`: maps `ink_identifier` first, then `tool`, back to `PKInk.InkType` (unknown -> `.pen`); restores transform, random seed, `secondaryScale`; `threshold` and `.reed` only behind `#available(iOS 26, macOS 26, *)`.
- `PencilKitBridge.toolName(for: PKInk.InkType) -> String`.
- `enum ReopenSource { case cache, rebuiltFromStrokes, legacyCacheOnly, empty }` and `PencilKitBridge.reopen(strokesJSON: Data?, pkdrawing: Data?, cachedHash: String?) -> ReopenResult` (`drawing`, `document?`, `source`, `readOnly`): unreadable strokes.json -> read-only; newer schema -> read-only.

- [ ] Tests: round trip all seven inks plus reed when available (ink type, color within 0.01, point location, force, size, opacity), transform and random seed round trip, masked stroke becomes visible pieces, cache used when hash matches, rebuild when stale or missing, unreadable strokes.json is read-only, newer schema is read-only, missing everything gives an empty drawing, rounding keeps location within 0.01.
- [ ] FAIL -> implement -> PASS -> commit.

### Task 3: Companion markdown, SVG preview, format fixtures

**Files:** `Format/CompanionMarkdown.swift`, `Export/SVGRenderer.swift`, tests `CompanionMarkdownTests.swift`, `SVGRendererTests.swift`, `FixtureTests.swift`, `docs/fixtures/`

**Produces:**
- `struct CompanionInfo` (`id`, `paper`, `created`, `updated`).
- `CompanionMarkdown.parse(_ raw: String) -> CompanionInfo?` (nil unless `type: handwritten` and `id` present). Also `parseHeader(_ prefix: String)` usable on the first 4 KB of a file.
- `CompanionMarkdown.make(id:title:paper:created:updated:relativePreviewPath:) -> String` (empty pasted-text and recognized-text marker sections are still written, ready for v1.1).
- `CompanionMarkdown.patch(_ raw: String, id:title:paper:updated:relativePreviewPath:) -> String` (preserves unknown frontmatter keys and text outside the managed parts).
- `CompanionMarkdown.previewPath(noteRelativePath: String, noteId: String) -> String` (`../` per folder level).
- `SVGRenderer.render(_ doc: StrokeDocument, includePaper: Bool) -> String`: viewBox = page width x content height, paper pattern, each stroke as a filled variable-width outline or round-capped polyline using `width`, opacity, color, transform; text boxes as escaped `<text>`.
- `docs/fixtures/`: `basic.strokes.json`, `all-inks.strokes.json`, `seven-field-points.strokes.json` (older 7-element points), `newer-schema.strokes.json`, `companion-with-user-edits.md`, plus their expected outputs; a test reads every fixture.

- [ ] Tests: plain Obsidian note ignored, make then parse, patch preserves unknown keys and user prose, preview path depth, SVG escapes text and draws one path per stroke, SVG deterministic, fixtures decode with documented defaults.
- [ ] FAIL -> implement -> PASS -> commit.

### Task 4: Vault store

**Files:** `Vault/VaultModels.swift`, `Vault/FileIO.swift`, `Vault/VaultStore.swift`, `Tests/DephxKitTests/VaultStoreTests.swift`

**Produces:**
- `struct FolderNode: Identifiable, Hashable` (`relativePath` ("" = root), `name`, `children`).
- `struct NoteSummary: Identifiable, Hashable` (`id`, `relativePath`, `title`, `folderPath`, `modified: Date`, `paper: PaperStyle`).
- `struct VaultSnapshot` (`root: FolderNode`, `notes: [NoteSummary]`, `pendingDownloads: Int`).
- `struct TrashReport` (`noteCount`, `otherFileCount`).
- `enum NoteLoadResult { case loaded(NoteBundle), notDownloaded }`; `struct NoteBundle` (`summary`, `drawing: PKDrawing`, `document: StrokeDocument`, `readOnly: Bool`, `strokesHashAtLoad: String?`).
- `enum SaveOutcome { case saved(NoteSummary), savedAsCopy(NoteSummary) }`.
- `final class VaultStore: @unchecked Sendable` with `init(root: URL)` and: `scan()`, `createFolder(named:in:)`, `createNote(title:in:paper:)`, `renameNote(_:to:)`, `renameFolder(_:to:)`, `moveNote(_:toFolder:)`, `moveFolder(_:into:)` (refuses moving a folder into itself), `trashReport(forFolder:)`, `trashNote(_:)`, `trashFolder(_:)`, `loadNote(_:)`, `saveNote(summary:drawing:paper:expectedStrokesHash:) -> SaveOutcome`, `writeVaultReadmeIfNeeded()`.
- `FileIO.uniqueName(base:ext:in:)`, `FileIO.cleanTitle(_:) -> String` (replaces `/ : \` and control characters, trims dots and spaces, empty -> "Untitled"), `FileIO.safeChild(_:of:)` (rejects `..` and empty for internal paths), coordinated atomic read and write, `downloadState(of:) -> .current | .notDownloaded | .downloading`, `startDownload(_:)`.
- Scan skips `.dephx`, `.obsidian`, `.git`, `.trash` and any dot-folder; reads only the first 4 KB of each `.md`.

- [ ] Tests: scan finds nested folders and only handwritten notes (plain `.md` untouched byte for byte), create and rename never overwrite, odd titles become valid names, save writes all five files in order and reopens, save after an external change writes a copy, move note keeps sidecar and fixes preview path, move folder into itself refused, trash folder counts notes and other files and destroys nothing, not-downloaded note reports `notDownloaded`, path traversal rejected, duplicate ids get a fresh id.
- [ ] FAIL -> implement -> PASS -> commit.

### Task 5: iPad app shell, vault access, folders, grid

**Files:** `apple/project.yml`, `DephxNotes/App/*`, `DephxNotes/Library/*`

- Welcome: **Choose a Folder** (Files picker, iCloud Drive) or **Keep Notes on This iPad** (app Documents; `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace` so it shows in Files). Bookmark saved; on failure show **Reconnect Folder**.
- `NavigationSplitView`: sidebar folder tree ("All Notes" plus nested folders, long-press menu: New Subfolder, Rename, Move, Delete). Detail: grid (default) or list of the folder's notes, newest first, subfolders shown first. Toolbar: **New Note**, Grid/List toggle, Settings.
- Note card long-press menu: Rename, Move to Folder, Delete. Dragging a note card onto a sidebar folder moves it.
- Empty folder state with **New Note**. Delete prompts: `Delete "Work"? 4 notes and 2 other files will move to the Dephx trash folder.`
- Thumbnails: `ThumbnailCache` (OS caches dir, keyed by note id + modified time), rendered off-main in light appearance.
- Settings: default paper, color theme (Olive by default; Ink Blue, Graphite, Clay), change folder, About (version, made by Adedamola Daniel, a product of Yconsoft Technologies, terms of use and source code links). Draw with Finger is the tool palette's own switch, as in Apple Notes (no second copy in Settings).
- Brand: the olive branch pen logo (the branch whittled to a sharp point, like the oldest pens) and app icon (light, dark, tinted) are generated by `scripts/brand/build.sh` from `scripts/brand/make_logo.py`; sources in `design/brand/`.
- [ ] `xcodegen generate` and `xcodebuild ... build` succeed. Launch in the simulator, create folders, subfolders and notes, move a note, screenshot grid and list. Commit.

### Task 6: The writing canvas

**Files:** `DephxNotes/Note/NoteScreen.swift`, `NoteController.swift`, `CanvasView.swift`, `PaperView.swift`, `PaperPicker.swift`

- `CanvasView` (`UIViewRepresentable`): one `PKCanvasView`, `drawingPolicy = .default` (follows the palette's Draw with Finger switch; Pencil only while the palette is hidden), clear background, `PKToolPicker` held strongly and shown when the note opens (all inks, erasers, lasso, ruler, colors; Pencil double-tap and squeeze come with it), `maximumSupportedContentVersion = .latest`. Fixed logical page width from `paper.canvasWidthPt`, minimum zoom = fit width, pinch up to 3x fit. Content height grows after each stroke to `max(2 x viewport, drawing.bounds.maxY + viewport)` in page points times zoom, keeping `contentOffset`.
- `PaperView` behind the ink (inserted at index 0). Its frame and scale are updated in `scrollViewDidZoom` and `scrollViewDidScroll` so lines stay locked to ink at every zoom; draws only the visible rect. Built and checked first, since it is the riskiest piece.
- `NoteController`: owns drawing, paper, title; marks dirty on change; debounced save 1.5 s after the last change, plus on leaving the note and on app background (inside a background task); saves go through one serial queue; read-only notes show a notice and never save; title rename on commit.
- Toolbar: title field, Lines & Grids menu (Blank, Lines narrow/medium/wide, Grid small/medium/large, Dots), undo, redo, Done. Save failure banner with **Retry**.
- [ ] Build, run in the simulator with Draw with Finger on: draw with every ink, erase, lasso move, change paper, zoom, rotate, leave and reopen, relaunch, confirm strokes return in place. Commit.

### Task 7: Verification and review

- [ ] `swift test --package-path apple/DephxKit` all pass; clean `xcodebuild` passes.
- [ ] Simulator walkthrough with screenshots: welcome, folders, subfolders, move, grid, list, note, every paper style, reopen after relaunch, delete folder prompt, trash on disk.
- [ ] Format check on the Mac: `strokes.json` readable, `preview.svg` opens in a browser, hand-edited `strokes.json` makes the app rebuild, a newer-schema note opens read-only.
- [ ] Long-note speed check: 2000 strokes open and save without visible stutter.
- [ ] Independent code review of the whole branch; fix findings.
- [ ] Report plainly what needs the physical iPad: Pencil latency and feel, palm rejection, double-tap, squeeze, iCloud Drive sync, free-account install.

### Deferred to v1.1

Paste text boxes on the page, Copy as Text (Select Area and Copy All, recognized in page-sized slices), Copy as Image, PDF/PNG/SVG export with ink-gap page breaks, search across titles and recognized handwriting, background recognition into the companion `.md`.
