# Plan 1: `dephx-core` Rust Engine and UniFFI Bridge Implementation Plan

> **Status: Deferred to v2+.** v1 is pure Swift and iPad-only; see `2026-12-07-00-v1-handwriting-ipad.md`. Do not execute this plan until v2 starts, and reconcile it with `docs/vault-format.md` first.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `dephx-core`, the portable Rust library that owns the Dephx Notes on-disk vault contract, non-destructive Markdown/YAML patching, `[[wikilink]]` graph, local-cache SQLite FTS5 search, canonical `strokes.json` <-> SVG rendering, ink-gap PDF pagination hints, folder export bundles, and Swift UniFFI XCFramework bindings.

**Architecture:** `dephx-core` is a pure Rust workspace crate with zero Apple or UI dependencies, compiling cleanly across iOS, macOS, Windows, Linux, and Android. The vault folder on disk is always the single source of truth; `.dephx/notes/<uuid>/` lives once at the vault root, while the SQLite FTS5 index lives strictly in the caller-supplied device-local OS cache directory. All external callers (iPadOS/macOS Swift via UniFFI today, Android Kotlin / Windows-Linux Tauri later) talk through a single typed `DephxEngine` facade.

**Tech Stack:** Rust (edition 2021), `uniffi` (proc-macros), `serde` / `serde_json`, `rusqlite` (bundled SQLite with FTS5), `sha2`, `uuid`, `chrono`, `zip`, `thiserror`, `tempfile` (dev).

**Spec:** `docs/superpowers/specs/2026-12-07-dephx-notes-design.md`

## Global Constraints

- Budget is \$0: only open-source crates with zero paid APIs or external services.
- `dephx-core` must compile cleanly on `aarch64-apple-ios`, `aarch64-apple-darwin`, `x86_64-pc-windows-msvc`, `x86_64-unknown-linux-gnu`, and `aarch64-linux-android` with zero Apple-specific dependencies.
- Vault-relative paths are normalized to forward slashes (`/`) internally across all platforms.
- All file writes must be atomic (write to sibling temp file, fsync, atomic rename into place).
- SQLite index files must NEVER be created inside the vault directory; they live strictly in `cache_dir`.
- Untouched `.md` files must NEVER be mutated on scan; unknown YAML keys and user prose outside `<!-- dephx:... -->` markers must be preserved on edit.
- No em-dashes (U+2014) or en-dashes (U+2013) in docs, comments, or generated text.

## Review Focus

1. **Untouched Obsidian `.md` files & custom YAML keys:** Scanning a vault with plain frontmatter-less `.md` files and notes containing custom keys (`aliases`, `cssclasses`, Dataview properties) must not modify disk timestamps or contents, and editing a note must preserve unknown YAML keys verbatim (pinned in Task 2 & Task 3).
2. **External edits to handwritten companion `.md` files:** User Markdown added outside `<!-- dephx:pasted-text:... -->` and `<!-- dephx:recognized-text:... -->` must survive subsequent stroke/OCR saves, and external YAML `tags`/`links` edits must be ingested on reload (pinned in Task 2 & Task 3).
3. **Cross-OS `strokes.json` edit detection:** Modifying `strokes.json` without updating `drawing.meta.json` must cause `load_stroke_bundle` to report `pkdrawing_stale = true` so Apple clients reconstruct `PKDrawing` from canonical JSON (pinned in Task 4).
4. **Ink-gap pagination degenerate strokes:** A single giant vertical stroke taller than a full page height must not cause an infinite loop or drop strokes; pagination must prefer stroke-free gaps within the lookback band and cleanly force a break only when no gap exists (pinned in Task 4).
5. **Wikilink rename safety & path traversal:** Renaming a note must update `[[Old Title]]`, `[[Folder/Old Title]]`, and `[[Old Title|Alias]]` without rewriting fenced code blocks or partial word matches, and vault CRUD must reject `../` path traversal or invalid path segments (pinned in Task 3).

---

## File Structure

