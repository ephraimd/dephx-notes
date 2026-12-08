<p align="center">
  <img src="design/brand/app-icon.png" width="128" height="128" alt="Dephx Notes icon: an olive branch whittled into a pen, writing a line">
</p>

<h1 align="center">Dephx Notes</h1>

<p align="center">
  Handwritten notes for iPad that stay yours: plain files in a folder you choose,<br>
  no account, no subscription, nothing locked away.
</p>

---

Dephx Notes is for people who think with a pencil. You write on smooth, paper-like pages
with Apple Pencil, organize them into folders the way you would in Apple Notes, and every note
is saved as ordinary files in a folder you pick. You can see them in the Files app, back them
up however you like, and keep them even if you stop using the app.

## What you can do today

- **Write by hand** with every Apple Pencil tool: pen, monoline, fountain pen, pencil, marker,
  crayon and watercolor, plus erasers, lasso, ruler and colors. It is the same tool palette
  Apple Notes uses, including Pencil double-tap and squeeze.
- **Keep writing down the page.** Each note is one long page that grows as you write, so you
  never have to stop at the bottom of a sheet.
- **Pick your paper:** blank, lines, grid or dots, in three sizes. Change it on any note at
  any time, and set the paper new notes start with.
- **Organize with folders and subfolders.** Create, rename and nest folders, and move notes
  between them from a menu or by dragging.
- **Browse your way:** a grid of page previews, or a compact list.
- **Undo a delete.** Deleted notes and folders go to Recently Deleted, where you can restore
  them.
- **Choose a color.** Olive by default, or Ink Blue, Graphite or Clay. Your notes and paper
  never change color.
- **Light and Dark Mode**, on any iPad that runs iPadOS 18 or later.

## Your notes are plain files

When you first open the app, you choose where your notes live:

- **Choose a Folder:** any folder in iCloud Drive (or another place in the Files app), so
  the same notes can be reached from your other devices.
- **Keep Notes on This iPad:** the "Dephx Notes" folder under On My iPad.

Inside that folder, every note is a regular Markdown (`.md`) file, named after the note, in
the folders you made. The handwriting itself is kept next to it in a hidden `.dephx` folder,
including a picture of the page that any Markdown app can show. Files the app did not create
are never changed, and nothing is ever deleted outright: deletes go to a trash folder you can
open from the Files app.

The full file format is documented in [docs/vault-format.md](docs/vault-format.md). It is the
same format future Mac, Android, Windows and Linux versions will read, so a note written on
your iPad today will open there too.

## Install it on your iPad

Dephx Notes is not on the App Store yet. Until it is, you can install it yourself for free
using a Mac.

**You need:** a Mac with [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or later,
a free Apple Account, an iPad on iPadOS 18 or later, and a cable.

1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`),
   then get the code and create the Xcode project:

   ```bash
   git clone https://github.com/ephraimd/dephx-notes.git
   cd dephx-notes/apple
   xcodegen generate
   open DephxNotes.xcodeproj
   ```

2. In Xcode, select the **DephxNotes** target, open **Signing & Capabilities**, and choose
   your Personal Team (sign in under Xcode > Settings > Accounts if it is not listed).
   If Xcode says the bundle identifier is taken, change `com.dephx.notes` to something of
   your own, such as `com.yourname.dephxnotes`.
3. Connect your iPad, unlock it, and tap **Trust** if it asks. On the iPad, turn on
   **Developer Mode** in Settings > Privacy & Security, and restart when asked.
4. Choose your iPad at the top of the Xcode window and press **Run**.
5. The first time, the iPad will say the developer is not trusted. Open
   **Settings > General > VPN & Device Management**, tap your Apple Account under
   Developer App, then tap **Trust**. Open Dephx Notes again.

**Good to know:** with a free Apple Account, apps you install this way stop opening after
7 days. Your notes are not affected. Connect the iPad and press **Run** again to renew it for
another 7 days. A paid Apple Developer membership extends this to a year.

To skip the cable and Xcode after the first install, `skills/reinstall-ipad/reinstall.sh` renews
it for you: `now` renews at once, and `schedule-on` checks once a day and renews when 3 days
are left, with a Mac notification whenever it renews or fails (`schedule-off` stops it). The steps, written so
you can also hand them to an AI agent, are in
[skills/reinstall-ipad/SKILL.md](skills/reinstall-ipad/SKILL.md).

## For developers

The project is pure Swift: SwiftUI for the app, PencilKit for the ink, and no third-party
dependencies.

```
apple/
  project.yml      XcodeGen spec for the app (the .xcodeproj is generated, not committed)
  DephxKit/        Swift package: the file format, saving, folders and trash. Tested on the Mac.
  DephxNotes/      The iPad app: library, folders, writing page, settings.
docs/
  vault-format.md  The on-disk format every version of the app agrees on.
  fixtures/        Sample notes every implementation must read the same way.
scripts/brand/     Draws the logo and app icons from code (scripts/brand/build.sh).
```

Run the tests:

```bash
swift test --package-path apple/DephxKit
```

Build for the iPad simulator:

```bash
cd apple && xcodegen generate
xcodebuild -project DephxNotes.xcodeproj -scheme DephxNotes \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' build
```

A few rules the code keeps, which changes should keep too:

- Writing must stay smooth: one canvas per note, and saving, previews and thumbnails never run
  on the main thread.
- Never lose or overwrite someone's files: writes are atomic, files the app did not create are
  left alone, and deletes move to the trash folder.
- Any change to the file format bumps `schema_version` and updates `docs/vault-format.md`.

## What's next

- **Next update:** paste text onto a page, select handwriting and copy it as text (recognized
  on the iPad, nothing sent anywhere), copy as image, export to PDF, PNG and SVG, and search
  across titles and handwriting.
- **Later:** typed Markdown notes with `[[links]]`, backlinks and tags, then Mac, Android,
  Windows and Linux apps that open the same folder.

## License

Dephx Notes was built by **Adedamola Daniel** and is a product of
**Yconsoft Technologies**. Copyright (c) 2026 Yconsoft Technologies. All rights reserved.

You are free to install and use it, change it for yourself, and share it at no charge. You may
not copy, sell or reproduce it, or any part of it, for commercial purposes, or use its name and
logo for another product, without written permission from Yconsoft Technologies. The notes you
write are yours. See [LICENSE](LICENSE) for the full terms.
