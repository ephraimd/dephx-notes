# Dephx Notes Vault Format (schema_version 1)

This is the contract every Dephx Notes app (iPad today; Mac, Android, Windows and Linux later) reads and writes. If you change it, bump `schema_version` and update this file in the same commit. Adding any new field counts as a change: older apps drop fields they do not know, so a new field without a version bump would be erased by an older app's next save. The bump makes older apps open the note read-only instead.

Sample notes and their expected outputs live in `docs/fixtures/`. Every implementation must read them identically.

## Layout

```
<vault>/
├── Work/
│   ├── Sprint Ideas.md              # handwritten note companion (the note's title is the file name)
│   └── Sub/
│       └── Whiteboard.md
├── Something from Obsidian.md       # not created by Dephx: never read into, never modified
└── .dephx/
    ├── README.md                    # short pointer to this format, written by the app
    ├── trash/                       # deleted notes and folders, recoverable from the Files app
    │   └── 20261207-191500-Sprint Ideas.md
    └── notes/
        └── <note-uuid>/
            ├── strokes.json         # canonical ink, text boxes, paper (cross-OS source of truth)
            ├── drawing.pkdrawing    # Apple PencilKit cache, used only when its hash matches
            ├── drawing.meta.json    # {"pkdrawing_sha256": "<hex>", "strokes_sha256": "<hex>"}
            └── preview.svg          # vector preview for viewers without the app
```

- `.dephx/` exists only at the vault root. Moving or renaming a note moves only its `.md` file; the note's `id` links it to its sidecar folder.
- A note is any `.md` file whose frontmatter has `type: handwritten` and an `id`. Every other file is user data the app leaves alone.
- Deleting moves the `.md` (or the whole folder) into `.dephx/trash/` with a timestamp prefix. Sidecar folders stay in `.dephx/notes/`, so moving the `.md` back restores the note completely.
- Device caches (gallery thumbnails) live in the OS caches directory, never in the vault.
- iCloud may show not-yet-downloaded files as `.<name>.icloud` placeholders; apps must treat them as the file `<name>` and request a download before reading.

## Companion `.md`

```markdown
---
id: 9f41e8c0-7a2b-4d19-8b33-112233445566
type: handwritten
paper: lined
created: 2026-12-07T09:00:00Z
updated: 2026-12-07T09:20:00Z
---

# Sprint Ideas

![Handwriting](../.dephx/notes/9f41e8c0-7a2b-4d19-8b33-112233445566/preview.svg)

<!-- dephx:pasted-text:start -->
Text boxes from the page, top to bottom, separated by blank lines.
<!-- dephx:pasted-text:end -->

<!-- dephx:recognized-text:start -->
Handwriting recognized on-device, used for search and plain-text export.
<!-- dephx:recognized-text:end -->
```

- The app owns `id`, `type`, `paper`, `created`, `updated`, the first `# ` heading, the preview image line, and the text between the markers. It preserves every other frontmatter key and any text outside the markers.
- The preview path is relative to the note's folder (`../` once per folder level).

## `strokes.json`

```json
{
  "schema_version": 1,
  "note_id": "9f41e8c0-7a2b-4d19-8b33-112233445566",
  "paper": {
    "style": "lined",
    "density": "medium",
    "line_spacing_pt": 32.0,
    "canvas_width_pt": 820.0,
    "canvas_height_pt": 2048.0
  },
  "strokes": [
    {
      "tool": "fountain_pen",
      "ink_identifier": "com.apple.ink.fountainpen",
      "color_rgba": [0.1, 0.1, 0.12, 1.0],
      "base_width_pt": 2.5,
      "transform": [1, 0, 0, 1, 0, 0],
      "random_seed": 1234567,
      "points": [
        [120.5, 240.0, 0.45, 1.12, 0.34, 2.4, 0.000, 2.4, 1.0, 1.0, 0.0]
      ]
    }
  ],
  "text_boxes": [
    {
      "id": "6f1c...",
      "x": 140.0, "y": 520.0, "width": 420.0, "height": 88.0,
      "text": "Pasted paragraph",
      "font_size_pt": 17.0
    }
  ]
}
```

| Field | Meaning |
|---|---|
| `paper.style` | `blank`, `lined`, `grid`, `dotted` |
| `paper.density` | `narrow`, `medium`, `wide` (grid and dotted show these as small, medium, large) |
| `paper.line_spacing_pt` | exact spacing, so every OS draws identical paper (0 for blank) |
| `paper.canvas_width_pt` | logical page width; the page is scaled to fit the screen width |
| `paper.canvas_height_pt` | informational: content height at last save |
| `tool` | `pen`, `monoline`, `fountain_pen`, `watercolor`, `pencil`, `marker`, `crayon`, `reed`, or `other` |
| `ink_identifier` | the platform's raw ink id; lets unknown future inks round-trip on the same platform |
| `color_rgba` | sRGB, light appearance, 0..1 |
| `base_width_pt` | average point width, a hint for simple renderers |
| `transform` | affine `[a, b, c, d, tx, ty]` applied to all points (lasso moves set this) |
| `random_seed` | texture seed for pencil and crayon |
| `points[i]` | `[x, y, force, altitude, azimuth, width, time_offset_sec, height, opacity, secondary_scale, threshold]` in page points, before `transform`. Readers accept 7 or more elements; missing trailing values default to `height = width`, `opacity = 1`, `secondary_scale = 1`, `threshold = 0` |

Pixel-eraser partial strokes are written as separate visible sub-strokes. Text box coordinates are page points. Writers round point values to keep files small: x, y, width and height to 2 decimals, the rest to 3.

## Reopening rules

1. Read `strokes.json`. If it is missing, an Apple app may fall back to a `.pkdrawing` if one exists. If neither is there yet, the ink has not finished syncing: wait for it and never open the note as a blank editable page, because saving that page would replace the real ink when it arrives. If `strokes.json` exists but cannot be read, open the note read-only so it is never overwritten (never crash).
2. On Apple platforms, load `drawing.pkdrawing` (exact) only when `drawing.meta.json` has `strokes_sha256` equal to the SHA-256 of the current `strokes.json` bytes **and** `pkdrawing_sha256` equal to the SHA-256 of the current `.pkdrawing` bytes. Sync can deliver the files in any order, so both checks are needed. A meta file without `pkdrawing_sha256` (written before it was added) counts as stale. Otherwise rebuild the drawing from `strokes.json`.
3. Any app that edits ink must rewrite `strokes.json`. If it cannot write a `.pkdrawing`, it must delete `drawing.meta.json` (or leave it stale), which makes Apple apps rebuild from `strokes.json`.
4. A newer `schema_version` than the app understands must open read-only, never be overwritten.
5. Writers save in this order: `strokes.json`, `drawing.pkdrawing`, `drawing.meta.json`, `preview.svg`, companion `.md`. The meta file comes after the cache it vouches for, so an interrupted save only ever leaves a stale cache, which rule 2 rebuilds.
6. A writer never creates or replaces the companion `.md` of an existing note. If it is missing (renamed or moved elsewhere) or cannot be read, the save stops before writing anything.
7. Two `.md` files with the same `id` (for example a copy made in the Files app) must not share ink. An app that finds a duplicate gives one of them a new `id` and copies the sidecar folder to match.
