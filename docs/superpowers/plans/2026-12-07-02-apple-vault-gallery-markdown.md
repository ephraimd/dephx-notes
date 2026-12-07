# Plan 2: Apple Native Shell, Vault Gallery Grid, and Core Obsidian Markdown Implementation Plan

> **Status: Deferred to v2+.** v1 is pure Swift and iPad-only; see `2026-12-07-00-v1-handwriting-ipad.md`. Do not execute this plan until v2 starts, and reconcile it with `docs/vault-format.md` first.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the native iPadOS 18+ and macOS 15+ SwiftUI application wired to `dephx-core`, delivering zero-subscription iCloud Drive folder vaults, nested folder management, Apple Notes-style Folder Grid (Gallery) previews, Core Obsidian Markdown editing & preview, `[[wikilink]]` autocomplete, Backlinks, and Unified Search.

**Architecture:** One shared Swift package (`DephxNotesShared`) houses the async actor bridge over `DephxCoreFFI.xcframework`, state models, Gallery Grid, Search, Backlinks, and Core Obsidian Markdown views, while thin platform targets (`DephxNotes-iPadOS` and native `DephxNotes-macOS`, never Mac Catalyst) provide OS-native document pickers, text views, and menu/keyboard bindings. Local thumbnails live in `Library/Caches/dephx-notes/<vault-hash>/thumbs/` so Folder Grid scrolling stays 120fps.

