---
paths:
  - "crates/**"
  - "apple/**"
  - "scripts/**"
---

# Architecture and SDK Rules

> **v1 note:** v1 is pure Swift and iPad-only (spec section 0). Sections 1 and the macOS bullet in section 4 apply from v2, when `dephx-core` and the Mac app are built. The vault format rules apply now; `docs/vault-format.md` is the authoritative contract and wins over any older detail below.

## 1. Rust Core (`crates/dephx-core`) Portability
- `dephx-core` must compile cleanly on `aarch64-apple-ios`, `aarch64-apple-darwin`, `x86_64-pc-windows-msvc`, `x86_64-unknown-linux-gnu`, and `aarch64-linux-android`.
- Zero Apple frameworks, zero UI dependencies, zero hardcoded path separators (always normalize vault-relative paths to forward slashes `/` internally).
- Keep the UniFFI boundary narrow and typed: pass plain structs/enums/errors (`DephxError`), never opaque JSON blobs where a typed record belongs (exception: raw file contents or explicit JSON export APIs).

## 2. Vault vs Local Cache Separation (Hard Boundary)
- **Inside the synced vault folder (user-owned, plain files only):**
  - User folders & subfolders containing only `.md` files (plus any user-added attachments/images).
  - `<vault>/.dephx/notes/<note-uuid>/strokes.json` (canonical portable ink + text boxes + paper settings, `schema_version: 1`).
  - `<vault>/.dephx/notes/<note-uuid>/drawing.pkdrawing` (lossless Apple PencilKit binary cache).
  - `<vault>/.dephx/notes/<note-uuid>/drawing.meta.json` (`{"pkdrawing_sha256": "<hex>", "strokes_sha256": "<hex>"}`).
  - `<vault>/.dephx/notes/<note-uuid>/preview.svg` (vector snapshot referenced by the companion `.md`).
- **NEVER put SQLite databases, `.wal`/`.shm` files, or thumbnail caches inside the vault folder.**
  - Store the SQLite FTS5 + link graph index at `<OS-cache-dir>/dephx-notes/<vault-path-sha256>/index.sqlite`.
  - Store Gallery Grid thumbnails at `<OS-cache-dir>/dephx-notes/<vault-path-sha256>/thumbs/<note-uuid>.png`.
  - Both caches must be safely deletable and deterministically rebuildable from the vault folder at any time.

## 3. Non-Destructive Obsidian File Ownership
- Scanning a vault must be strictly read-only. Never inject `id:` or `type:` frontmatter into untouched `.md` files.
- Plain `.md` files without an `id:` frontmatter field use their normalized vault-relative path as their stable fallback ID until edited/assigned.
- When saving edits to a Markdown note with existing YAML frontmatter, preserve all unknown keys (`aliases`, Dataview properties, custom keys) and formatting order as faithfully as possible.
- When updating a handwritten note's companion `.md`, surgically replace only managed frontmatter fields (`id`, `type`, `paper`, `links`, `tags`, `updated`) and the contents between:
  - `<!-- dephx:pasted-text:start -->` ... `<!-- dephx:pasted-text:end -->`
  - `<!-- dephx:recognized-text:start -->` ... `<!-- dephx:recognized-text:end -->`
  Preserve any extra Markdown written outside those markers by external editors (like Obsidian), and ingest external `tags`/`links` YAML changes on reload.
- Every file write in `dephx-core` and Swift must write to a temporary file in the same directory and atomically rename into place.

## 4. Verified Apple SDK Rules (iPadOS 18+ & macOS 15+)
- **iPadOS handwritten canvas:** Exactly ONE `PKCanvasView` per handwritten note, never nested inside another `UIScrollView`. `PKCanvasView` owns vertical scrolling, zooming, paper grid background rendering, and canvas-space text box overlays.
- **Dynamic vertical growth:** Expand `PKCanvasView.contentSize.height` only in `canvasViewDrawingDidChange` (after stroke completion), never mid-stroke, keeping a generous bottom buffer (at least 1x viewport height below lowest stroke) so scroll position never jumps under the hand.
- **PencilKit tools:** Wire native `PKToolPicker` so all Apple PencilKit ink types (`pen`, `monoline`, `fountain_pen`, `watercolor`, `pencil`, `marker`, `crayon`), object/pixel eraser, Apple Pencil double-tap, Apple Pencil Pro squeeze, and native lasso move/cut/copy/delete work out of the box.
- **Canonical stroke sync:** On save, serialize `PKDrawing` strokes into `strokes.json` (preserving tool, RGBA color, base width, and `[x, y, force, altitude, azimuth, width, time_offset_sec]` points) on a background queue, compute `strokes_sha256`, write `drawing.pkdrawing` + `drawing.meta.json`, and let `dephx-core` regenerate `preview.svg`. On open, load `drawing.pkdrawing` directly only if `drawing.meta.json` matches both `strokes.json`'s and the `.pkdrawing`'s SHA-256; otherwise reconstruct `PKDrawing` from `strokes.json`.
- **Vision OCR (`VNRecognizeTextRequest`):** Always run on a background queue with `.accurate` recognition level and language correction enabled. Never block the main thread. For partial Copy as Text, use a dedicated toolbar **Select Area -> Copy as Text** marquee overlay that crops the selected canvas region at 2x-3x scale on a solid neutral background before running Vision OCR, merging intersecting text boxes in top-to-bottom reading order.
- **macOS target:** Native AppKit/SwiftUI (`MACOSX_DEPLOYMENT_TARGET = 15.0`). Never enable Mac Catalyst. Render handwritten ink strokes cleanly with CoreGraphics / SwiftUI Canvas from `strokes.json` (read-only ink in v1) with full editing of titles, links, tags, pasted text boxes, Copy as Text, Markdown notes, and export.