- `Cargo.toml` - Rust workspace manifest.
- `crates/dephx-core/Cargo.toml` - Crate manifest (`staticlib`, `cdylib`, `rlib`) + `uniffi-bindgen` binary.
- `crates/dephx-core/src/error.rs` - Typed `DephxError` enum (UniFFI-exported).
- `crates/dephx-core/src/models.rs` - Canonical DTOs (`NoteKind`, `PaperStyle`, `PaperDensity`, `PaperConfig`, `StrokeTool`, `StrokeData`, `TextBoxData`, `StrokeDocument`, `NoteSummary`, `NoteDetail`, `FolderNode`, `SearchHit`, `BacklinkHit`, `SaveConflict`).
- `crates/dephx-core/src/fs_atomic.rs` - Atomic file writes, SHA-256 helper, safe vault-relative path validation/normalization.
- `crates/dephx-core/src/markdown.rs` - Format-preserving YAML frontmatter reader/patcher, `[[wikilink]]` & `#tag` extractor, surgical `<!-- dephx:... -->` marker updater, relative `.dephx/` path calculator.
- `crates/dephx-core/src/vault.rs` - Vault scanner, folder/note CRUD, optimistic concurrency check (`expected_mtime_ms`), rename link refactorer.
- `crates/dephx-core/src/strokes.rs` - Canonical `strokes.json` read/write (`schema_version: 1`), `drawing.meta.json` hash validation, stale cache detection.
- `crates/dephx-core/src/svg.rs` - Pure Rust vector SVG generator (paper lines/grids/dots + variable-width ink strokes + text boxes).
- `crates/dephx-core/src/pagination.rs` - Ink-gap-aware vertical PDF page break calculator.
- `crates/dephx-core/src/index.rs` - Device-local SQLite FTS5 search index + backlink graph table.
- `crates/dephx-core/src/export.rs` - Single-note & folder export (standalone `.md`, `.svg`, directory or `.zip` bundle preserving subfolders).
- `crates/dephx-core/src/ffi.rs` - UniFFI-exported `DephxEngine` thread-safe facade.
- `crates/dephx-core/src/lib.rs` - Module exports and `uniffi::setup_scaffolding!()`.
- `crates/dephx-core/src/bin/uniffi-bindgen.rs` - CLI helper for generating Swift/Kotlin bindings.
- `scripts/build-xcframework.sh` - Cross-compiles `dephx-core` for iOS device, iOS simulator, and macOS arm64, generates Swift bindings, and packages `apple/Frameworks/DephxCoreFFI.xcframework`.

---

### Task 1: Rust Workspace, Domain Types, Error Contract & Atomic File I/O

**Files:**
- Create: `Cargo.toml`
- Create: `crates/dephx-core/Cargo.toml`
- Create: `crates/dephx-core/src/lib.rs`
- Create: `crates/dephx-core/src/error.rs`
- Create: `crates/dephx-core/src/models.rs`
- Create: `crates/dephx-core/src/fs_atomic.rs`
- Test: `crates/dephx-core/tests/fs_atomic_test.rs`

**Interfaces:**
- Produces:
  - `DephxError` enum (`Io`, `NotFound`, `AlreadyExists`, `InvalidPath`, `InvalidFormat`, `Conflict { current_mtime_ms: u64 }`, `Database`)
  - `NoteKind` (`Markdown`, `Handwritten`), `PaperStyle` (`Blank`, `Lined`, `Grid`, `Dotted`), `PaperDensity` (`Narrow`, `Medium`, `Wide`), `StrokeTool` (`Pen`, `Monoline`, `FountainPen`, `Watercolor`, `Pencil`, `Marker`, `Crayon`)
  - `StrokeDocument` (`schema_version: u32`, `note_id: String`, `paper: PaperConfig`, `strokes: Vec<StrokeData>`, `text_boxes: Vec<TextBoxData>`)
  - `atomic_write(path: &Path, bytes: &[u8]) -> Result<(), DephxError>`
  - `sha256_hex(bytes: &[u8]) -> String`
  - `normalize_vault_rel_path(rel: &str) -> Result<String, DephxError>`
  - `resolve_safe_path(vault_root: &Path, rel: &str) -> Result<PathBuf, DephxError>`

- [ ] **Step 1: Initialize git repo (if not yet initialized) and scaffold workspace manifests**