**Tech Stack:** Swift 6, SwiftUI, UIKit (iPadOS 18+), AppKit (macOS 15+), `DephxCoreFFI.xcframework` (from Plan 1), XcodeGen (`project.yml`), XCTest / Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-07-dephx-notes-design.md`
**Prerequisite:** Plan 1 (`docs/superpowers/plans/2026-12-07-01-dephx-core-rust.md`) completed with `apple/Frameworks/DephxCoreFFI.xcframework` built.

## Global Constraints

- Free Apple ID (\$0): zero custom iCloud container entitlements (`NSUbiquitousContainers`); vault access uses system document pickers + security-scoped bookmarks only.
- Deployment targets: `IPHONEOS_DEPLOYMENT_TARGET = 18.0` (iPadOS) and `MACOSX_DEPLOYMENT_TARGET = 15.0` (native macOS AppKit/SwiftUI; NEVER enable Mac Catalyst so macOS builds never expire every 7 days).
- Plain-language UI copy: never display `UniFFI`, `FTS5`, `security-scoped bookmark`, `PKDrawing`, or `VNRecognizeTextRequest` in UI text.
- No decorative eyebrow pills, stacked explainers, or gratuitous animations; content and writing stay above the fold.
- Debounced ~1.5s autosave with optimistic conflict detection (`DephxError.conflict`); never overwrite dirty edits silently.
- No em-dashes (U+2014) or en-dashes (U+2013) anywhere in UI copy, docs, or comments.

## Review Focus

1. **Stale/revoked folder permission bookmark:** When macOS/iPadOS cannot resolve the saved bookmark (moved folder or unmounted drive), the app shows a calm **Reconnect Vault Folder** banner/screen without crashing or discarding an active unsaved draft (pinned in Task 2).
2. **Non-empty folder deletion safety:** Deleting a folder containing nested subfolders/notes must compute and show the exact total note count in the confirmation dialog before deleting (pinned in Task 3).
3. **Interactive checkbox toggling in Markdown Preview:** Checking/unchecking a task item in Preview must flip only that exact `- [ ]` / `- [x]` occurrence in the Markdown source without corrupting frontmatter, fenced code blocks, or identical-text sibling checkboxes (pinned in Task 5).
4. **Dangling `[[Missing Note]]` link click:** Tapping a wikilink whose target note does not yet exist must prompt clearly to create it (as Markdown or Handwritten note) rather than failing silently (pinned in Task 5).
5. **External iCloud conflict while editing:** If disk `mtime_ms` advanced externally while a Markdown draft is dirty, autosave surfaces a non-blocking banner offering **Keep Mine**, **Load Updated**, and **Save Both (Duplicate)** without losing user keystrokes (pinned in Task 4).

---

## File Structure

- `apple/project.yml` - XcodeGen spec defining `DephxNotes-iPadOS` (iPadOS 18+) and `DephxNotes-macOS` (native macOS 15+) linking `DephxNotesShared` and `DephxCoreFFI.xcframework`.
- `apple/DephxNotesShared/Package.swift` - Local Swift package for shared SwiftUI views, services, and unit tests.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Core/CoreClient.swift` - Swift actor wrapping `DephxEngine` off the main thread + plain-language error mapper.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Core/VaultBookmarkStore.swift` - Persists/resolves security-scoped bookmarks and computes `<OS-cache-dir>/dephx-notes/<vault-hash>/`.
- `apple/DephxNotesShared/Sources/DephxNotesShared/State/VaultViewModel.swift` - `@MainActor @Observable` app state (open vault, folder tree, active folder, selected note, view mode Grid/List, conflict state, reconnect state).
- `apple/DephxNotesShared/Sources/DephxNotesShared/Views/WelcomeVaultView.swift` - First-run vault onboarding (**Open Existing Folder** / **Create New Vault Folder**).
- `apple/DephxNotesShared/Sources/DephxNotesShared/Views/MainShellView.swift` - Adaptive `NavigationSplitView` (sidebar, folder gallery/note editor, collapsible backlinks inspector, keyboard shortcuts).
- `apple/DephxNotesShared/Sources/DephxNotesShared/Views/SidebarFolderTreeView.swift` - Nested folders & subfolders tree with create/rename/delete (exact note count confirmation).
- `apple/DephxNotesShared/Sources/DephxNotesShared/Views/FolderGalleryView.swift` - Apple Notes-style adaptive Grid (Gallery) view (default) + List view toggle + empty-folder primary actions.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Views/NoteCardView.swift` - Handwritten thumbnail card & Markdown snippet preview card.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Services/ThumbnailCache.swift` - Actor managing async cached PNG thumbnails in local OS cache dir.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownSyntaxHighlighter.swift` - Fast attributed-string Markdown highlighter + `[[` trigger range detector.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownCheckboxPatcher.swift` - Pure-Swift source patcher flipping the Nth checklist item outside fenced code blocks.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownEditorView.swift` - Native `UITextView`/`NSTextView` editor with live highlighting, `[[` autocomplete popover, debounced ~1.5s autosave, conflict banner, Edit/Preview/Split toggle.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownPreviewView.swift` - Core Obsidian GFM preview (headings, formatting, interactive checkboxes, syntax-highlighted code blocks, GFM tables, safe local images/SVG, clickable `[[wikilinks]]`).
- `apple/DephxNotesShared/Sources/DephxNotesShared/Views/QuickSwitcherView.swift` - `Cmd+K` unified search across titles, folders, tags, Markdown, and recognized handwriting.
- `apple/DephxNotesShared/Sources/DephxNotesShared/Views/BacklinksInspectorView.swift` - Collapsible backlinks panel with context snippets.
- `apple/DephxNotes-iPadOS/DephxNotesIPadApp.swift` & `FolderPickerIPad.swift` - iPadOS entry point and `UIDocumentPickerViewController` wrapper.
- `apple/DephxNotes-macOS/DephxNotesMacApp.swift` & `FolderPickerMac.swift` - Native macOS entry point, menus/shortcuts, and `NSOpenPanel` wrapper.

---

### Task 1: XcodeGen Project, Shared Swift Package & Async `CoreClient` Actor

**Files:**
- Create: `apple/project.yml`
- Create: `apple/DephxNotesShared/Package.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Core/CoreClient.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Core/VaultBookmarkStore.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/State/VaultViewModel.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/CoreClientTests.swift`

**Interfaces:**
- Consumes: `DephxEngine` and UniFFI types from `DephxCoreFFI.xcframework` (Plan 1, Task 7).
- Produces:
  - `actor CoreClient` exposing async throwing methods mirroring `DephxEngine` (`open(vaultURL:)`, `rescanVault()`, `listFolderTree()`, `listNotesInFolder(_:recursive:)`, `createFolder(_:)`, `deleteFolder(_:)`, `createMarkdownNote(folder:title:)`, `createHandwrittenNote(folder:title:paper:)`, `readNote(_:)`, `saveMarkdownNote(relPath:content:expectedMtimeMs:)`, `loadStrokeBundle(noteId:)`, `saveHandwrittenNote(...)`, `renameOrMoveNote(old:new:)`, `deleteNote(_:)`, `search(_:limit:)`, `backlinksFor(_:)`, `computePdfPageBreaks(...)`, `exportNoteMarkdown(...)`, `exportNoteSvg(...)`, `exportFolderToDirectory(...)`, `exportFolderToZip(...)`)
  - `enum UserFacingError: LocalizedError` (maps every `DephxError` to calm, jargon-free copy)
  - `VaultBookmarkStore.cacheDirectory(for vaultURL: URL) -> URL` (always inside `FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!`, never inside `vaultURL`)

- [ ] **Step 1: Scaffold `apple/project.yml` and `apple/DephxNotesShared/Package.swift`**

Configure `DephxNotes-iPadOS` (`platform: iOS`, `deploymentTarget: "18.0"`, `TARGETED_DEVICE_FAMILY: "2"`) and `DephxNotes-macOS` (`platform: macOS`, `deploymentTarget: "15.0"`, `SUPPORTS_MACCATALYST: NO`, no iCloud container entitlements). Link `DephxCoreFFI.xcframework` as a binary target.

- [ ] **Step 2: Write failing tests for `CoreClient`, cache isolation, and jargon-free error messages**

In `CoreClientTests.swift`:
- `testCacheDirectoryIsAlwaysOutsideVault`: asserts `VaultBookmarkStore.cacheDirectory(for: tempVaultURL)` does not start with `tempVaultURL.path`.
- `testErrorMessagesContainNoInternalJargon`: asserts none of the `UserFacingError` descriptions contain `"UniFFI"`, `"FTS5"`, `"SQLite"`, `"security-scoped"`, or `"VNRecognizeTextRequest"`.
- `testCoreClientRoundTripCreateReadSearch`: opens a temp vault via `CoreClient`, creates a Markdown note with a `[[Link]]`, searches for it, and verifies results.

- [ ] **Step 3: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter CoreClientTests`
Expected: FAIL.

