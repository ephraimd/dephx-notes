# Plan 3: Handwritten Canvas, Apple Notes Controls, Vision OCR, and Export Implementation Plan

> **Status: Deferred to v2+.** v1 is pure Swift and iPad-only; see `2026-12-07-00-v1-handwriting-ipad.md`. Do not execute this plan until v2 starts, and reconcile it with `docs/vault-format.md` first.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver Apple Notes-grade handwriting on iPadOS (`PKCanvasView` + full `PKToolPicker`, Lines & Grids, continuous vertical growth, pasted text boxes, lossless `PKDrawing` <-> canonical `strokes.json` sync), crisp read-only ink viewing on native macOS, free on-device Vision OCR (partial Select Area -> Copy as Text, Select All -> Copy as Text, background search indexing & Gallery thumbnail generation), and one-tap PDF/Markdown/SVG/Folder export.

**Architecture:** On iPadOS, each handwritten note mounts exactly ONE `PKCanvasView` (no nested scroll views) that owns panning, zooming, paper grid drawing, and canvas-space text box overlays; all heavy work (`strokes.json` serialization, SVG regeneration, Vision OCR, and Gallery thumbnail rendering) runs asynchronously off the main thread so writing stays locked at 120Hz/240Hz. On native macOS 15+, a CoreGraphics/SwiftUI Canvas renders `strokes.json` crisply with full editing for titles, links, tags, pasted text boxes, Copy as Text, and export.

**Tech Stack:** Swift 6, SwiftUI, PencilKit (`PKCanvasView`, `PKToolPicker`, `PKDrawing`, `PKStroke`), Vision (`VNRecognizeTextRequest`), CoreGraphics / PDFKit, `DephxNotesShared` & `DephxCoreFFI` (from Plans 1 and 2).

**Spec:** `docs/superpowers/specs/2026-12-07-dephx-notes-design.md`
**Prerequisites:** Plans 1 and 2 completed and passing all tests.

## Global Constraints

- Exactly ONE `PKCanvasView` per handwritten note on iPadOS; NEVER nest `PKCanvasView` inside another `UIScrollView`.
- Never use `PKStrokeRecognizer` (does not exist in Apple SDKs) and never use `PaperKit` (opaque blob breaks canonical `strokes.json`).
- Expand canvas height ONLY after stroke end (`canvasViewDrawingDidChange`), never mid-stroke.
- Never block the main thread with JSON serialization, Vision OCR, SVG export, or thumbnail rendering.
- All 7 PencilKit ink types (`pen`, `monoline`, `fountain_pen`, `watercolor`, `pencil`, `marker`, `crayon`), object/pixel eraser, Apple Pencil double-tap, Apple Pencil Pro squeeze, and native lasso move must work via `PKToolPicker`.
- Verify physical-device behavior honestly: simulator builds prove layout and logic, NOT physical Apple Pencil 240Hz latency or double-tap/squeeze feel. Report untested hardware items plainly.
- No em-dashes (U+2014) or en-dashes (U+2013) anywhere in UI copy, docs, or comments.

## Review Focus

1. **All 7 PencilKit tool types round-trip cleanly:** Converting `PKDrawing` -> `StrokeDocument` -> `PKDrawing` must preserve tool type (`pen`, `monoline`, `fountain_pen`, `watercolor`, `pencil`, `marker`, `crayon`), RGBA alpha, width, and pressure/tilt point attributes without silently collapsing tools to default pen (pinned in Task 1).
2. **Dark Mode ink OCR contrast:** Light/white strokes drawn in Dark Mode must be rasterized with forced high-contrast dark ink on a white background before running `VNRecognizeTextRequest`, or Vision OCR accuracy degrades severely (pinned in Task 5).
3. **Reading-order merge of ink OCR + pasted text boxes:** Both **Copy All as Text** and **Select Area -> Copy as Text** must interleave recognized ink lines and intersecting pasted text boxes by vertical Y position (top-to-bottom), and display a calm message ("No text found in selected area") when nothing is recognized (pinned in Task 5).
4. **Cross-OS stale `drawing.pkdrawing` cache recovery:** When `load_stroke_bundle` returns `pkdrawing_stale == true` (e.g., edited later on Android/Linux/Windows), iPadOS must reconstruct `PKDrawing` from canonical `strokes.json` instead of loading stale Apple cache bytes (pinned in Task 1 & Task 3).
5. **Post-stroke dynamic vertical growth without scroll jumps:** Growing `contentSize.height` when a stroke enters the bottom buffer must leave `contentOffset` unchanged and never run while `isDrawing` is active (pinned in Task 3).