Create `Cargo.toml` with member `crates/dephx-core` and `crates/dephx-core/Cargo.toml` with `crate-type = ["rlib", "staticlib", "cdylib"]` and dependencies: `uniffi = "0.28"`, `serde = { version = "1", features = ["derive"] }`, `serde_json = "1"`, `rusqlite = { version = "0.32", features = ["bundled"] }`, `sha2 = "0.10"`, `uuid = { version = "1", features = ["v4"] }`, `chrono = { version = "0.4", features = ["serde"] }`, `zip = "2"`, `thiserror = "2"`, and dev-dependency `tempfile = "3"`.

- [ ] **Step 2: Write failing tests for atomic writes, SHA-256, and path traversal rejection**

In `crates/dephx-core/tests/fs_atomic_test.rs`:
- `test_atomic_write_creates_and_replaces_without_leaving_temp_files`: writes bytes twice to a temp dir path, asserts final contents match and directory contains only the target file.
- `test_normalize_rejects_parent_traversal_and_absolute_paths`: asserts `../escape.md`, `/etc/passwd`, `a/../b.md`, and empty string return `Err(DephxError::InvalidPath(_))`.
- `test_normalize_converts_backslashes_and_strips_leading_dot_slash`: asserts `./Work\\Spec.md` normalizes to `Work/Spec.md`.
- `test_sha256_hex_is_deterministic`: asserts known SHA-256 digest of `b"dephx"`.

- [ ] **Step 3: Run test to verify it fails**

Run: `cargo test --test fs_atomic_test`
Expected: FAIL (missing modules/functions).

- [ ] **Step 4: Implement `error.rs`, `models.rs`, `fs_atomic.rs`, and wire in `lib.rs`**

Implement the exact types and functions listed in Interfaces. `atomic_write` creates parent directories if needed, writes to a sibling `.dephx-tmp-<uuid>` file in the same directory, calls `sync_all()`, and atomically renames over `path`.

- [ ] **Step 5: Run tests to verify they pass**

Run: `cargo test --test fs_atomic_test`
Expected: PASS (4 passed).

- [ ] **Step 6: Commit**

```bash
git add Cargo.toml crates/dephx-core/Cargo.toml crates/dephx-core/src/ crates/dephx-core/tests/fs_atomic_test.rs
git commit -m "feat(core): scaffold dephx-core workspace, domain models, and atomic file IO"
```

---

### Task 2: Format-Preserving YAML Frontmatter, Marker Patcher & Markdown Parser

**Files:**
- Create: `crates/dephx-core/src/markdown.rs`
- Modify: `crates/dephx-core/src/lib.rs`
- Test: `crates/dephx-core/tests/markdown_test.rs`

**Interfaces:**
- Consumes: `NoteKind`, `PaperStyle`, `DephxError` from Task 1.
- Produces:
  - `ParsedMarkdown` (`id: Option<String>`, `kind: NoteKind`, `paper: Option<PaperStyle>`, `frontmatter_links: Vec<String>`, `body_links: Vec<String>`, `tags: Vec<String>`, `title: String`, `pasted_text: String`, `recognized_text: String`, `plain_body: String`, `created: Option<String>`, `updated: Option<String>`)
  - `parse_markdown(rel_path: &str, raw: &str) -> ParsedMarkdown`
  - `extract_wikilinks(markdown: &str) -> Vec<String>` (skips fenced code blocks and inline backticks; strips `|alias` and `#heading` targets cleanly)
  - `extract_tags(markdown: &str) -> Vec<String>` (skips code blocks and URL fragments)
  - `patch_handwritten_companion(existing_raw: Option<&str>, rel_path: &str, update: &HandwrittenCompanionUpdate) -> String`
  - `patch_markdown_frontmatter(existing_raw: &str, tags: Option<&[String]>, updated_iso: &str) -> String`
  - `rewrite_wikilinks_in_markdown(raw: &str, old_title: &str, old_rel_no_ext: &str, new_title: &str, new_rel_no_ext: &str) -> (String, bool)`

- [ ] **Step 1: Write failing tests covering Obsidian preservation and surgical marker patching**