- [ ] **Step 4: Implement `CoreClient.swift`, `VaultBookmarkStore.swift`, and `VaultViewModel.swift`**

Ensure all `DephxEngine` calls execute inside `actor CoreClient` off `@MainActor`.

- [ ] **Step 5: Run tests to verify they pass**

Run: `swift test --package-path apple/DephxNotesShared --filter CoreClientTests`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add apple/project.yml apple/DephxNotesShared/
git commit -m "feat(apple): scaffold native iPadOS/macOS project and async CoreClient actor"
```

---

### Task 2: First-Run Welcome Screen, System Folder Pickers & Reconnect Recovery

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/WelcomeVaultView.swift`
- Create: `apple/DephxNotes-iPadOS/DephxNotesIPadApp.swift`
- Create: `apple/DephxNotes-iPadOS/FolderPickerIPad.swift`
- Create: `apple/DephxNotes-macOS/DephxNotesMacApp.swift`
- Create: `apple/DephxNotes-macOS/FolderPickerMac.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/State/VaultViewModel.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/VaultRecoveryTests.swift`

**Interfaces:**
- Consumes: `CoreClient`, `VaultBookmarkStore`, `VaultViewModel`.
- Produces:
  - `protocol VaultFolderPicking { func pickExistingFolder() async -> URL?; func createNewVaultFolder() async -> URL? }`
  - `VaultViewModel.vaultStatus: VaultConnectionState` (`.unconfigured`, `.loading`, `.ready(URL)`, `.permissionLost(previousName: String, hasUnsavedDraft: Bool)`)

- [ ] **Step 1: Write failing tests for stale bookmark recovery preserving open drafts**

In `VaultRecoveryTests.swift`:
- `testStaleBookmarkTransitionsToPermissionLostWithoutDroppingDraft`: injects a mock `BookmarkResolver` returning stale/denied error while `VaultViewModel` holds an unsaved Markdown draft; asserts `vaultStatus` becomes `.permissionLost(..., hasUnsavedDraft: true)` and the draft buffer remains intact.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter VaultRecoveryTests`
Expected: FAIL.

- [ ] **Step 3: Implement `WelcomeVaultView`, platform pickers (`UIDocumentPickerViewController` / `NSOpenPanel`), and app entry points**

On iPadOS, use `UIDocumentPickerViewController(forOpeningContentTypes: [.folder])` and store `.minimalBookmark` (iPadOS) / `.withSecurityScope` (macOS). Always balance `startAccessingSecurityScopedResource()` and `stopAccessingSecurityScopedResource()`.

- [ ] **Step 4: Run tests and verify both Xcode targets build**

Run: `swift test --package-path apple/DephxNotesShared --filter VaultRecoveryTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/ apple/DephxNotes-iPadOS/ apple/DephxNotes-macOS/
git commit -m "feat(apple): add welcome flow, native folder pickers, and permission recovery"
```

---

### Task 3: Folders Sidebar & Apple Notes Gallery Grid / List View

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Services/ThumbnailCache.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/MainShellView.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/SidebarFolderTreeView.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/FolderGalleryView.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/NoteCardView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/FolderGalleryTests.swift`

