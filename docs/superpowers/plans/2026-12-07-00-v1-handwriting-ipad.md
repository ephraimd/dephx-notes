# Dephx Notes v1 (Handwriting-first iPad) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An iPad app that writes beautifully with Apple Pencil, organizes handwritten notes in folders and subfolders with an Apple Notes-style grid, copies handwriting as text, exports PDF/PNG/SVG, and saves every note in the open vault format so future apps can reopen it.

**Architecture:** A Swift package (`DephxKit`) holds everything that is not UI: the vault format, the PencilKit bridge, folder/note storage, OCR, and export math. It builds for iOS and macOS so its tests run fast on the Mac host. A thin iPad app target (`DephxNotes`) holds SwiftUI screens and the single `PKCanvasView`. The file format in `docs/vault-format.md` is the contract; the code is replaceable.

**Tech Stack:** Swift 6.2 toolchain (Swift 5 language mode), SwiftUI, UIKit, PencilKit, Vision, CryptoKit, XCTest, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-07-dephx-notes-design.md` (section 0 is the v1 scope). **Format:** `docs/vault-format.md`.

## Global Constraints

- iPadOS 18.0 deployment target, iPad only (`TARGETED_DEVICE_FAMILY = 2`). No entitlements beyond the default sandbox.
- One `PKCanvasView` per note, never nested in another scroll view; canvas grows only in `canvasViewDrawingDidChange`.
- No file IO, JSON, SVG, OCR or thumbnail rendering on the main thread.
- Never modify a `.md` file the app did not create. Deletes go to `<vault>/.dephx/trash/`.
- Every save writes `strokes.json`, `drawing.pkdrawing`, `drawing.meta.json`, `preview.svg`, and the companion `.md`.
- Plain-language UI copy. No em-dashes or en-dashes anywhere.

## Review Focus

1. **iCloud files not downloaded yet:** opening a note whose `strokes.json` is still an `.icloud` placeholder must report "not downloaded" and start the download, never load as empty and then autosave over the real ink (Task 4 test `testLoadReportsNotDownloadedForPlaceholder`; app saves only when the user changed something).
2. **Name collisions:** creating, renaming or moving a note or folder onto an existing name must pick `Name 2`, `Name 3`, never overwrite (Task 4 test `testCreateAndRenameNeverOverwrite`).
3. **Deleting a folder that holds Obsidian files:** the prompt counts notes and other files separately, and everything moves to the vault trash (Task 4 test `testTrashFolderCountsNotesAndOtherFilesAndDestroysNothing`).
4. **A note from a newer app version:** `schema_version` above 1 opens read-only and is never overwritten (Task 2 test `testNewerSchemaIsReadOnly`, enforced in Task 7).
5. **Rotation and different iPad sizes:** strokes keep their page position because the page has a fixed logical width scaled to the screen (Task 1 test `testCanvasScaleFitsWidth`).

---

## File Structure

```
apple/
├── project.yml
├── DephxKit/
│   ├── Package.swift                         # platforms: iOS 18, macOS 15
│   ├── Sources/DephxKit/
│   │   ├── Format/StrokeDocument.swift       # Codable schema v1 (paper, strokes, text boxes)
│   │   ├── Format/PaperMetrics.swift         # style/density spacing, canvas scale helper
│   │   ├── Format/CompanionMarkdown.swift    # create/parse/patch companion .md
│   │   ├── Ink/PencilKitBridge.swift         # PKDrawing <-> StrokeDocument
│   │   ├── Vault/VaultModels.swift           # FolderNode, NoteSummary, TrashReport, NoteBundle
│   │   ├── Vault/VaultStore.swift            # scan, CRUD, trash, load/save bundles (coordinated, atomic)
│   │   ├── Vault/FileIO.swift                # coordinated atomic read/write, sha256, unique names, iCloud placeholders
│   │   ├── Export/PageBreaks.swift           # ink-gap page slicing
│   │   ├── Export/SVGRenderer.swift          # vector preview
│   │   └── OCR/TextRecognition.swift         # Vision OCR + reading-order merge
│   └── Tests/DephxKitTests/...
└── DephxNotes/
    ├── App/DephxNotesApp.swift, AppModel.swift, VaultAccess.swift
    ├── Library/LibraryView.swift, FolderSidebar.swift, FolderGallery.swift, NoteCard.swift,
    │           ThumbnailCache.swift, MoveSheet.swift, SettingsView.swift, WelcomeView.swift
    └── Note/NoteScreen.swift, NoteController.swift, CanvasView.swift, PaperView.swift,
             TextBoxView.swift, PaperPicker.swift, SelectAreaOverlay.swift, ExportSheet.swift,
             InkImaging.swift