In `crates/dephx-core/tests/markdown_test.rs`:
- `test_parse_plain_markdown_without_frontmatter`: parses `# Meeting\nSee [[Spec|the spec]] and #work` with `id == None`, `kind == NoteKind::Markdown`, `body_links == ["Spec"]`, `tags == ["work"]`.
- `test_extract_wikilinks_ignores_fenced_and_inline_code`: asserts `[[Ignored]]` inside triple backticks and `` `[[AlsoIgnored]]` `` is excluded while `[[Real Link]]` is captured.
- `test_patch_markdown_preserves_unknown_yaml_keys`: input has `aliases: [foo]`, `cssclasses: [wide]`, `custom_key: 42`; updating `updated` keeps all three unknown keys verbatim.
- `test_patch_handwritten_companion_preserves_user_prose_and_computes_relative_svg_path`: updates a handwritten note at `Work/Sub/Ideas.md` that has extra user prose below `<!-- dephx:recognized-text:end -->`; asserts preview path is `../../.dephx/notes/<uuid>/preview.svg`, marker contents are updated, and extra user prose + custom YAML keys remain intact.
- `test_rewrite_wikilinks_handles_aliases_and_subfolders_without_touching_code`: rewrites `[[Old Note]]`, `[[Work/Old Note]]`, and `[[Old Note|Display]]` while leaving `[[Old Note Extended]]` and fenced code blocks untouched.

- [ ] **Step 2: Run test to verify it fails**

Run: `cargo test --test markdown_test`
Expected: FAIL.

- [ ] **Step 3: Implement `crates/dephx-core/src/markdown.rs`**

Use line-oriented surgical YAML frontmatter parsing/patching (split on opening/closing `---` fences) so unknown keys, ordering, and comments are preserved verbatim rather than round-tripping through a destructive generic YAML serializer.

- [ ] **Step 4: Run test to verify it passes**

Run: `cargo test --test markdown_test`
Expected: PASS (5 passed).

- [ ] **Step 5: Commit**

```bash
git add crates/dephx-core/src/markdown.rs crates/dephx-core/src/lib.rs crates/dephx-core/tests/markdown_test.rs
git commit -m "feat(core): add format-preserving markdown/YAML parser and surgical marker patcher"
```

---

### Task 3: Vault Scanner, Folder/Note CRUD & Rename Link Refactoring

**Files:**
- Create: `crates/dephx-core/src/vault.rs`
- Modify: `crates/dephx-core/src/lib.rs`
- Test: `crates/dephx-core/tests/vault_test.rs`

**Interfaces:**
- Consumes: `fs_atomic`, `markdown`, `models`, `error`.
- Produces:
  - `VaultStore::new(root: PathBuf) -> Result<Self, DephxError>`
  - `scan_vault(&self) -> Result<VaultSnapshot, DephxError>` (strictly read-only; skips `.dephx/` and dot-prefixed hidden directories)
  - `list_folder_tree(&self) -> Result<Vec<FolderNode>, DephxError>`
  - `create_folder(&self, rel_path: &str) -> Result<(), DephxError>`
  - `delete_folder(&self, rel_path: &str) -> Result<u32, DephxError>` (returns deleted note count; cleans up orphan `.dephx/notes/<uuid>/` dirs for handwritten notes inside)
  - `create_markdown_note(&self, folder_rel: &str, title: &str, initial_body: &str) -> Result<NoteDetail, DephxError>`
  - `create_handwritten_note(&self, folder_rel: &str, title: &str, paper: PaperConfig) -> Result<NoteDetail, DephxError>`
  - `read_note(&self, rel_path: &str) -> Result<NoteDetail, DephxError>`
  - `save_markdown_note(&self, rel_path: &str, raw_content: &str, expected_mtime_ms: Option<u64>) -> Result<NoteDetail, DephxError>` (returns `Err(DephxError::Conflict { current_mtime_ms })` if disk mtime changed externally)
  - `rename_or_move_note(&self, old_rel_path: &str, new_rel_path: &str) -> Result<RenameReport, DephxError>` (moves `.md`, updates `.dephx/` relative SVG path if folder depth changed, rewrites `[[links]]` across vault without touching unreferenced files)
  - `delete_note(&self, rel_path: &str) -> Result<(), DephxError>`

- [ ] **Step 1: Write failing tests for non-destructive scan, conflict detection, and rename refactoring**