---

## File Structure

- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/PencilKitBridge.swift` - Lossless `PKDrawing` <-> `StrokeDocument` converter mapping all 7 tool types, RGBA colors, and full `PKStrokePoint` tuples; handles stale cache reconstruction.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/PaperMetrics.swift` - Canonical paper styles (`blank`, `lined`, `grid`, `dotted`) and densities (`narrow`/`small`, `medium`, `wide`/`large`) with exact point spacings and Light/Dark tint helpers.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/PaperBackgroundRenderer.swift` - CoreGraphics paper background renderer shared by iPadOS canvas, macOS ink view, thumbnails, and vector PDF export.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/LinesAndGridsPickerView.swift` - Apple Notes-style visual picker menu for None (Blank), Lines (Narrow/Medium/Wide), Grid (Small/Medium/Large), and Dotted, plus Settings default paper preference.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenDraftController.swift` - `@MainActor @Observable` controller coordinating `StrokeDocument`, pasted text boxes, paper style, links/tags, ~1.5s debounced background save, conflict banner, background OCR, and thumbnail generation.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenHeaderView.swift` - Plain-text editable title + single-row `Links & Tags` chips + `+ Link` note picker.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/CanvasTextBoxView.swift` - Movable, resizable, editable text card overlaid in canvas coordinate space with standard text selection/copy and clickable `[[wikilinks]]`.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/SelectAreaOverlayView.swift` - Dedicated toolbar-toggled drag-marquee overlay for **Select Area -> Copy as Text**.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenNoteView.swift` - Unified handwritten note screen hosting header, toolbar (Lines & Grids, Paste Text, Select Area -> Copy as Text, Copy All, Export), conflict banner, and platform canvas.
- `apple/DephxNotes-iPadOS/Canvas/IPadPencilCanvasView.swift` - `UIViewRepresentable` hosting ONE `PKCanvasView` with `PKToolPicker`, Apple Pencil double-tap/squeeze support, paper layer, text-box subviews, and post-stroke vertical growth.
- `apple/DephxNotes-macOS/Canvas/MacInkCanvasView.swift` - Native macOS AppKit/SwiftUI scrollable/zoomable CoreGraphics ink renderer displaying `strokes.json` crisply (read-only ink in v1) with interactive text boxes and Select Area -> Copy as Text.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Services/VisionOCRService.swift` - Background actor running `VNRecognizeTextRequest` (`.accurate`), Dark-Mode high-contrast stroke rasterization, and reading-order text-box merge.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Export/HandwrittenPDFExporter.swift` - Vector CoreGraphics/PDFKit exporter consuming `dephx-core.compute_pdf_page_breaks` so lines of ink are never sliced across pages.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Export/MarkdownPDFExporter.swift` - Formatted Core Obsidian Markdown -> paginated PDF exporter.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Export/ExportSheetView.swift` - Single-note & folder export UI (PDF, Markdown, SVG, PNG, folder/zip) wired to iPad Share Sheet and macOS `NSSavePanel`.

---

### Task 1: `PKDrawing` <-> `StrokeDocument` Converter & Stale Cache Handling

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/PencilKitBridge.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/PencilKitBridgeTests.swift`

**Interfaces:**
- Consumes: `StrokeDocument`, `StrokeData`, `StrokeTool`, `StrokeBundle` from `DephxCoreFFI`, PencilKit (`PKDrawing`, `PKStroke`, `PKStrokePath`, `PKStrokePoint`, `PKInk`).
- Produces:
  - `PencilKitBridge.toStrokeDocument(drawing: PKDrawing, noteId: String, paper: PaperConfig, textBoxes: [TextBoxData]) -> StrokeDocument`
  - `PencilKitBridge.toPKDrawing(from document: StrokeDocument) -> PKDrawing`
  - `PencilKitBridge.loadPreferredDrawing(from bundle: StrokeBundle) throws -> PKDrawing` (loads `drawing.pkdrawing` when `bundle.pkdrawingExists && !bundle.pkdrawingStale`, otherwise reconstructs via `toPKDrawing(from: bundle.document)`)

