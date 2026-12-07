---
paths:
  - "apple/**"
---

# UI Craft and UX Rules

> **v1 note:** v1 is handwriting-only on iPad (spec section 0, v1 plan scope revision). Skip everything about Markdown notes, Markdown cards, the Links & Tags bar, backlinks and "New Markdown Note" until v2. Welcome copy in v1 is **Choose a Folder** and **Keep Notes on This iPad**; the empty folder action is **New Note**. The visual reference is the "Dephx Notes v1 iPad UI" design canvas.

## 1. Visual Hierarchy and Density
- **Paper and writing first:** Maximize the note canvas / Markdown editor above the fold. Keep controls in one compact native toolbar.
- **Zero AI slop:** No decorative colored eyebrow pills above headings, no stacked explainer cards before content, no gratuitous staggered animations. Every badge must convey real state (e.g., handwritten icon or unsaved/conflict status).
- **Native Apple idioms:** Standard `NavigationSplitView`, native `PKToolPicker`, Light and Dark mode adaptation (including subtle paper line/grid tints), Dynamic Type for UI chrome and Markdown text, proper safe areas and floating keyboard handling on iPadOS, and keyboard shortcuts (`Cmd+N`, `Cmd+Shift+N`, `Cmd+K`, `Cmd+F`, `Cmd+V`, `Cmd+E`).

## 2. Required User-Facing Surfaces (v1)
- **Apple Notes-style Folder Grid (Gallery) View (default when selecting a folder):**
  - Adaptive thumbnail grid with a toolbar toggle to switch between **Grid View** and **List View**.
  - Handwritten cards show a cached visual thumbnail of the top of the page (loaded asynchronously from local cache for 120fps scrolling), title, updated date, and subtle handwritten indicator.
  - Markdown cards show a crisp miniature formatted snippet preview, title, and updated date.
  - Subfolders appear clearly before or alongside notes.
- **Apple Notes-style Lines & Grids Picker (per handwritten note):**
  - Toolbar menu offering visual previews for **None (Blank)**, **Lines** (Narrow / Medium / Wide), **Grid** (Small / Medium / Large), and **Dotted**, changeable anytime per note plus a default preference in Settings.
- **Handwritten Note Header:**
  - Editable plain-text title at the top.
  - Compact single-row `Links & Tags` bar directly underneath showing tappable `[[link]]` chips and a `+ Link` quick picker button.
- **Core Obsidian Markdown Editor:**
  - Plain-text title header, live Markdown syntax highlighting in Edit mode, `[[` wikilink autocomplete popover, and Preview toggle (optional side-by-side split on wide iPad/Mac screens) supporting interactive checkboxes, syntax-highlighted code blocks, GFM tables, local images/SVG, and clickable `[[wikilinks]]` to both Markdown and Handwritten notes.

## 3. First-Run, Empty, Error, and Conflict States
- **First launch (no vault connected):** Clear welcome screen with **Open Existing Folder** and **Create New Vault Folder**, explaining plainly that notes stay as regular files you own (works with iCloud Drive or any Obsidian folder).
- **Empty folder:** Clear empty state with direct primary actions (**New Handwritten Note**, **New Markdown Note**), never a bare empty screen.
- **Plain-language copy:** Never display technical terms (`UniFFI`, `FTS5`, `VNRecognizeTextRequest`, `security-scoped bookmark`, `PKDrawing`) in UI labels, alerts, or empty states.
- **Honest error recovery:**
  - Vault folder permission expired -> show a clear **Reconnect Vault Folder** action while keeping any unsaved open draft intact.
  - Save failure -> keep draft intact, show what failed plainly, offer **Retry** or **Save Copy**.
- **Autosave and conflict safety:**
  - Debounced atomic autosave (~1.5s after idle + on note switch + on app background).
  - If an external edit (e.g., iCloud Drive sync from Mac/Obsidian) updates the currently open dirty note, never overwrite active strokes or edits silently; display a calm non-blocking banner with **Keep Mine**, **Load Updated**, and **Save Both (Duplicate)**.
- **Proportional destructive confirmations:**
  - Deleting a note uses Trash or confirms with its exact title.
  - Deleting a non-empty folder displays the exact number of notes inside before confirming.
- **Typography:** Never emit em-dashes (U+2014) or en-dashes (U+2013) in any user-facing copy.