In `crates/dephx-core/tests/vault_test.rs`:
- `test_scan_does_not_mutate_existing_obsidian_files`: creates a vault with a frontmatter-less `Plain.md`, records exact bytes and mtime, calls `scan_vault()`, asserts bytes and mtime are unchanged and fallback ID equals `"Plain.md"`.
- `test_save_markdown_note_returns_conflict_on_external_change`: saves a note, modifies it directly on disk with a newer mtime, attempts `save_markdown_note` with stale `expected_mtime_ms`, asserts `Err(DephxError::Conflict { .. })` and disk file is untouched.
- `test_rename_handwritten_note_updates_links_and_svg_depth_without_moving_sidecar`: creates `Work/Ideas.md` (handwritten) linked from `Index.md`, moves it to `Work/Archive/Final Ideas.md`, asserts `.dephx/notes/<uuid>/` stayed at vault root, SVG path updated to `../../.dephx/notes/<uuid>/preview.svg`, `Index.md` link updated, and unrelated `Untouched.md` was not rewritten.
- `test_delete_folder_rejects_traversal_and_removes_handwritten_sidecars`: verifies `../` fails with `InvalidPath`, and deleting a folder removes its handwritten notes' `.dephx/notes/<uuid>/` directories cleanly.

- [ ] **Step 2: Run test to verify it fails**

Run: `cargo test --test vault_test`
Expected: FAIL.

- [ ] **Step 3: Implement `crates/dephx-core/src/vault.rs`**

Implement all methods in Interfaces using `fs_atomic` and `markdown`. Use millisecond-precision file modification times for conflict detection.

- [ ] **Step 4: Run test to verify it passes**

Run: `cargo test --test vault_test`
Expected: PASS (4 passed).

- [ ] **Step 5: Commit**

```bash
git add crates/dephx-core/src/vault.rs crates/dephx-core/src/lib.rs crates/dephx-core/tests/vault_test.rs
git commit -m "feat(core): implement non-destructive vault scanner, CRUD, conflict check, and rename refactor"
```

---

### Task 4: Canonical `StrokeDocument` JSON, SHA-256 Cache Validation, SVG Renderer & Ink-Gap Pagination

**Files:**
- Create: `crates/dephx-core/src/strokes.rs`
- Create: `crates/dephx-core/src/svg.rs`
- Create: `crates/dephx-core/src/pagination.rs`
- Modify: `crates/dephx-core/src/lib.rs`
- Test: `crates/dephx-core/tests/strokes_svg_pagination_test.rs`

**Interfaces:**
- Consumes: `StrokeDocument`, `PaperConfig`, `PaperStyle`, `PaperDensity`, `StrokeTool`, `fs_atomic`.
- Produces:
  - `StrokeBundle` (`document: StrokeDocument`, `strokes_sha256: String`, `pkdrawing_path: String`, `pkdrawing_exists: bool`, `pkdrawing_stale: bool`)
  - `save_stroke_document(vault_root: &Path, doc: &StrokeDocument, pkdrawing_bytes: Option<&[u8]>) -> Result<SaveStrokeResult, DephxError>` (writes `strokes.json`, computes SHA-256, writes `drawing.pkdrawing` + `drawing.meta.json` if bytes supplied, writes `preview.svg`)
  - `load_stroke_bundle(vault_root: &Path, note_id: &str) -> Result<StrokeBundle, DephxError>`
  - `render_svg(doc: &StrokeDocument) -> String` (renders background paper lines/grid/dots + XML-escaped text boxes + smooth SVG `<path>` elements for all 7 tool types with opacity/width)
  - `compute_pdf_page_breaks(doc: &StrokeDocument, page_height_pt: f64, lookback_pt: f64) -> Vec<PageSlice>` (`PageSlice { y_start: f64, y_end: f64 }`)

- [ ] **Step 1: Write failing tests for stroke persistence, stale cache detection, SVG output, and ink-gap pagination**

In `crates/dephx-core/tests/strokes_svg_pagination_test.rs`:
- `test_save_and_load_stroke_bundle_detects_cross_os_stale_pkdrawing`: saves a `StrokeDocument` with `pkdrawing_bytes`, verifies `pkdrawing_stale == false`; then modifies `strokes.json` directly on disk (simulating an Android/Linux edit), calls `load_stroke_bundle`, and asserts `pkdrawing_stale == true`.
- `test_render_svg_includes_paper_lines_all_tools_and_escaped_text`: creates strokes for `fountain_pen` and `marker` plus a text box containing `<script>&"quote"`, asserts valid `<svg` output containing paper lines, paths, and properly XML-escaped text.
- `test_pagination_picks_gap_between_lines_instead_of_slicing_stroke`: places horizontal strokes at y=100..140 and y=770..830 with `page_height_pt = 800.0`, `lookback_pt = 120.0`; asserts first page ends between y=140 and y=770 (never inside 770..830).
- `test_pagination_terminates_cleanly_on_oversized_vertical_stroke`: places one continuous stroke from y=50 to y=2500 with `page_height_pt = 800.0`; asserts finite contiguous slices covering the entire content height without infinite loop.