**Interfaces:**
- Consumes: `VaultViewModel`, `CoreClient`, `FolderNode`, `NoteSummary`.
- Produces:
  - `enum FolderDisplayMode: String { case grid, list }` (defaults to `.grid`, persisted in `UserDefaults`)
  - `actor ThumbnailCache { func thumbnailURL(for noteId: String) -> URL; func loadThumbnail(for noteId: String) async -> CGImage?; func saveThumbnail(_ image: CGImage, for noteId: String) async }`
  - `FolderDeletePrompt` (`folderRelPath: String`, `folderName: String`, `totalNestedNoteCount: Int`)

- [ ] **Step 1: Write failing tests for folder delete note count and Gallery Grid default mode**

In `FolderGalleryTests.swift`:
- `testDefaultFolderDisplayModeIsGrid`: asserts fresh `VaultViewModel` defaults to `.grid` and toggles cleanly to `.list`.
- `testPrepareFolderDeleteCountsAllNestedSubfolderNotes`: creates `Work/A.md`, `Work/Sub/B.md`, `Work/Sub/Deep/C.md`; calls `prepareDeleteFolder("Work")` and asserts `totalNestedNoteCount == 3`.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter FolderGalleryTests`
Expected: FAIL.

- [ ] **Step 3: Implement `ThumbnailCache`, `MainShellView`, `SidebarFolderTreeView`, `FolderGalleryView`, and `NoteCardView`**

Use `LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 16)])` for Apple Notes-style gallery cards (switching cleanly to 1-col in narrow Split View). Empty folders show a clean prompt with **New Handwritten Note** and **New Markdown Note** buttons. Non-empty folder deletion alerts explicitly display `"Delete \"<Name>\" and its <N> notes?"`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --package-path apple/DephxNotesShared --filter FolderGalleryTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/
git commit -m "feat(apple): add nested folder sidebar and Apple Notes gallery grid view"
```

---

### Task 4: Core Obsidian Markdown Editor, Live Highlighting, `[[` Autocomplete & Conflict Safety

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownSyntaxHighlighter.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownEditorView.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/WikilinkAutocompletePopover.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/ConflictBannerView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/MarkdownEditorTests.swift`

**Interfaces:**
- Consumes: `CoreClient`, `VaultViewModel`, `NoteDetail`.
- Produces:
  - `MarkdownSyntaxHighlighter.highlight(_ text: String) -> NSAttributedString` (highlights headings, bold/italic, code spans/fences, `[[wikilinks]]`, `#tags`, lists/checkboxes)
  - `MarkdownSyntaxHighlighter.activeWikilinkQuery(in text: String, cursorUTF16Offset: Int) -> (range: NSRange, query: String)?`
  - `MarkdownDraftController` (`@MainActor @Observable`, manages dirty flag, ~1.5s debounced atomic autosave, `expectedMtimeMs`, and conflict actions: `keepMine()`, `loadUpdated()`, `saveBothAsDuplicate()`)

- [ ] **Step 1: Write failing tests for `[[` autocomplete detection and external-edit conflict resolution**

In `MarkdownEditorTests.swift`:
- `testActiveWikilinkQueryDetectsOpenBracketAndIgnoresClosed`: asserts `"See [[Sys"` at end returns query `"Sys"`, while `"See [[Sys]] "` returns `nil`.
- `testAutosaveConflictPreservesDirtyTextAndResolvesAllThreeActions`: triggers `DephxError.conflict` during save; asserts dirty content is untouched and `conflictState != nil`; verifies `saveBothAsDuplicate()` creates `"<Title> (Conflict Copy).md"` without overwriting disk's newer version.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter MarkdownEditorTests`
Expected: FAIL.

- [ ] **Step 3: Implement highlighter, editor (`UITextView` on iPadOS / `NSTextView` on macOS), autocomplete popover, and conflict banner**

Include editable plain-text title header (calling `renameOrMoveNote` on commit so `[[links]]` refactor automatically) and Edit / Preview / Split segmented control in the compact top toolbar.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --package-path apple/DephxNotesShared --filter MarkdownEditorTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/
git commit -m "feat(apple): add Core Obsidian markdown editor with live highlighting, wikilink autocomplete, and conflict banner"
```

---

### Task 5: Core Obsidian Markdown Preview Renderer & Interactive Checkboxes

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownCheckboxPatcher.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Markdown/MarkdownPreviewView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/MarkdownPreviewTests.swift`

**Interfaces:**
- Consumes: `NoteDetail`, `VaultViewModel`.
- Produces:
  - `MarkdownCheckboxPatcher.toggleCheckbox(in source: String, checkboxIndex: Int) -> String` (skips YAML frontmatter and fenced code blocks; flips only the `checkboxIndex`-th `- [ ]` / `- [x]` item)
  - `MarkdownPreviewView(source: String, noteRelPath: String, vaultRoot: URL, onToggleCheckbox: (Int) -> Void, onTapWikilink: (String) -> Void)`

