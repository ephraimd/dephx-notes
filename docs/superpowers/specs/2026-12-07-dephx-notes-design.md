# Dephx Notes - Design Specification

**Date:** 2026-12-07
**Status:** Approved. Full vision below; v1 is scoped down by the update directly beneath.
**Project Size:** Full project

---

## 0. v1 Scope Update (2026-12-07, approved by user)

v1 is **handwriting-first, iPad-only, pure Swift**. The goal is the fastest path to an app that writes beautifully on the user's iPad, without giving up the open file format that future versions (Mac, Android, Windows, Linux) depend on.

**In v1:**
- iPadOS 18+ app (Swift, SwiftUI, UIKit, PencilKit, Vision). No Mac target yet.
- Vault: a user-chosen folder (iCloud Drive via the Files picker) or "On My iPad" (the app's Documents folder, visible in the Files app).
- Folders and subfolders: create, rename, move, delete (to a recoverable vault trash at `.dephx/trash/`, with the exact count of notes and other files shown first).
- Apple Notes-style folder Grid (gallery thumbnails, default) and List view, sorted by last modified.
- Handwritten notes: plain-text title, one continuous `PKCanvasView` sheet, full `PKToolPicker` (all ink types, object/pixel eraser, Apple Pencil double-tap, Pencil Pro squeeze, lasso move/copy/delete, undo/redo), Lines & Grids picker per note plus a default in Settings, pinch zoom.
- Paste normal text onto the page as movable, resizable, editable text boxes.
- Copy as Text: Select Area and Copy All, using on-device Vision OCR, merged with text boxes in reading order. Copy All as Image.
- Search across note titles and recognized handwriting (in-memory, built from the companion `.md` files).
- Export per note: PDF (page breaks placed in gaps between lines of writing), PNG, SVG, via the share sheet.
- The full on-disk vault format from Section 6, including the reopening layer (`strokes.json` canonical, `drawing.pkdrawing` hash-validated cache, `preview.svg`, companion `.md`), plus a short `.dephx/README.md` written into each vault describing the format.

**Deferred to v2+:** Markdown notes and editor, `[[wikilinks]]`, backlinks, tags, full-text index, macOS app, folder export, the Rust `dephx-core` (the v1 Swift format code is small and gets ported to Rust when Android work starts; the file format is the contract, not the code).

**Plain `.md` files in an existing Obsidian vault:** v1 never reads into, modifies, or shows them as notes. They count as "other files" when a folder is deleted, and move to the vault trash with it rather than being destroyed.

**Format refinements made during v1 planning (supersede Section 6 where they differ):**
- Point tuple is extended, keeping the original first seven fields: `[x, y, force, altitude, azimuth, width, time_offset_sec, height, opacity]`.
- Each stroke also stores `ink_identifier` (Apple's raw ink id, so unknown future Apple inks round-trip), `transform` (`[a, b, c, d, tx, ty]`, set by lasso moves), and `random_seed` (keeps pencil and crayon texture identical on reopen).
- Pixel-eraser partial strokes are written to `strokes.json` as separate visible sub-strokes. The Apple `.pkdrawing` cache keeps the exact original.
- Ink colors are stored as light-appearance sRGB; PencilKit adapts them in Dark Mode.

## 1. Intent and Why

Dephx Notes is a personal, zero-subscription note-taking application that unites two experiences that rarely work well together:

1. **Obsidian's structure, ownership, and export simplicity:** folders and subfolders, plain-text note titles, rich Markdown, bidirectional `[[wikilinks]]` and backlinks, and plain files on disk that can be backed up or exported without extra software.
2. **Apple Notes-grade handwriting on iPad:** Apple Pencil writing that feels genuinely like real paper with maximum smoothness and minimal latency, saved natively as handwriting, where typed/copied normal text can be pasted directly onto the handwritten page, and part or all of the handwriting can be selected and copied out as text or ink.

Existing Obsidian handwriting plugins on iPad (such as Excalidraw or Ink) run inside a web view and suffer from touch-pipeline lag, unreliable palm rejection, missing Apple Pencil hardware gestures, and no native on-device handwriting-to-text workflow. Building a native Apple Pencil surface backed by an open, local-first vault and portable core solves all of those directly - and establishes the exact same native-ink + shared-core pattern for Android tablets later.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals (v1)
- **Native iPadOS + macOS app** built with Swift, SwiftUI, and PencilKit, installable and usable on a **free Apple ID (\$0)** with zero paid subscriptions or paid third-party APIs.
- **Obsidian-style vault organization with Apple Notes Gallery view:** nested folders and subfolders, an Apple Notes-style **Grid (Gallery) preview** when opening any folder (visual thumbnail cards of each handwritten or Markdown note, with a toggle to List view), plain-text titles for every note, Core Obsidian Markdown notes, `[[wikilinks]]` connecting Markdown and handwritten notes seamlessly, a Backlinks panel, and `#tags`.
- **Apple Notes-grade handwritten notes on iPadOS:**
  - Single continuous vertical paper sheet per handwritten note with an Apple Notes-style **Lines & Grids** picker per note (None/Blank, Narrow/Medium/Wide Lines, Small/Medium/Large Grid, plus Dotted) that grows smoothly downward as you write.
  - Immediate writing on Apple Pencil contact using native `PKCanvasView` (240Hz coalesced touches, predicted touches, palm rejection) and full native `PKToolPicker`: all PencilKit stroke types (pen, monoline, fountain pen, watercolor, pencil, marker, crayon), stroke weight/color/opacity, object & pixel eraser, Apple Pencil double-tap to erase/switch tools, Apple Pencil Pro squeeze, and native lasso tool to select and move strokes freely.
  - Paste normal text directly onto the handwritten canvas as movable, editable, selectable text boxes.
  - Select part of handwriting or Select All and **Copy as Text** via free on-device Apple Vision OCR (`VNRecognizeTextRequest`), plus native PencilKit lasso for moving, deleting, and copying ink.
  - Unified search across both Markdown content and recognized handwriting text.
- **Native macOS companion experience (zero 7-day expiry on Mac):**
  - Full editing for Markdown notes, folders, titles, links, tags, pasted text boxes on handwritten notes, Copy as Text, unified search, and export.
  - Crisp, hardware-accelerated read-only viewing of handwritten ink strokes in v1 (since Apple Pencil writing happens on iPad and native AppKit macOS does not include `PKCanvasView`).
- **Effortless, zero-software export:** every note lives in plain folders on disk (Markdown `.md` files plus open vector ink `strokes.json` and `.svg` previews), plus one-tap Export to PDF (both handwritten notes with ink-gap pagination and formatted Markdown notes), Markdown, or SVG/PNG.
- **Future OS portability:** core vault, link graph, search, and stroke/export logic live in a portable Rust library (`dephx-core`) so future Windows/Linux desktop shells (e.g. Tauri) and Android tablet apps (Kotlin + Jetpack Ink via UniFFI, using the same open `strokes.json` contract) compile and run against the exact same core and vault.
- **Free iPad <-> Mac sync:** vault stored in a user-selected folder inside **iCloud Drive** via the system Files picker (`UIDocumentPickerViewController` / `NSOpenPanel` + security-scoped bookmarks), requiring no backend server and no paid Apple iCloud container entitlement.

### Non-Goals (Deferred Past v1)
- Visual interactive Graph View (v2).
- Interactive mouse/trackpad drawing on macOS (v2).
- Windows/Linux desktop UI shells and Android tablet UI app (v2+, enabled by `dephx-core` and the open vault contract).
- Obsidian Markdown power-user extensions: LaTeX math (`$...$`), callouts (`> [!note]`), and `![[note embeds]]` (v2).
- Inline stacked Markdown + PencilKit blocks inside a single scrolling note (deliberately excluded from v1 to guarantee glitch-free writing).
- Importing and annotating external PDFs as canvas backgrounds (v2).
- Multi-user sync, accounts, cloud hosting, or App Store distribution.

### Anti-Goals (Failure Conditions)
- Any perceptible Apple Pencil lag, jagged curves, scroll-vs-draw gesture fights, or palm-rejection glitches.
- Proprietary binary lock-in where handwritten notes cannot be read, backed up, edited on another OS, or exported without the app.
- Mutating or corrupting existing Obsidian Markdown files or unknown YAML frontmatter keys.
- Any dependency on paid subscriptions, paid OCR APIs, or external conversion tools.
- Noisy chrome that crowds the writing surface or exposes internal plumbing terminology to the user.

---

## 3. Constraints

- **Budget:** \$0. No paid Apple Developer Program (\$99/yr), no paid OCR SDK (e.g., MyScript), no paid cloud storage/backend.
- **Free Apple ID Platform Limits (accepted):**
  - Sideloaded iPad apps signed with a free Personal Team expire every 7 days and require refreshing via Xcode or SideStore (user data in iCloud Drive / local folder is unaffected).
  - Locally signed native macOS AppKit/SwiftUI apps do **not** expire every 7 days (avoiding Mac Catalyst preserves this benefit).
  - No custom `NSUbiquitousContainers` / CloudKit entitlements; iCloud Drive access is granted strictly through user folder selection via system document pickers.
- **Target OS Versions (v1, builder-verified call):** iPadOS 18+ and macOS 15+ (Path 1 uses `PKCanvasView` + Vision `VNRecognizeTextRequest`, removing any hard iPadOS 26 floor while staying on modern SwiftUI/Swift 6 APIs; compiles cleanly with the installed Xcode 26.1.1 SDKs).
- **Portability Rule:** `dephx-core` must compile cleanly on `aarch64-apple-ios`, `aarch64-apple-darwin`, `x86_64-pc-windows-msvc`, `x86_64-unknown-linux-gnu`, and `aarch64-linux-android` with zero Apple-specific dependencies.

---

## 4. Approaches Considered

### Approach A: Shared Rust Core (`dephx-core`) + Native SwiftUI / PencilKit App (Selected)
- **Shape:** Rust crate (`dephx-core`) exposed to Swift (and future Kotlin) via UniFFI, paired with a thin native SwiftUI app using `PKCanvasView` + Vision OCR on iPadOS and native AppKit/SwiftUI rendering on macOS.
- **Why selected:** Delivers maximum Apple Pencil performance on iPadOS, direct stroke access for canonical cross-OS editable `strokes.json`, zero Mac 7-day expiry, and a real compiled cross-platform core for future Windows/Linux (Tauri) and Android (Kotlin + Jetpack Ink) builds.
- **Tradeoff:** Two languages (Rust + Swift) and a UniFFI XCFramework build pipeline upfront; macOS ink is read-only in v1; partial Copy as Text uses a dedicated region-select OCR tool rather than hooking PencilKit's private lasso internals.

### Approach B: Pure Swift Core (`DephxCore`) + Native SwiftUI / PencilKit App (Rejected)
- **Shape:** Pure Swift package for vault/links/search/export imported directly by SwiftUI.
- **Tradeoff:** Simpler single-language v1 build, but weak cross-OS reuse when building Windows/Linux desktop GUIs or Android later.

### Approach C: Cross-Platform UI (Flutter or Tauri) + Native PencilKit Plugin (Rejected)
- **Shape:** Single cross-platform UI embedding a native `PKCanvasView` platform view on iPadOS.
- **Tradeoff:** Platform-view bridges for `PKCanvasView`, `PKToolPicker`, pasted text cards, and document pickers introduce focus, gesture, and keyboard glitches that directly threaten the paper-like writing goal.

### Canvas Sub-Approach Rejected: Apple `PaperKit` (`PaperMarkupViewController`)
- **Tradeoff:** Although `PaperKit` ships on both iPadOS 26 and macOS 26 with built-in text boxes and indexing, `PaperMarkup` serializes as an opaque binary blob with no public stroke access, breaking cross-OS editable handwriting for Android/Windows/Linux.

---

## 5. Architecture and System Boundaries

```
+-------------------------------------------------------------------+
|  Apple Native Shell (Swift + SwiftUI)                             |
|  iPadOS 18+ (UIKit/PencilKit) & macOS 15+ (AppKit/CoreGraphics)   |
|  - Vault folder picker + security-scoped bookmarks                |
|  - NavigationSplitView (Folder tree, Note editor, Backlinks)      |
|  - iPadOS Canvas: single PKCanvasView + text boxes + paper layer  |
|  - macOS Ink View: vector/CG stroke renderer + editable text boxes|
|  - On-device Vision OCR (VNRecognizeTextRequest, accurate level)  |
|  - Core Obsidian Markdown Editor + live highlighting + Preview    |
|  - Native PDF/Share export sheet (ink-gap & Markdown pagination)  |
+--------------------------------+----------------------------------+
                                 | UniFFI FFI Boundary (typed DTOs)
+--------------------------------v----------------------------------+
|  dephx-core (Pure Rust, zero UI/OS-framework dependencies)        |
|  - Vault scanner, folder/note CRUD, atomic file writes            |
|  - Format-preserving YAML frontmatter & surgical marker patcher   |
|  - Bidirectional [[wikilink]] graph, backlinks, rename refactor   |
|  - Unified FTS5 search index (stored in local OS cache dir)       |
|  - Canonical StrokeDocument JSON <-> SVG vector renderer          |
|  - Export helpers (ink-gap page break calculator, folder bundles) |
+-------------------------------------------------------------------+
```

### Key Architectural Invariants
1. **Single source of truth on disk:** The vault folder is always authoritative. The SQLite FTS5 search and link index lives in the **device-local cache directory** (e.g., `Library/Caches/dephx-notes/<vault-hash>/index.sqlite`), never inside the synced iCloud Drive folder, preventing SQLite sync corruption. It can be deleted and rebuilt deterministically from the vault at any time.
2. **Atomic saves:** Every file write writes to a sibling temporary file and atomically renames into place, avoiding half-written files during crashes or iCloud Drive sync.
3. **Single canvas per handwritten note (iPadOS):** Each handwritten note mounts exactly one `PKCanvasView` (no nested scroll views). Its scroll view manages panning/zooming, paper grid rendering, and canvas-space text box overlays in one shared coordinate system.
4. **Canonical portable ink + derived Apple cache:** `strokes.json` is the cross-OS canonical source of truth. On iPadOS, `drawing.pkdrawing` is stored alongside it as a hash-validated native PencilKit cache (`drawing.meta.json` stores the `strokes_sha256`). When opening a note on iPadOS: if the hash matches, load `drawing.pkdrawing` directly for instant, lossless PencilKit fidelity; if another OS modified `strokes.json`, reconstruct `PKDrawing` from `strokes.json` automatically.
5. **Non-destructive Obsidian compatibility (my call):**
   - Untouched `.md` files in an existing Obsidian vault are **never** modified on scan (no automatic injection of `id:` or `type:` frontmatter). Plain `.md` files without an `id:` use their normalized vault-relative path as their stable fallback identity until edited/assigned.
   - When Dephx edits a Markdown file that has existing YAML frontmatter, all unknown keys (such as `aliases`, Dataview properties, or custom fields) are preserved intact.
   - When Dephx updates a handwritten note's companion `.md` file, it surgically patches only managed frontmatter keys and the `<!-- dephx:pasted-text:... -->` / `<!-- dephx:recognized-text:... -->` marker sections, preserving any extra Markdown text a user adds externally in Obsidian and ingesting external `tags`/`links` YAML edits on reload.

---

## 6. On-Disk Vault Format (Cross-OS Contract)

The vault is a plain user-owned folder with no database files inside it:

```
MyVault/
├── Work/
│   ├── API Spec.md                     # Pure Markdown note
│   └── System Design Ideas.md          # Handwritten note companion Markdown
├── Personal/
│   └── Reading List.md
└── .dephx/
    └── notes/
        └── <note-uuid>/
            ├── strokes.json            # Canonical portable ink + text boxes + paper config
            ├── drawing.pkdrawing       # Apple PencilKit lossless cache (iPadOS)
            ├── drawing.meta.json       # { "strokes_sha256": "..." } for cache validation
            └── preview.svg             # Auto-generated vector snapshot for external viewers
```

### Why `.dephx/` lives only at the vault root
- Moving or renaming a handwritten note across folders only moves its `.md` file; its `id: <note-uuid>` frontmatter stays valid and `.dephx/notes/<uuid>/` never needs to move.
- User folders remain completely clean in Finder, Files, and Obsidian (only `.md` files).

### Pure Markdown Note (`API Spec.md`)
Standard Obsidian-compatible Markdown with optional YAML frontmatter:
```markdown
---
id: 6d9b3a72-1c4f-4a62-9f21-38c12e0a4412
type: markdown
tags: [work, backend]
created: 2026-12-07T09:00:00Z
updated: 2026-12-07T09:15:00Z
---

# API Spec

Related to [[System Design Ideas]].
```

### Handwritten Note Companion (`System Design Ideas.md`)
Human-readable, Obsidian-compatible, and searchable by external tools without extra software:
```markdown
---
id: 9f41e8c0-7a2b-4d19-8b33-112233445566
type: handwritten
paper: lined
links:
  - "[[API Spec]]"
tags: [work, architecture]
created: 2026-12-07T09:00:00Z
updated: 2026-12-07T09:20:00Z
---

# System Design Ideas

![Handwriting Preview](../.dephx/notes/9f41e8c0-7a2b-4d19-8b33-112233445566/preview.svg)

<!-- dephx:pasted-text:start -->
Pasted text blocks from the handwritten canvas appear here in reading order.
<!-- dephx:pasted-text:end -->

<!-- dephx:recognized-text:start -->
Auto-recognized handwriting text (generated on-device by Vision OCR) appears here for search and plain-text export.
<!-- dephx:recognized-text:end -->
```
*(Relative path depth to `.dephx/` is calculated from the note's folder depth by `dephx-core`.)*

### Portable Ink Schema (`strokes.json`, `schema_version: 1`)
```json
{
  "schema_version": 1,
  "note_id": "9f41e8c0-7a2b-4d19-8b33-112233445566",
  "paper": {
    "style": "lined",
    "density": "medium",
    "line_spacing_pt": 32.0,
    "canvas_width_pt": 1024.0,
    "canvas_height_pt": 2048.0
  },
  "strokes": [
    {
      "id": "s-1",
      "tool": "fountain_pen",
      "color_rgba": [0.1, 0.1, 0.12, 1.0],
      "base_width_pt": 2.5,
      "points": [
        [120.5, 240.0, 0.45, 1.12, 0.34, 2.4, 0.000]
      ]
    }
  ],
  "text_boxes": [
    {
      "id": "tb-1",
      "x": 140.0,
      "y": 520.0,
      "width": 420.0,
      "height": 88.0,
      "text": "Pasted paragraph or [[API Spec]] link",
      "font_size_pt": 16.0
    }
  ]
}
```
Supported `paper.style` values: `"blank"`, `"lined"`, `"grid"`, `"dotted"`. Supported `paper.density` values: `"narrow"` / `"small"`, `"medium"`, `"wide"` / `"large"` (with explicit `line_spacing_pt` so any OS renders identical spacing). Supported `stroke.tool` values map cleanly to PencilKit and future Android Jetpack Ink brushes: `"pen"`, `"monoline"`, `"fountain_pen"`, `"watercolor"`, `"pencil"`, `"marker"`, `"crayon"`. Point tuple order: `[x, y, force, altitude, azimuth, width, time_offset_sec]`.

---

## 7. Core Workflows and Feature Behavior

### 7.1 Handwritten Note Canvas (iPadOS & macOS)
- **Writing immediately (iPadOS):** Opening a handwritten note focuses the single `PKCanvasView` with Apple's native floating `PKToolPicker` ready (Apple Pencil draws directly; finger scrolls by default, with an optional toggle for finger drawing).
- **Full Apple Notes writing, erasing, moving, and stroke controls:**
  - **Stroke types:** Pen, Monoline, Fountain Pen, Watercolor, Pencil, Marker, and Crayon, with native thickness, opacity, and color picker.
  - **Erasing:** Object eraser (erases whole strokes) and pixel eraser, plus **Apple Pencil double-tap** (honoring the user's iPadOS Apple Pencil system setting to toggle eraser/last tool) and **Apple Pencil Pro squeeze**.
  - **Moving strokes:** Native PencilKit lasso tool to circle any handwritten section and drag it freely anywhere on the page (plus cut, copy, paste, duplicate, delete, and undo/redo).
- **Continuous vertical growth:** Canvas starts at a generous minimum height (e.g., 2x viewport height) and expands downward automatically whenever strokes approach the bottom buffer (triggered only after stroke end, never mid-stroke, so the scroll offset never jumps under the user's hand).
- **Lines & Grids picker (Apple Notes style):** Per-note visual picker right in the toolbar menu allowing instant switching between **None (Blank)**, **Lines** (Narrow, Medium, Wide), **Grid** (Small, Medium, Large), and **Dotted**, plus a default paper preference in Settings. Lines and grids render in canvas coordinate space so they zoom and scroll in lockstep with ink (adapting subtly to Light and Dark mode) and are included in export when enabled.
- **Pasting normal text onto paper:**
  - User can paste from clipboard (via toolbar Paste button, `Cmd+V`, or long-press on paper -> Paste Text).
  - Drops a clean, unobtrusive text card at the tap/viewport center with drag handle, resize handle, inline editing, standard text selection/copy, and clickable `[[wikilinks]]`.
  - Text cards participate in canvas scrolling/zooming and are saved in `strokes.json` + exported into `.svg`, PDF, and the `.md` companion.
- **Selecting and copying handwriting:**
  - **Ink manipulation:** PencilKit's native lasso tool selects, moves, cuts, copies, pastes, and deletes ink strokes directly on the canvas.
  - **Partial Copy as Text:** A dedicated **Select Area -> Copy as Text** toolbar toggle lets the user drag a selection rectangle/region over any portion of handwriting; the app rasterizes that region cleanly at high DPI against a neutral background, runs on-device Apple Vision (`VNRecognizeTextRequest`, `.accurate` recognition level), copies the recognized text (plus any text boxes intersecting the region, in reading order) to the clipboard, and shows a brief confirmation with the copied text preview.
  - **Select All:** Toolbar/menu action **Copy All as Text** (recognizes full canvas + pasted text boxes in top-to-bottom reading order) or **Copy All as Image**.
- **Background handwriting recognition:** Debounced ~2 seconds after the user stops writing (and on note switch/save), an off-main-thread task rasterizes changed vertical bands (or the full drawing) and runs `VNRecognizeTextRequest` to update the `<!-- dephx:recognized-text -->` block in the `.md` companion and refresh `dephx-core`'s local FTS5 search index. Writing remains locked at 120Hz with zero main-thread stalls.
- **macOS handwritten note behavior:** Native SwiftUI/AppKit canvas renders strokes crisply from `strokes.json` / `PKDrawing` with smooth scrolling and zooming; users can edit the plain-text title, `[[links]]`, `#tags`, and pasted text boxes, use **Select Area -> Copy as Text** or **Copy All as Text**, and export. Interactive mouse/trackpad drawing on macOS is deferred to v2.

### 7.2 Core Obsidian Markdown Editor
- **Supported Markdown syntax (v1):** Headings (`#`..`######`), bold/italic/strikethrough, ordered/unordered lists, interactive checkboxes (`- [ ]` / `- [x]`), inline code and fenced code blocks with syntax highlighting, GFM tables, blockquotes, links, local images/SVGs, `[[wikilinks]]`, and `#tags`.
- **Edit mode:** Clean native editor with plain-text title header, live Markdown syntax highlighting, and `[[wikilink]]` autocomplete popover as you type `[[`.
- **Preview mode:** Clean rendered preview (toggleable on narrow screens, optional side-by-side split on wide iPad/Mac screens) supporting interactive checkbox toggling and direct tap/click navigation on `[[Note Title]]` links (opening either Markdown or Handwritten notes, or offering to create a missing note).

### 7.3 Interlinking, Folders, Gallery Grid, and Search
- **Folders and subfolders:** Create, rename, move, and delete folders and subfolders in the sidebar.
- **Apple Notes-style Folder Grid (Gallery) View:** Selecting any folder opens an adaptive thumbnail grid by default (with a toolbar toggle to switch between **Grid View** and **List View**):
  - **Handwritten note cards** display a crisp visual thumbnail of the actual top of the handwritten page (rendered from local cached thumbnails in `Library/Caches/dephx-notes/<vault-hash>/thumbs/<note-uuid>.png` for instant 120fps scrolling, regenerated in the background on save), with the plain-text title, updated date, and subtle handwritten badge below.
  - **Markdown note cards** display a clean miniature formatted text preview snippet of the note body, with the plain-text title and updated date below.
  - Subfolders appear cleanly above or alongside notes so nested organization stays effortless to browse.
- **Links on handwritten notes:** Directly beneath the editable plain-text title sits a compact, single-row `Links & Tags` bar showing existing `[[links]]` as tappable chips plus a `+ Link` button (opens quick note picker). Any `[[wikilink]]` inside a pasted text box is also indexed automatically.
- **Backlinks panel:** Collapsible inspector showing all notes (Markdown or Handwritten) that link to the current note, with snippet previews.
- **Note rename safety:** Renaming a note updates `[[Old Title]]` references across the vault via `dephx-core` (leaving untouched notes unmodified and preserving unknown YAML keys).
- **Unified Search:** Single fast search bar (`Cmd+K` / sidebar search) searches titles, folder paths, Markdown body, pasted text, `#tags`, and recognized handwriting text, ranking title matches first.

### 7.4 Export
- **Passive export (always ready):** Every file in the vault folder is already standard `.md` + `.svg` + `.json`. Copying the vault folder exports everything with zero tools.
- **Active one-tap Export - Single Note (my call: supports both note types):**
  - **Handwritten note -> PDF:** Renders strokes + pasted text boxes at crisp vector resolution, using ink-gap detection from `dephx-core` (finding vertical bands with no strokes/text boxes near standard page heights) so lines of handwriting are never sliced in half across page breaks.
  - **Markdown note -> PDF:** Renders formatted Core Obsidian Markdown to paginated PDF using native print/PDF formatting.
  - **Markdown (.md):** Exports standalone `.md` (for handwritten notes, includes title, links, pasted text, recognized text, and optional bundled SVG/PNG).
  - **Image / SVG:** Exports clean vector `.svg` or high-DPI `.png`.
- **Active one-tap Export - Folder (my call: 1-file-per-note folder/zip):**
  - Exporting a folder produces a clean directory (or `.zip` archive on iPad Share Sheet) preserving subfolder hierarchy with individual exported files (`.pdf`, `.md`, or `.svg`) per note, matching Obsidian's one-file-per-note model.

---

## 8. UI Craft and UX Standards (Greenfield Contract)

Because this is a new repository with no prior UI contract, v1 establishes these baseline UI rules:
- **Paper and content first:** Maximize canvas/editor space above the fold. Use one compact native toolbar; no decorative eyebrow pills, no stacked banners, no gratuitous animations.
- **Native Apple idioms:** Standard `NavigationSplitView`, native `PKToolPicker` (iPadOS), system Light/Dark mode, Dynamic Type support for UI chrome and Markdown text, proper safe-area and floating-keyboard handling on iPadOS, and keyboard shortcuts on macOS/iPad hardware keyboards (`Cmd+N`, `Cmd+Shift+N`, `Cmd+K`, `Cmd+F`, `Cmd+V`, `Cmd+E`).
- **First-run and empty states:**
  - First launch (no vault connected): clear welcome screen with two choices - **Open Existing Folder** (e.g., iCloud Drive or existing Obsidian vault) or **Create New Vault Folder** - explaining plainly that notes are saved as regular files you own.
  - Empty folder: clear prompt with explicit primary actions (**New Handwritten Note**, **New Markdown Note**).
- **Plain-language copy and honest states:**
  - Never expose technical internals ("UniFFI", "FTS5", "VNRecognizeTextRequest", "security-scoped bookmark") in UI text.
  - Distinguish clearly between loading, empty, vault permission expired (show a direct **Reconnect Vault Folder** action without losing open unsaved drafts), and save failure (keep draft intact and offer Retry / Save Copy).
- **Autosave and conflict safety:**
  - Debounced atomic autosave (~1.5s after idle + on note switch + on app background).
  - If iCloud Drive updates a note externally while the user has unsaved edits in that same note, never overwrite active strokes silently; surface a non-blocking banner offering **Keep Mine**, **Load Updated**, or **Save Both (Duplicate)**.
- **Destructive actions proportional to blast radius:**
  - Deleting a note moves it to Trash (or prompts clearly with its title); deleting a non-empty folder states the exact count of notes inside before confirming.

---

## 9. Ownership of Decisions

### Fixed by User
- Platform priority: iPadOS + macOS first (free Apple ID, \$0), designed to compile/run on other desktop OSes (Windows/Linux) and Android tablets later.
- Architecture: Approach A (`dephx-core` Rust library via UniFFI + native SwiftUI/PencilKit Apple app).
- Note model: Option 2 (dedicated single-canvas handwritten notes + pure Markdown notes in one interlinked vault) with Apple Notes touches (smooth paper writing, paste normal text onto handwriting, select & copy handwriting as text).
- Handwriting engine: Path 1 (`PKCanvasView` on iPadOS + Apple Vision `VNRecognizeTextRequest` + canonical portable `strokes.json`, enabling maximum writing performance and the same open-stroke architecture on Android later).
- Paper layout & backgrounds: Continuous vertical scrolling paper (Apple Notes style) with Apple Notes-style Lines & Grids picker (None/Blank, Narrow/Medium/Wide Lines, Small/Medium/Large Grid, Dotted) and full `PKToolPicker` controls (all stroke types, eraser + Apple Pencil double-tap, lasso move).
- Folder browsing: Folders and subfolders with an Apple Notes-style visual Grid (Gallery) thumbnail view by default (plus List view toggle).
- Markdown v1 scope: Core Obsidian Markdown (headings, formatting, lists, interactive checkboxes, syntax-highlighted code blocks, tables, local images/SVG, `[[wikilinks]]`, `#tags`; LaTeX math, callouts, and `![[note embeds]]` deferred to v2).
- Vault sync and v1 scope: iCloud Drive folder via Files picker; folders/subfolders, `[[wikilinks]]`, backlinks, `#tags`, unified search, simple export; visual Graph View deferred to v2.

### My Calls (For User Check Before Approval)
1. **Minimum OS targets:** Set v1 deployment targets to **iPadOS 18+ and macOS 15+** (since Path 1 no longer depends on iPadOS 26 APIs, while staying on modern SwiftUI/Swift 6).
2. **Native macOS (not Mac Catalyst):** Build macOS as a native AppKit/SwiftUI target so your Mac build **never** hits the 7-day free-account expiry; ink strokes render crisply read-only in v1 while Markdown, titles, links, tags, pasted text boxes, Copy as Text, and export are fully editable.
3. **Non-destructive Obsidian vault ownership:** Never modify untouched `.md` files on scan, preserve unknown YAML frontmatter keys on edit, and surgically update only managed sections (`<!-- dephx:... -->` + managed YAML keys) on handwritten companion `.md` files so external edits in Obsidian are never clobbered.
4. **PDF & folder export scope:** Single-note PDF export works for both Handwritten notes (ink-gap pagination) and Markdown notes (formatted PDF); folder export outputs individual files/PDFs per note preserving subfolder structure (as a folder or `.zip` on iPad Share Sheet).
5. **Vault storage details:** `.dephx/notes/<uuid>/` lives once at the vault root; SQLite FTS5 search index lives only in the device-local cache directory (never synced in iCloud Drive); debounced ~1.5s atomic autosave with non-destructive conflict banner.

### Left to the Builder
- Specific Rust crates inside `dephx-core` (e.g., Markdown parser, SQLite/FTS5 wrapper, UniFFI proc-macro vs UDL setup, SVG serialization helpers).
- Markdown Preview rendering engine choice (native SwiftUI block renderer vs sandboxed local `WKWebView` HTML renderer) and Edit mode highlighting implementation (`TextKit 2` vs `NSTextView`/`UITextView`).
- Exact XCFramework / Cargo build script wiring for Xcode targets.
- Visual styling tokens (exact paper line tints, subtle toolbar iconography, spacing scale) within the UI Craft rules in Section 8.
- Unit, integration, and UI test organization.