- [ ] **Step 2: Run test to verify it fails**

Run: `cargo test --test strokes_svg_pagination_test`
Expected: FAIL.

- [ ] **Step 3: Implement `strokes.rs`, `svg.rs`, and `pagination.rs`**

In `pagination.rs`: build merged vertical occupied intervals `[min_y - pad, max_y + pad]` from every stroke and text box; when advancing from `cursor` to `target = cursor + page_height_pt`, scan backward in `[target - lookback_pt, target]` for the lowest gap not overlapping any interval; if none exists, force break at `target` so progress is strictly positive.

- [ ] **Step 4: Run test to verify it passes**

Run: `cargo test --test strokes_svg_pagination_test`
Expected: PASS (4 passed).

- [ ] **Step 5: Commit**

```bash
git add crates/dephx-core/src/strokes.rs crates/dephx-core/src/svg.rs crates/dephx-core/src/pagination.rs crates/dephx-core/src/lib.rs crates/dephx-core/tests/strokes_svg_pagination_test.rs
git commit -m "feat(core): add canonical stroke storage, hash cache validation, SVG renderer, and ink-gap pagination"
```

---

### Task 5: Local-Cache SQLite FTS5 Search & Backlinks Index

**Files:**
- Create: `crates/dephx-core/src/index.rs`
- Modify: `crates/dephx-core/src/lib.rs`
- Test: `crates/dephx-core/tests/index_test.rs`

**Interfaces:**
- Consumes: `VaultSnapshot`, `NoteSummary`, `NoteDetail`, `SearchHit`, `BacklinkHit`.
- Produces:
  - `VaultIndex::open(cache_dir: &Path, vault_root: &Path) -> Result<Self, DephxError>` (creates `<cache_dir>/dephx-notes/<vault-sha256>/index.sqlite` in WAL mode; asserts path is NOT inside `vault_root`)
  - `rebuild_from_snapshot(&mut self, snapshot: &VaultSnapshot) -> Result<(), DephxError>`
  - `upsert_note(&mut self, note: &IndexedNoteRecord) -> Result<(), DephxError>`
  - `remove_note(&mut self, rel_path: &str) -> Result<(), DephxError>`
  - `search(&self, query: &str, limit: u32) -> Result<Vec<SearchHit>, DephxError>` (FTS5 BM25 weighting: title 10.0, tags 5.0, pasted_text 2.0, body/recognized_text 1.0; safely quotes FTS5 special characters so user queries like `C++` or `foo-bar` never throw SQL syntax errors)
  - `backlinks_for(&self, note_rel_path: &str, note_title: &str) -> Result<Vec<BacklinkHit>, DephxError>`

- [ ] **Step 1: Write failing tests for cache isolation, FTS5 ranking, special-character queries, and backlinks**

In `crates/dephx-core/tests/index_test.rs`:
- `test_index_lives_outside_vault_and_rebuilds_deterministically`: opens index with separate `vault_dir` and `cache_dir`, asserts zero `.sqlite` files exist inside `vault_dir`, deletes `cache_dir`, rebuilds, and gets identical results.
- `test_search_ranks_title_above_body_and_finds_recognized_handwriting`: indexes a Markdown note mentioning "architecture" in body and a handwritten note titled "Architecture" plus another handwritten note with "distributed" only in recognized handwriting; verifies ranking and handwritten hits.
- `test_search_handles_punctuation_and_operators_safely`: searches `C++`, `foo-bar`, `"unclosed`, `AND OR NOT` and asserts `Ok(_)` with no SQLite syntax errors.
- `test_backlinks_connect_markdown_and_handwritten_notes`: links Markdown <-> Handwritten in both directions and verifies `backlinks_for` returns both with non-empty snippets.

- [ ] **Step 2: Run test to verify it fails**

