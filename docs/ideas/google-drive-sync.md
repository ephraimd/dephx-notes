# Future Idea: Google Drive Sync

**Status:** Parked for later (not in v1 or v1.1).

## Why it matters later
Google Drive works across iPad, Mac, Android tablets, Windows, and Linux (unlike iCloud Drive, which does not sync natively on Android).

## Key technical realities (verified Dec 2026)
- **System folder picker limitation:** Apple's Files folder picker (`UIDocumentPickerViewController` / `.fileImporter` with `.folder`) greys out Google Drive because Google's iOS File Provider does not expose full directory-picking access. Sync must talk directly to the Google Drive REST API v3 from inside the app.
- **Zero-cost personal OAuth setup:** Uses a free personal Google Cloud project with native iOS OAuth 2.0 + PKCE (`ASWebAuthenticationSession`), refresh tokens stored in the iOS Keychain, and narrow `drive.file` scope (so Dephx Notes can only access the folder and files it creates itself).
- **Avoiding 7-day Google sign-out:** Set the Google Cloud OAuth consent screen publishing status to "In Production" (still free, no paid verification needed for personal use; the owner taps through the one-time "unverified app" screen on their own device).
- **Upload cadence (owner preference):** Always save locally first so writing stays instant and works offline. Upload to Google Drive **only when a note is closed** (and when the app moves to the background or screen locks so finished notes are not left behind), never during active writing.
- **Format reuse:** Syncs the exact same vault layout documented in `docs/vault-format.md` (`strokes.json`, `preview.svg`, companion `.md`, folders, and `.dephx/trash/`), using existing hash checks and copy-on-conflict safety.

## Open decision when we revisit this
1. **Automatic one-way backup to Google Drive** (iPad stays authoritative; mirror up on note close, with manual restore on a new device), or
2. **Full two-way sync** (changes flow both ways across iPad, Android, and desktop with safe copy-on-conflict).