- [ ] **Step 1: Write failing tests for all 7 tool round-trips and stale cache fallback**

In `PencilKitBridgeTests.swift`:
- `testRoundTripPreservesAllSevenToolsColorAndPointAttributes`: constructs `PKStroke`s for `.pen`, `.monoline`, `.fountainPen`, `.watercolor`, `.pencil`, `.marker`, `.crayon` with distinct RGBA colors and pressure/altitude/azimuth/size values; converts `PKDrawing` -> `StrokeDocument` -> `PKDrawing` and asserts count, ink types, color channels (within 0.01), and point coordinates/force match.
- `testLoadPreferredDrawingReconstructsFromJSONWhenStale`: builds a `StrokeBundle` with `pkdrawingStale = true` and invalid/old `pkdrawing` bytes; asserts `loadPreferredDrawing` returns strokes from `bundle.document` instead of the stale binary cache.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter PencilKitBridgeTests`
Expected: FAIL.

- [ ] **Step 3: Implement `PencilKitBridge.swift`**

Map all 7 `PKInk.InkType` cases cleanly to `StrokeTool` (available on both iPadOS 18+ and macOS 15+ since PencilKit's data model ships on both platforms).

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path apple/DephxNotesShared --filter PencilKitBridgeTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/
git commit -m "feat(handwriting): add lossless PKDrawing <-> StrokeDocument bridge and stale cache recovery"
```

---

### Task 2: Paper Background Renderer & Apple Notes-Style Lines & Grids Picker

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/PaperMetrics.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/PaperBackgroundRenderer.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/LinesAndGridsPickerView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/PaperMetricsTests.swift`

**Interfaces:**
- Consumes: `PaperStyle`, `PaperDensity`, `PaperConfig`.
- Produces:
  - `PaperMetrics.lineSpacing(style: PaperStyle, density: PaperDensity) -> Double` (Lines: narrow 24pt, medium 32pt, wide 44pt; Grid: small 20pt, medium 28pt, large 40pt; Dotted: narrow 20pt, medium 28pt, wide 40pt)
  - `PaperBackgroundRenderer.draw(paper: PaperConfig, in rect: CGRect, context: CGContext, isDarkMode: Bool)`
  - `LinesAndGridsPickerView(selection: Binding<PaperConfig>, onSetDefault: (PaperConfig) -> Void)`

- [ ] **Step 1: Write failing tests for paper spacing presets and default preference persistence**

In `PaperMetricsTests.swift`:
- `testSpacingPresetsMatchMonotonicDensities`: asserts narrow < medium < wide for `.lined`, `.grid`, and `.dotted`, and `.blank` returns `0`.
- `testRendererProducesNonEmptyBitmapForLinedGridAndDotted`: renders into an offscreen `CGContext` and verifies non-uniform pixels for lined/grid/dotted vs uniform background for blank.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter PaperMetricsTests`
Expected: FAIL.

- [ ] **Step 3: Implement `PaperMetrics.swift`, `PaperBackgroundRenderer.swift`, and `LinesAndGridsPickerView.swift`**

Style the picker like Apple Notes' visual tile selector (Blank, 3 Line densities, 3 Grid densities, Dotted) so the user sees the pattern immediately without guessing.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --package-path apple/DephxNotesShared --filter PaperMetricsTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/
git commit -m "feat(handwriting): add CoreGraphics paper renderer and Apple Notes Lines & Grids picker"
```

---

### Task 3: iPadOS Single-`PKCanvasView` Canvas, `PKToolPicker`, Dynamic Growth & Pasted Text Boxes

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenDraftController.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenHeaderView.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/CanvasTextBoxView.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenNoteView.swift`
- Create: `apple/DephxNotes-iPadOS/Canvas/IPadPencilCanvasView.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/MainShellView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/HandwrittenCanvasLogicTests.swift`