Run: `cargo test --test index_test`
Expected: FAIL.

- [ ] **Step 3: Implement `crates/dephx-core/src/index.rs`**

Create tables `notes`, `note_links`, and virtual table `notes_fts USING fts5(rel_path UNINDEXED, title, tags, pasted_text, body_text, tokenize='unicode61')`. Sanitize FTS5 query tokens by stripping/quoting operators and appending prefix `*` for responsive instant search.

- [ ] **Step 4: Run test to verify it passes**

Run: `cargo test --test index_test`
Expected: PASS (4 passed).

- [ ] **Step 5: Commit**

```bash
git add crates/dephx-core/src/index.rs crates/dephx-core/src/lib.rs crates/dephx-core/tests/index_test.rs
git commit -m "feat(core): add local-cache SQLite FTS5 unified search and backlinks index"
```

---

### Task 6: Export Pipeline (Single-Note & Folder Bundles)

**Files:**
- Create: `crates/dephx-core/src/export.rs`
- Modify: `crates/dephx-core/src/lib.rs`
- Test: `crates/dephx-core/tests/export_test.rs`

**Interfaces:**
- Consumes: `VaultStore`, `strokes`, `svg`, `models`.
- Produces:
  - `ExportFormat` (`Markdown`, `Svg`)
  - `export_note_markdown(vault_root: &Path, rel_path: &str, dest_dir: &Path, include_svg_asset: bool) -> Result<PathBuf, DephxError>`
  - `export_note_svg(vault_root: &Path, rel_path: &str, dest_file: &Path) -> Result<PathBuf, DephxError>`
  - `export_folder_to_directory(vault_root: &Path, folder_rel: &str, dest_dir: &Path, format: ExportFormat) -> Result<u32, DephxError>`
  - `export_folder_to_zip(vault_root: &Path, folder_rel: &str, dest_zip: &Path, format: ExportFormat) -> Result<u32, DephxError>`

- [ ] **Step 1: Write failing tests for standalone note export and nested folder zip export**

In `crates/dephx-core/tests/export_test.rs`:
- `test_export_handwritten_note_markdown_bundles_svg_with_clean_local_link`: exports a nested handwritten note to a fresh directory, asserts standalone `.md` and sibling `.svg` exist and the `.md` references the local `.svg` (not `../.dephx/...`).
- `test_export_folder_to_zip_preserves_subfolder_hierarchy`: exports a folder with nested Markdown and Handwritten notes to a `.zip`, reads the zip archive back, and asserts all expected relative paths exist with non-empty contents.

- [ ] **Step 2: Run test to verify it fails**

Run: `cargo test --test export_test`
Expected: FAIL.

- [ ] **Step 3: Implement `crates/dephx-core/src/export.rs`**

Implement single-note and folder directory/zip exporters preserving subfolder paths cleanly and skipping `.dephx/`.

- [ ] **Step 4: Run test to verify it passes**

Run: `cargo test --test export_test`
Expected: PASS (2 passed).

- [ ] **Step 5: Commit**

```bash
git add crates/dephx-core/src/export.rs crates/dephx-core/src/lib.rs crates/dephx-core/tests/export_test.rs
git commit -m "feat(core): add standalone markdown/SVG note and folder zip export pipeline"
```

---

### Task 7: UniFFI Facade (`DephxEngine`) & Apple XCFramework Build Script

**Files:**
- Create: `crates/dephx-core/src/ffi.rs`
- Create: `crates/dephx-core/src/bin/uniffi-bindgen.rs`
- Modify: `crates/dephx-core/src/lib.rs`
- Create: `scripts/build-xcframework.sh`
- Test: `crates/dephx-core/tests/engine_integration_test.rs`

