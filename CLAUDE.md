# Dephx Notes - Project Guide for Claude

## Vision

Dephx Notes is a personal, local-first, zero-subscription note-taking app that combines:

1. **Apple Notes-grade handwriting on iPad:** ultra-smooth, paper-like Apple Pencil writing (`PKCanvasView` + full `PKToolPicker`) on continuous vertical paper with Apple Notes-style **Lines & Grids**, an Apple Notes-style **folder Grid (gallery)**, pasting normal text onto handwritten pages, and selecting part or all of the handwriting to **Copy as Text** on-device.
2. **Obsidian's structure, ownership, and export simplicity:** nested folders and subfolders, plain-text note titles, and plain files on disk that export without extra software. (Markdown notes, `[[wikilinks]]`, backlinks and tags arrive in v2.)
3. **Cross-OS future:** the on-disk vault format (especially `strokes.json`) is the contract that lets future Mac, Android (Kotlin + Jetpack Ink), and Windows/Linux versions reopen and edit every note written on the iPad.

## Current phase: v1 (handwriting-first, iPad-only, pure Swift)

Read section 0 of the spec first. It is the v1 scope and overrides the rest of the spec where they differ.

- **Design spec:** `docs/superpowers/specs/2026-12-07-dephx-notes-design.md` (section 0 = v1 scope)
- **v1 plan (active):** `docs/superpowers/plans/2026-12-07-00-v1-handwriting-ipad.md`
- **Vault format contract:** `docs/vault-format.md`
- **Deferred plans (v2+, do not execute yet):** `docs/superpowers/plans/2026-12-07-01-dephx-core-rust.md`, `-02-apple-vault-gallery-markdown.md`, `-03-handwriting-ocr-export.md`

Modular rules in `.claude/rules/` apply automatically.

## Repository layout (v1)

```
dephx-notes/
├── CLAUDE.md
├── .claude/rules/                 # architecture-and-sdk.md, ui-and-ux.md
├── docs/
│   ├── vault-format.md            # the cross-OS file format contract
│   └── superpowers/{specs,plans}/
└── apple/
    ├── project.yml                # XcodeGen spec -> DephxNotes.xcodeproj (generated, not committed)
    ├── DephxKit/                  # Swift package: format, ink bridge, vault, OCR, export. Tested on the Mac host.
    └── DephxNotes/                # iPad app target: SwiftUI shell, gallery, canvas, sheets
```

## Commands

- Logic tests (fast, run on the Mac host): `swift test --package-path apple/DephxKit`
- Generate the Xcode project: `cd apple && xcodegen generate`
- Build the iPad app for the simulator: `xcodebuild -project apple/DephxNotes.xcodeproj -scheme DephxNotes -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' build` (the M4 simulator only has iOS 18.0; add `,OS=18.0` with the M4 to test the iPadOS 18 path)
- Install on a real iPad: open `apple/DephxNotes.xcodeproj` in Xcode, pick your Personal Team under Signing, choose the iPad, Run. Free-account installs expire after 7 days; Run again to refresh. Notes are unaffected.
- Renew or reinstall on the iPad, check its expiry, or turn the automatic renewal on or off: follow `skills/reinstall-ipad/SKILL.md` (`skills/reinstall-ipad/reinstall.sh now | status | schedule-on | schedule-off`).

## Non-negotiable constraints

- **\$0 budget / free Apple ID:** no paid Developer Program, no iCloud/CloudKit container entitlements, no paid SDKs or services. The vault is a user-picked folder plus a security-scoped bookmark.
- **Verified SDK facts (Xcode 26.1.1):** `PKStrokeRecognizer` does not exist; use Vision `VNRecognizeTextRequest` (`.accurate`). Do not use `PaperKit` (opaque format). `PKCanvasView` is UIKit-only.
- **Writing performance:** exactly one `PKCanvasView` per note, never nested in another scroll view. Grow the canvas only after a stroke ends. Saving, JSON, SVG, OCR and thumbnails never run on the main thread.
- **Reopening layer:** every save writes `strokes.json` (canonical), `drawing.pkdrawing` + `drawing.meta.json` (hash-validated cache), `preview.svg`, and the companion `.md`. Opening falls back to `strokes.json` whenever the cache is missing or stale. Never change the format without bumping `schema_version` and updating `docs/vault-format.md`.
- **Never destroy user files:** never modify `.md` files the app did not create; deletes move to `<vault>/.dephx/trash/`. Caches (thumbnails) live in the OS caches directory, never in the vault.

## Engineering standards

- TDD for everything in `DephxKit`. A build is not verification: run the tests, run the app, and say plainly what was not verified (Apple Pencil feel needs a physical iPad).
- Atomic, coordinated file writes (`NSFileCoordinator` + `.atomic`).
- Plain-language UI copy; never show internal terms (`PKDrawing`, `strokes.json`, `bookmark`, `OCR`) to the user.
- Never use em-dashes (U+2014) or en-dashes (U+2013) in code, comments, docs, commits or UI copy.
- Stage files explicitly (never `git add -A`), commit messages explain why, never force-push.