**Interfaces:**
- Consumes: `CoreClient`, `PencilKitBridge`, `PaperBackgroundRenderer`, `LinesAndGridsPickerView`, `ConflictBannerView`.
- Produces:
  - `CanvasGrowthCalculator.nextContentHeight(currentHeight: CGFloat, lowestContentY: CGFloat, viewportHeight: CGFloat) -> CGFloat` (pure helper: ensures at least `viewportHeight` buffer below `lowestContentY`, minimum `2 * viewportHeight`, never shrinks below current content)
  - `HandwrittenDraftController` (handles `pasteText(_:at:)`, `updateTextBox(_:)`, `deleteTextBox(id:)`, `updatePaper(_:)`, `addLink(_:)`, `removeLink(_:)`, debounced ~1.5s background save + conflict handling)
  - `IPadPencilCanvasView` (single `PKCanvasView`, `PKToolPicker` attached and `becomeFirstResponder()` on appear, `drawingPolicy = .pencilOnly` default with optional finger-draw toggle, Apple Pencil double-tap & squeeze handled natively by `PKToolPicker`, canvas-space text box overlay container synced to `contentOffset` and `zoomScale`)

- [ ] **Step 1: Write failing tests for post-stroke vertical growth and pasted text box placement/persistence**

In `HandwrittenCanvasLogicTests.swift`:
- `testGrowthCalculatorExpandsOnlyWhenApproachingBottomBuffer`: verifies `lowestContentY = 1700`, `currentHeight = 2048`, `viewportHeight = 900` expands to `>= 2600`, while `lowestContentY = 400` keeps `2048` unchanged.
- `testPasteTextAddsBoxAndPersistsIntoCompanionMarkdown`: calls `pasteText("Important quote [[API Spec]]", at: CGPoint(x: 120, y: 300))`, flushes save, reloads via `CoreClient`, and verifies both `strokes.json` text box and `<!-- dephx:pasted-text -->` + backlink indexing.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter HandwrittenCanvasLogicTests`
Expected: FAIL.

- [ ] **Step 3: Implement `HandwrittenDraftController`, header, text boxes, `HandwrittenNoteView`, and `IPadPencilCanvasView`**

In `IPadPencilCanvasView`, never modify `contentSize` while a stroke is actively drawing; update `contentSize.height` only in `canvasViewDrawingDidChange` while explicitly preserving `contentOffset`. Support pasting via toolbar Paste button, `Cmd+V`, and long-press menu on canvas.

- [ ] **Step 4: Run tests and verify iPadOS target builds**

Run: `swift test --package-path apple/DephxNotesShared --filter HandwrittenCanvasLogicTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/ apple/DephxNotes-iPadOS/
git commit -m "feat(ipad): add single-PKCanvasView handwritten editor with PKToolPicker, dynamic growth, and text boxes"
```

---

### Task 4: Native macOS Crisp Read-Only Ink Canvas

**Files:**
- Create: `apple/DephxNotes-macOS/Canvas/MacInkCanvasView.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenNoteView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/StrokeCGPathTests.swift`

**Interfaces:**
- Consumes: `StrokeDocument`, `PaperBackgroundRenderer`, `CanvasTextBoxView`, `HandwrittenDraftController`.
- Produces:
  - `StrokeVectorRenderer.draw(strokes: [StrokeData], in context: CGContext, forceHighContrastDarkInk: Bool)` (shared CoreGraphics vector stroke renderer usable by macOS ink canvas, Vision OCR rasterizer, thumbnails, and vector PDF exporter!)
  - `MacInkCanvasView` (native macOS `NSScrollView` / SwiftUI zoomable canvas rendering paper + `StrokeVectorRenderer` + interactive `CanvasTextBoxView` overlays; read-only ink with calm subtle status note if user attempts to draw on Mac, while title/links/tags/pasted text/Copy as Text/export remain 100% editable)

- [ ] **Step 1: Write failing tests for `StrokeVectorRenderer` (normal vs forced high-contrast Dark Mode OCR rendering)**

In `StrokeCGPathTests.swift`:
- `testVectorRendererDrawsVisiblePixelsForWhiteStrokeWhenHighContrastEnabled`: draws a pure white stroke `[1, 1, 1, 1]` onto a white offscreen bitmap with `forceHighContrastDarkInk = true`, asserts dark pixels are present (proving Dark Mode OCR contrast protection works).

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter StrokeCGPathTests`
Expected: FAIL.