**Interfaces:**
- Consumes: `VaultStore`, `VaultIndex`, `strokes`, `svg`, `pagination`, `export`.
- Produces (all exported via `#[derive(uniffi::Object)]`, `#[derive(uniffi::Record)]`, `#[derive(uniffi::Enum)]`, `#[derive(uniffi::Error)]`):
  - `DephxEngine::open(vault_path: String, cache_dir: String) -> Result<Arc<DephxEngine>, DephxError>`
  - `rescan_vault(&self) -> Result<VaultSummary, DephxError>`
  - `list_folder_tree(&self) -> Result<Vec<FolderNode>, DephxError>`
  - `list_notes_in_folder(&self, folder_rel: String, recursive: bool) -> Result<Vec<NoteSummary>, DephxError>`
  - `create_folder(&self, rel_path: String) -> Result<(), DephxError>`
  - `delete_folder(&self, rel_path: String) -> Result<u32, DephxError>`
  - `create_markdown_note(&self, folder_rel: String, title: String) -> Result<NoteDetail, DephxError>`
  - `create_handwritten_note(&self, folder_rel: String, title: String, paper: PaperConfig) -> Result<NoteDetail, DephxError>`
  - `read_note(&self, rel_path: String) -> Result<NoteDetail, DephxError>`
  - `save_markdown_note(&self, rel_path: String, raw_content: String, expected_mtime_ms: Option<u64>) -> Result<NoteDetail, DephxError>`
  - `load_stroke_bundle(&self, note_id: String) -> Result<StrokeBundle, DephxError>`
  - `save_handwritten_note(&self, rel_path: String, doc: StrokeDocument, pkdrawing_bytes: Option<Vec<u8>>, recognized_text: Option<String>, links: Vec<String>, tags: Vec<String>, expected_mtime_ms: Option<u64>) -> Result<NoteDetail, DephxError>`
  - `rename_or_move_note(&self, old_rel_path: String, new_rel_path: String) -> Result<RenameReport, DephxError>`
  - `delete_note(&self, rel_path: String) -> Result<(), DephxError>`
  - `search(&self, query: String, limit: u32) -> Result<Vec<SearchHit>, DephxError>`
  - `backlinks_for(&self, rel_path: String) -> Result<Vec<BacklinkHit>, DephxError>`
  - `compute_pdf_page_breaks(&self, doc: StrokeDocument, page_height_pt: f64, lookback_pt: f64) -> Vec<PageSlice>`
  - `export_note_markdown(...)`, `export_note_svg(...)`, `export_folder_to_directory(...)`, `export_folder_to_zip(...)`

- [ ] **Step 1: Write failing end-to-end integration test exercising `DephxEngine`**

In `crates/dephx-core/tests/engine_integration_test.rs`:
- `test_full_engine_lifecycle_markdown_handwritten_links_search_rename_export`: opens `DephxEngine`, creates nested folders, creates both a Markdown note and a Handwritten note linking to each other, saves strokes + recognized text, verifies unified search finds both, verifies backlinks work in both directions, renames the handwritten note across folders, verifies links updated, and exports the folder to zip.

- [ ] **Step 2: Run test to verify it fails**

Run: `cargo test --test engine_integration_test`
Expected: FAIL.

- [ ] **Step 3: Implement `ffi.rs`, `bin/uniffi-bindgen.rs`, and `scripts/build-xcframework.sh`**

Guard internal `VaultIndex` behind a `Mutex` inside `DephxEngine` so UniFFI calls are thread-safe from Swift actors/background tasks. In `scripts/build-xcframework.sh`, build release staticlibs for `aarch64-apple-ios`, `aarch64-apple-ios-sim`, and `aarch64-apple-darwin`, invoke `uniffi-bindgen generate --library ... --language swift --out-dir apple/DephxNotesShared/Sources/DephxCoreFFI/generated`, and run `xcodebuild -create-xcframework` into `apple/Frameworks/DephxCoreFFI.xcframework` (note: script checks `rustup target list --installed` and prints exact `rustup target add` command if a target is missing).

- [ ] **Step 4: Run full Rust test suite and verify bindings generation**

Run: `cargo test`
Expected: ALL tests pass with 0 failures and 0 compiler warnings.
Run: `chmod +x scripts/build-xcframework.sh && ./scripts/build-xcframework.sh` (once Apple rustup targets and Xcode are selected).
Expected: `apple/Frameworks/DephxCoreFFI.xcframework` and generated Swift bindings created cleanly.

- [ ] **Step 5: Commit**

```bash
git add crates/dephx-core/src/ffi.rs crates/dephx-core/src/bin/uniffi-bindgen.rs crates/dephx-core/src/lib.rs crates/dephx-core/tests/engine_integration_test.rs scripts/build-xcframework.sh
git commit -m "feat(core): add UniFFI DephxEngine facade and Apple XCFramework build script"
```