```

---

### Task 1: Package scaffold, schema v1, paper metrics

**Files:** `apple/DephxKit/Package.swift`, `Format/StrokeDocument.swift`, `Format/PaperMetrics.swift`, `Tests/DephxKitTests/FormatTests.swift`

**Produces:**
- `struct StrokeDocument: Codable, Equatable` (`schemaVersion`, `noteId`, `paper: PaperConfig`, `strokes: [StrokeRecord]`, `textBoxes: [TextBox]`), snake_case keys exactly as `docs/vault-format.md`; `static let currentSchemaVersion = 1`; `func encodedJSON() throws -> Data` (sorted keys, pretty) and `static func decode(_ data: Data) throws -> StrokeDocument`.
- `enum PaperStyle: String { blank, lined, grid, dotted }`, `enum PaperDensity: String { narrow, medium, wide }`, `struct PaperConfig` (`style`, `density`, `lineSpacingPt`, `canvasWidthPt`, `canvasHeightPt`).
- `struct StrokeRecord` (`tool: String`, `inkIdentifier: String`, `colorRGBA: [Double]`, `baseWidthPt`, `transform: [Double]`, `randomSeed: UInt32?`, `points: [[Double]]`), points encoded as 9-element arrays.
- `struct TextBox: Codable, Identifiable` (`id: String`, `x`, `y`, `width`, `height`, `text`, `fontSizePt`).
- `PaperMetrics.spacing(style:density:) -> Double` (lined 24/32/44, grid 20/28/40, dotted 20/28/40, blank 0); `PaperMetrics.defaultCanvasWidth = 820`; `PaperMetrics.canvasScale(viewWidth:canvasWidth:) -> Double`.

- [ ] Write tests: `testJSONUsesContractKeys` (encoded JSON contains `schema_version`, `line_spacing_pt`, `ink_identifier`, `color_rgba`, `text_boxes`, `font_size_pt`), `testRoundTripDecode`, `testSpacingPresets` (narrow < medium < wide, blank = 0), `testCanvasScaleFitsWidth` (820 on 1180 wide -> 1.439..., on 820 -> 1.0).
- [ ] Run `swift test --package-path apple/DephxKit` -> FAIL. Implement. Run -> PASS. Commit.

### Task 2: PencilKit bridge and the reopening rules

**Files:** `Ink/PencilKitBridge.swift`, `Tests/DephxKitTests/PencilKitBridgeTests.swift`

**Produces:**
- `PencilKitBridge.document(from drawing: PKDrawing, noteId: String, paper: PaperConfig, textBoxes: [TextBox]) -> StrokeDocument` (light-appearance sRGB color; masked strokes split per `maskedPathRanges` into visible sub-strokes).
- `PencilKitBridge.drawing(from doc: StrokeDocument) -> PKDrawing` (maps `tool`/`ink_identifier` back to `PKInk.InkType`, unknown -> `.pen`; restores transform and random seed).
- `PencilKitBridge.toolName(for: PKInk.InkType) -> String`.
- `enum ReopenSource { case cache, rebuiltFromStrokes }` and `PencilKitBridge.reopen(strokesJSON: Data?, pkdrawing: Data?, cachedHash: String?) -> (drawing: PKDrawing, document: StrokeDocument?, source: ReopenSource, readOnly: Bool)`.

- [ ] Tests: `testRoundTripAllSevenInks` (pen, monoline, fountainPen, watercolor, pencil, marker, crayon: ink type, color within 0.01, point location/force/size/opacity), `testTransformRoundTrips`, `testReopenUsesCacheWhenHashMatches`, `testReopenRebuildsWhenHashStale`, `testReopenRebuildsWhenCacheMissing`, `testNewerSchemaIsReadOnly`, `testMissingStrokesGivesEmptyDrawing`.
- [ ] FAIL -> implement -> PASS -> commit.

### Task 3: Companion markdown

**Files:** `Format/CompanionMarkdown.swift`, `Tests/DephxKitTests/CompanionMarkdownTests.swift`

**Produces:**
- `struct CompanionInfo` (`id`, `paper`, `created`, `updated`, `recognizedText`, `pastedText`).
- `CompanionMarkdown.parse(_ raw: String) -> CompanionInfo?` (nil unless `type: handwritten` and `id` present).
- `CompanionMarkdown.make(id:title:paper:created:updated:relativePreviewPath:pastedText:recognizedText:) -> String`.
- `CompanionMarkdown.patch(_ raw: String, title:paper:updated:relativePreviewPath:pastedText:recognizedText:) -> String` (preserves unknown frontmatter keys, text outside markers).
- `CompanionMarkdown.previewPath(noteRelativePath: String, noteId: String) -> String` (`../` per folder level).

- [ ] Tests: `testParseIgnoresPlainObsidianNote`, `testMakeThenParse`, `testPatchPreservesUnknownKeysAndUserProse`, `testPreviewPathDepth` (`A.md` -> `.dephx/notes/<id>/preview.svg`, `W/S/A.md` -> `../../.dephx/...`).
- [ ] FAIL -> implement -> PASS -> commit.

### Task 4: Vault store

**Files:** `Vault/VaultModels.swift`, `Vault/FileIO.swift`, `Vault/VaultStore.swift`, `Tests/DephxKitTests/VaultStoreTests.swift`

**Produces:**
- `struct FolderNode: Identifiable, Hashable` (`relativePath` ("" = root), `name`, `children: [FolderNode]`).
- `struct NoteSummary: Identifiable, Hashable` (`id`, `relativePath`, `title`, `folderPath`, `modified: Date`, `paper: PaperStyle`, `recognizedText: String`, `isDownloaded: Bool`).
- `struct VaultSnapshot` (`root: FolderNode`, `notes: [NoteSummary]`).
- `struct TrashReport` (`noteCount: Int`, `otherFileCount: Int`).
- `enum NoteLoadResult { case loaded(NoteBundle), notDownloaded }`; `struct NoteBundle` (`summary`, `drawing: PKDrawing`, `document: StrokeDocument`, `readOnly: Bool`, `strokesModified: Date?`).
- `final class VaultStore: @unchecked Sendable` with `init(root: URL)` and: `scan() throws -> VaultSnapshot`, `createFolder(named:in:) throws -> String`, `createNote(title:in:paper:) throws -> NoteSummary`, `renameNote(_:to:) throws -> NoteSummary`, `renameFolder(_:to:) throws -> String`, `moveNote(_:toFolder:) throws -> NoteSummary`, `moveFolder(_:into:) throws -> String`, `trashReport(forFolder:) throws -> TrashReport`, `trashNote(_:) throws`, `trashFolder(_:) throws`, `loadNote(_:) throws -> NoteLoadResult`, `saveNote(summary:drawing:textBoxes:paper:recognizedText:) throws -> NoteSummary`, `writeVaultReadmeIfNeeded()`.
- `FileIO.uniqueName(base:ext:in:) -> String`, `FileIO.safeChild(_:of:) throws -> URL` (rejects `..`, `/`, empty), coordinated atomic `read`/`write`, `sha256Hex(_:)`, `placeholderURL(for:)`.

- [ ] Tests: `testScanFindsNestedFoldersAndOnlyHandwrittenNotes` (plain `.md` ignored and untouched byte-for-byte), `testCreateAndRenameNeverOverwrite`, `testSaveWritesAllFiveFilesAndReopens`, `testMoveNoteKeepsSidecarAndFixesPreviewPath`, `testTrashFolderCountsNotesAndOtherFilesAndDestroysNothing`, `testLoadReportsNotDownloadedForPlaceholder`, `testRejectsPathTraversal`, `testScanTreatsPlaceholderAsNote`.
- [ ] FAIL -> implement -> PASS -> commit.

### Task 5: Export math and OCR merge

**Files:** `Export/PageBreaks.swift`, `Export/SVGRenderer.swift`, `OCR/TextRecognition.swift`, tests `ExportTests.swift`, `TextRecognitionTests.swift`

**Produces:**
- `PageBreaks.slices(occupied: [ClosedRange<Double>], contentHeight: Double, pageHeight: Double, lookback: Double) -> [ClosedRange<Double>]`; `PageBreaks.occupiedBands(document:)`.
- `SVGRenderer.render(_ doc: StrokeDocument, includePaper: Bool) -> String`.
- `TextRecognition.recognize(cgImage: CGImage) async throws -> [RecognizedLine]` (`RecognizedLine(text, minY)` in image-top-down coordinates, `.accurate`, language correction on).
- `TextRecognition.merge(lines: [RecognizedLine], textBoxes: [TextBox]) -> String` (sorted by y).

- [ ] Tests: `testBreakFallsInGapNotThroughLine`, `testOversizedStrokeTerminates`, `testSVGEscapesTextAndDrawsPaths`, `testMergeOrdersByY`, `testVisionReadsRenderedText` (renders "Dephx Notes" with CoreText, expects both words).
- [ ] FAIL -> implement -> PASS -> commit.

### Task 6: iPad app shell, vault access, folders, grid

**Files:** `apple/project.yml`, `DephxNotes/App/*`, `DephxNotes/Library/*`

- Welcome screen: **Choose a Folder** (Files picker, iCloud Drive) or **Keep Notes on This iPad** (app Documents; `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace` so it shows in Files). Bookmark saved; on failure show **Reconnect Folder**.
- `NavigationSplitView`: sidebar folder tree (vault root as "All Notes" plus nested folders, context menu: New Subfolder, Rename, Move, Delete). Detail: grid (default) or list of the folder's notes sorted by modified, with toolbar **New Note**, Grid/List toggle, `.searchable` (title + recognized text across the vault), Settings (default paper, change folder).
- Empty folder state with **New Note**. Delete prompts: `Delete "Work"? 4 notes and 2 other files will move to the Dephx trash folder.`
- Thumbnails: `ThumbnailCache` (OS caches dir, keyed by note id + modified time), rendered off-main from the note's drawing in light appearance.
- [ ] `xcodegen generate` and `xcodebuild ... build` succeed. Launch in the simulator, create folders and notes, screenshot grid and list. Commit.

### Task 7: The writing canvas

**Files:** `DephxNotes/Note/NoteScreen.swift`, `NoteController.swift`, `CanvasView.swift`, `PaperView.swift`, `TextBoxView.swift`, `PaperPicker.swift`

- `CanvasView` (`UIViewRepresentable`): one `PKCanvasView`, `drawingPolicy = .pencilOnly` (Settings toggle for finger drawing), clear background, `PKToolPicker` shown when the note opens, `maximumSupportedContentVersion = .latest`. Fixed logical page width from `paper.canvasWidthPt`, zoom scale = fit width (pinch up to 3x). Content height grows after each stroke to `max(viewport, (drawing.bounds.maxY + overscroll) * zoom)`, keeping `contentOffset`.
- `PaperView` behind the ink (inserted at index 0, `CATiledLayer`, follows zoom/scroll), `TextBoxView`s above it in page coordinates (drag to move, corner to resize, tap to edit, standard copy).
- `NoteController`: owns drawing, text boxes, paper, title; marks dirty on change; debounced save 1.5 s after the last change, plus on leaving the note and on app background; save runs off-main through `VaultStore.saveNote`; read-only notes never save; title edits rename the file.
- Toolbar: title field, Lines & Grids menu (Blank, Lines narrow/medium/wide, Grid small/medium/large, Dots), Paste Text, Copy as Text menu, Export, Done.
- [ ] Build, run in the simulator, draw with the pointer (finger-drawing toggle on), change paper, paste text, rotate, reopen, confirm strokes return in place. Commit.

### Task 8: Copy as Text, copy image, export

**Files:** `SelectAreaOverlay.swift`, `InkImaging.swift`, `ExportSheet.swift`, `NoteScreen.swift`

- Copy as Text menu: **Select Area** (drag a rectangle; OCR that region of the page rendered in light appearance at 3x on white, merge intersecting text boxes) and **Copy All**. A short banner shows the copied text or "No text found in that area." **Copy All as Image** puts a PNG on the clipboard.
- Background recognition 2 s after writing stops, stored in the companion `.md` for search.
- Export sheet: PDF (pages sliced by `PageBreaks`, paper included), PNG, SVG, shared via `ShareLink`/activity sheet.
- [ ] Build, run, write text with the pointer, copy as text, export PDF and open it. Commit.

### Task 9: Verification and review

- [ ] `swift test --package-path apple/DephxKit` all pass; `xcodebuild` clean build passes.
- [ ] Simulator walkthrough with screenshots: welcome, folders, grid, list, note, paper styles, text box, copy as text, export, reopen after relaunch, delete folder prompt.
- [ ] Independent code review of the whole branch; fix findings.
- [ ] Report plainly what needs the physical iPad: Pencil latency and feel, palm rejection, double-tap, squeeze, iCloud Drive sync between devices, free-account install.