- [ ] **Step 3: Implement `StrokeVectorRenderer` and `MacInkCanvasView.swift`**

Reuse `StrokeVectorRenderer` across macOS display, OCR rasterization (Task 5), thumbnails (Task 5), and PDF export (Task 6) so there is a single rendering source of truth.

- [ ] **Step 4: Run tests and verify native macOS target builds**

Run: `swift test --package-path apple/DephxNotesShared --filter StrokeCGPathTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/ apple/DephxNotes-macOS/
git commit -m "feat(macos): add shared CoreGraphics stroke renderer and native macOS ink viewer"
```

---

### Task 5: On-Device Vision OCR, Partial/Full Copy as Text, Background Indexing & Gallery Thumbnails

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Services/VisionOCRService.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/SelectAreaOverlayView.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenDraftController.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenNoteView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/VisionOCRServiceTests.swift`

**Interfaces:**
- Consumes: `StrokeVectorRenderer`, `PaperBackgroundRenderer`, `ThumbnailCache`, `CoreClient`, Vision (`VNRecognizeTextRequest`).
- Produces:
  - `actor VisionOCRService`:
    - `recognizeText(in doc: StrokeDocument, region: CGRect?) async throws -> String` (crops region or full content bounds at 2.5x scale on white background using `forceHighContrastDarkInk = true`, runs `VNRecognizeTextRequest` with `.accurate` + language correction, merges intersecting `doc.textBoxes` sorted top-to-bottom by Y coordinate)
    - `mergeRecognizedLines(_ lines: [(y: Double, text: String)], with textBoxes: [TextBoxData], in region: CGRect?) -> String`
  - `SelectAreaOverlayView(onSelectCanvasRect: (CGRect) -> Void, onCancel: () -> Void)`
  - Background debounced (~2s after last stroke / on note switch) OCR + Gallery PNG thumbnail (`ThumbnailCache.saveThumbnail`) pipeline inside `HandwrittenDraftController`.

- [ ] **Step 1: Write failing tests for reading-order text merge and Vision OCR on rasterized text image**

In `VisionOCRServiceTests.swift`:
- `testMergeReadingOrderInterleavesOCRAndTextBoxesByYPosition`: passes OCR lines at y=100 and y=400 plus a text box at y=220; asserts combined output order is `[y=100, y=220, y=400]` and out-of-region boxes are excluded when `region` is supplied.
- `testVisionOCRRecognizesRenderedHighContrastImage`: renders crisp text `"Dephx Notes Test"` into a `CGImage`, runs `VisionOCRService` recognition helper, and asserts output contains `"Dephx"` and `"Notes"`.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter VisionOCRServiceTests`
Expected: FAIL.

- [ ] **Step 3: Implement `VisionOCRService.swift`, `SelectAreaOverlayView.swift`, and wire into `HandwrittenDraftController` & `HandwrittenNoteView`**

Wire toolbar actions:
- **Select Area -> Copy as Text** (activates `SelectAreaOverlayView`, copies recognized text to clipboard, shows brief confirmation toast with copied preview or "No text found in selected area").
- **Copy All as Text** (full canvas + text boxes -> clipboard).
- **Copy All as Image** (renders crisp PNG -> clipboard).
Ensure debounced background OCR updates `.md` companion `<!-- dephx:recognized-text -->` and FTS5 index, and updates `ThumbnailCache` PNG for the Gallery Grid.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --package-path apple/DephxNotesShared --filter VisionOCRServiceTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/
git commit -m "feat(ocr): add Vision OCR Copy-as-Text, area selection, background search indexing, and gallery thumbnails"
```

---

### Task 6: Single-Note & Folder Export (Ink-Gap Vector PDF, Markdown PDF, SVG, Zip) & End-to-End Verification

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Export/HandwrittenPDFExporter.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Export/MarkdownPDFExporter.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Export/ExportSheetView.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/MainShellView.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/Handwriting/HandwrittenNoteView.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownEditorView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/PDFExportTests.swift`