- [ ] **Step 1: Write failing tests for checkbox patching and missing wikilink resolution**

In `MarkdownPreviewTests.swift`:
- `testCheckboxPatcherSkipsFrontmatterAndCodeFencesAndFlipsExactIndex`: source contains `- [ ] fake` inside a fenced code block followed by two identical `- [ ] Buy milk` lines; toggling index `1` flips only the second real checkbox and leaves frontmatter, code block, and first checkbox untouched.
- `testWikilinkResolverDistinguishesExistingVsMissingTarget`: asserts tapping an existing Markdown or Handwritten note target opens it, while tapping `"Uncreated Topic"` returns `.missing(title: "Uncreated Topic")` so UI prompts to create it.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter MarkdownPreviewTests`
Expected: FAIL.

- [ ] **Step 3: Implement `MarkdownCheckboxPatcher.swift` and `MarkdownPreviewView.swift`**

Render full Core Obsidian GFM (headings, bold/italic/strikethrough, lists, interactive checkboxes, syntax-highlighted fenced code blocks, GFM tables, blockquotes, standard links, local vault images/SVGs constrained strictly inside `vaultRoot`, and clickable `[[wikilinks]]`). A sandboxed local `WKWebView` with zero network access (`baseURL: vaultRoot`) or pure SwiftUI block renderer are both valid; choose whichever renders GFM tables, syntax-highlighted code, and local SVGs most reliably on both iPadOS 18 and macOS 15, and wire `WKScriptMessageHandler` / SwiftUI actions for checkbox toggles and `[[wikilink]]` taps.

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --package-path apple/DephxNotesShared --filter MarkdownPreviewTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/
git commit -m "feat(apple): add Core Obsidian markdown preview with interactive checkboxes and wikilink navigation"
```

---

### Task 6: Unified Search, Quick Switcher (`Cmd+K`) & Backlinks Inspector

**Files:**
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/QuickSwitcherView.swift`
- Create: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/BacklinksInspectorView.swift`
- Modify: `apple/DephxNotesShared/Sources/DephxNotesShared/Views/MainShellView.swift`
- Test: `apple/DephxNotesShared/Tests/DephxNotesSharedTests/SearchAndBacklinksTests.swift`

**Interfaces:**
- Consumes: `CoreClient.search(_:limit:)`, `CoreClient.backlinks(for:)`, `VaultViewModel`.
- Produces:
  - `QuickSwitcherView` (triggered by `Cmd+K` or sidebar search button; keyboard arrow navigation + Enter to open)
  - `BacklinksInspectorView` (collapsible inspector pane showing inbound links from both Markdown and Handwritten notes with snippet previews)
  - Global keyboard shortcuts wired on both iPadOS hardware keyboards and macOS: `Cmd+N` (New Handwritten Note), `Cmd+Shift+N` (New Markdown Note), `Cmd+K` (Quick Switcher / Search), `Cmd+F` (Find in Note), `Cmd+E` (Export).

- [ ] **Step 1: Write failing tests for debounced search results and backlink updates**

In `SearchAndBacklinksTests.swift`:
- `testQuickSwitcherReturnsRankedHitsAcrossMarkdownAndHandwritten`: creates linked Markdown and Handwritten notes, searches by title and by recognized handwriting term, asserts ranked `SearchHit` ordering and `BacklinkHit` snippet presence.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path apple/DephxNotesShared --filter SearchAndBacklinksTests`
Expected: FAIL.

- [ ] **Step 3: Implement `QuickSwitcherView`, `BacklinksInspectorView`, and wire shortcuts in `MainShellView`**

Ensure empty search shows recently modified notes, zero-match search shows a calm "No notes found" state with an option to create a new note with that title, and the Backlinks inspector collapses cleanly to maximize writing space.

- [ ] **Step 4: Run full Swift test suite and verify both iPadOS & macOS builds**

Run: `swift test --package-path apple/DephxNotesShared`
Expected: ALL Swift tests pass.
Run: `xcodegen generate --spec apple/project.yml` and build both `DephxNotes-macOS` and `DephxNotes-iPadOS` (simulator) via `xcodebuild`.
Expected: Both schemes compile cleanly with zero errors.

- [ ] **Step 5: Commit**

```bash
git add apple/DephxNotesShared/ apple/DephxNotes-iPadOS/ apple/DephxNotes-macOS/
git commit -m "feat(apple): add unified search quick switcher, backlinks inspector, and keyboard shortcuts"
```