**Interfaces:**
- Consumes: `CoreClient.computePdfPageBreaks(...)`, `CoreClient.exportNoteMarkdown(...)`, `CoreClient.exportNoteSvg(...)`, `CoreClient.exportFolderToDirectory(...)`, `CoreClient.exportFolderToZip(...)`, `PaperBackgroundRenderer`, `StrokeVectorRenderer`.
- Produces:
  - `HandwrittenPDFExporter.exportPDF(doc: StrokeDocument, slices: [PageSlice], to destURL: URL) throws` (creates multi-page vector PDF via `CGContext(destURL, mediaBox: ...)` rendering paper lines/grids, vector strokes, and text boxes per `PageSlice`)
  - `MarkdownPDFExporter.exportPDF(markdown: String, title: String, vaultRoot: URL, to destURL: URL) async throws`
  - `ExportSheetView` (one-tap export per note or per folder: PDF, Markdown, SVG, PNG; routes through `ShareLink`/`UIActivityViewController` on iPadOS and `NSSavePanel` on macOS)

- [ ] **Step 1: Write failing tests for multi-page vector PDF generation on handwritten & Markdown notes**

In `PDFExportTests.swift`:
- `testHandwrittenPDFExporterProducesExactSlicePageCount`: creates a tall `StrokeDocument` spanning 3 `PageSlice`s, exports PDF to a temp URL, opens it with `PDFDocument(url:)`, and asserts `pageCount == 3` with non-empty page bounds.
- `testMarkdownPDFExporterProducesValidPDFWithTitle`: exports a Core Obsidian Markdown note with heading, table, and checklist, opens with `PDFDocument(url:)`, and asserts `pageCount >= 1` and extracted PDF text contains the heading text.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter PDFExportTests`
Expected: FAIL.

- [ ] **Step 3: Implement `HandwrittenPDFExporter.swift`, `MarkdownPDFExporter.swift`, and `ExportSheetView.swift`**

For folder PDF export, iterate notes in the folder via `CoreClient.listNotesInFolder(recursive: true)`, export each note as its own `.pdf` preserving subfolder paths, and bundle as a directory (macOS) or `.zip` archive (iPadOS Share Sheet).

- [ ] **Step 4: Run full Rust + Swift test suites and build both Apple schemes**

Run: `cargo test`
Expected: ALL Rust tests pass.
Run: `swift test --package-path apple/DephxNotesShared`
Expected: ALL Swift tests pass.
Run: `xcodebuild -project apple/DephxNotes.xcodeproj -scheme DephxNotes-macOS -configuration Debug build` and `xcodebuild -project apple/DephxNotes.xcodeproj -scheme DephxNotes-iPadOS -destination 'generic/platform=iOS Simulator' -configuration Debug build`.
Expected: Both schemes build cleanly with zero errors.

- [ ] **Step 5: Verify end-to-end on macOS & iPad Simulator (and record physical iPad verification checklist)**

Launch the macOS app and iPad simulator against a test vault containing existing plain Obsidian `.md` files plus newly created handwritten and Markdown notes; verify:
- First-run welcome screen -> Open Existing Folder -> untouched `.md` files stay unmodified on disk.
- Folder Gallery Grid shows visual thumbnails for handwritten notes and snippet cards for Markdown notes, and toggles cleanly to List View.
- Bidirectional `[[wikilinks]]`, Backlinks panel, `Cmd+K` search (including recognized handwriting), Lines & Grids picker, Paste Text, Select Area -> Copy as Text, and PDF/Markdown/Zip export all work end to end.
- Explicitly note physical-iPad-only checks remaining for the user's real iPad + Apple Pencil: 240Hz writing smoothness, palm rejection, Apple Pencil double-tap erase, Apple Pencil Pro squeeze, and free Personal Team 7-day sideload install.

- [ ] **Step 6: Commit**

```bash
git add apple/DephxNotesShared/ apple/DephxNotes-iPadOS/ apple/DephxNotes-macOS/
git commit -m "feat(export): add ink-gap vector PDF, markdown PDF, folder export sheet, and end-to-end verification"
```
