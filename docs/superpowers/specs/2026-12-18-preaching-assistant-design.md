# Preaching Assistant - Design Specification

**Date:** 2026-12-18
**Status:** Approved (2026-12-18; explicit Pause / Listen button distinct from Hold)
**Project Size:** Full feature project (within Dephx Notes iPadOS)

---

## 1. Intent and Why

When preaching a sermon from handwritten notes on an iPad, a preacher often speaks a truth, quotes one or more partial verses, or makes a theological claim and immediately wants:
1. The exact Bible verse reference(s) and verified wording for what was just quoted or taught.
2. Context on each verse explaining *why* it was chosen and which exact part of the sermon triggered it.
3. Closely related supporting verses ("comparing Scripture with Scripture"), each with brief context explaining how it strengthens the point.
4. The prophetic, shadow-to-fulfillment root (for example, hearing "the strength of sin is the law," surfacing 1 Corinthians 15:56 alongside Romans 7:7-8 and Romans 5:13-14, and tracing the thread back to Genesis 2:17 where God's command to Adam brought death under the law).
5. Fast access to copyrighted translations such as AMPC, NIV, or The Passion Translation (TPT) via a searchable translation dropdown or spoken request, without leaving the sermon workflow.

The Preaching Assistant adds a calm, glanceable, voice-aware assistant right inside Dephx Notes that can minimize to a floating pill, float as a card over your scrollable handwritten notes, or expand to cover the whole writing area while ministering.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- **Opt-in from the note toolbar (zero clutter on everyday notes):** A clean Preaching Assistant button sits in the note's top toolbar (next to Tools), plus Preaching Assistant settings are reachable from both the app's main Settings screen and inside the assistant card. Regular non-sermon notes stay completely distraction-free until tapped.
- **Three-size responsive floating UI following the user's `AppTheme`:**
  1. **Minimized (Floating Pill):** Small corner pill showing listening status (dot + label/latest reference), leaving the entire writing surface unobstructed.
  2. **Floating Card (Default when opened):** Responsive floating card (~380pt wide on regular/landscape iPad viewports; automatically adapts to a compact bottom-anchored card on narrow Split View / Slide Over / Stage Manager windows `< 760pt` wide) so the scrollable writing page remains visible and usable.
  3. **Expanded Full-Page View:** One-tap expand button stretches the Preaching Assistant cleanly over the whole writing area (larger pulpit-friendly typography, showing multiple main verses comfortably side-by-side or cleanly stacked without cramped scrolling), with one tap to shrink back to the floating card or minimize to the pill.
  - All accent surfaces respect the active `AppTheme` (`Olive`, `Ink Blue`, `Graphite`, `Clay`) across Light and Dark mode.
- **Music-resistant Approach 1 listening pipeline (Nigerian English, zero audio saved):**
  - Captures microphone input via `AVAudioEngine` with Apple Voice Processing enabled (suppressing room reverb and non-voice background hum) plus Apple's on-device `SoundAnalysis` (`SNClassifySoundRequest`) speech-vs-music classifier ahead of `SpeechChunker`. Even when church keyboard/worship music is loud behind the preacher, instrumental music and non-speech noise are filtered locally so only spoken voice chunks go to OpenAI.
  - Spoken chunks (cut on natural ~0.8s speech pauses or every ~8s during continuous speech with ~1s overlap so quotes are never sliced across chunk boundaries) are transcribed via OpenAI's transcription model (`gpt-4o-mini-transcribe` default, optional `gpt-4o-transcribe` in settings) with a Nigerian English and Biblical-vocabulary hint prompt.
  - **Zero audio is ever saved to disk**; audio lives strictly in short temporary memory buffers and is discarded immediately after processing.
- **Smart sermon-aware Scripture intelligence (supports single AND multiple primary verses):**
  - A rolling ~45-second in-memory sermon transcript window (plus the currently displayed verse references) is sent to a fast, high-reasoning OpenAI text model (`gpt-4.1-mini` default, optional `gpt-4.1` in settings, using strict structured JSON output and prompt caching) which decides one of three explicit actions:
    1. `stay_quiet`: Audience remarks ("turn to your neighbor," "say Amen," media instructions), greetings, filler, or reading aloud a verse already displayed on screen. UI stays rock-steady with zero flicker.
    2. `switch_translation`: Spoken request to view a verse in another version (e.g., "let's read that in AMPC version" or "show that in NIV / Passion Translation"), accepting any standard BibleGateway translation code and an optional target verse (defaulting to the currently displayed primary verse).
    3. `new_insight`: Genuine new doctrinal thought, claim, or Scripture quote(s). Returns:
       - `triggered_by`: short verbatim snippet of the preacher's speech that sparked this insight.
       - `primary_verses` (**1 to 3** main Scripture analyses): When a sermon point centers on one anchor verse, returns 1 item (no tabs shown). When a sermon statement genuinely weaves together 2 or 3 main verses (e.g., Isaiah 53:5 + Matthew 8:17, or Habakkuk 2:4 + Hebrews 11:6), returns each as a first-class primary verse. Each primary verse carries:
         - Canonical reference (verified locally against the offline KJV Bible)
         - `why`: concise explanation of why this verse matches what was said
         - `prophetic_angle`: canonical Old/New Testament root reference (also verified locally) + concise 2-to-3-sentence shadow-to-fulfillment explanation
         - `supporting_verses` (up to 2): canonical references + concise `why` context on each ("comparing Scripture with Scripture")
       - In **Floating Card** mode, multiple primary verses appear as a clean tappable tab strip right below the "Heard in your sermon" quote (`[ 1. Isa 53:5 ] [ 2. Matt 8:17 ]`) so the preacher switches cleanly with one tap and zero endless scrolling. In **Expanded Full-Page** mode, all primary verses display comfortably with generous pulpit typography.
- **Verified offline KJV Bible (zero AI misquotes):** Bundle the public-domain 66-book **KJV** (King James Version, plain verse text stripped of section headings/footnotes, ~1.5 MB compressed) directly inside `DephxKit` so `swift test` and `skills/reinstall-ipad/reinstall.sh` work 100% self-contained offline. Every AI-returned reference is resolved against the local KJV store; invalid or hallucinated references are rejected before display.
- **Searchable translation dropdown + official in-app BibleGateway sheet:**
  - Every verse card shows a tappable translation button (`KJV ▾`) that opens a **searchable translation dropdown** listing **KJV (Offline)** plus pinned favorites (`AMPC`, `NIV`, `TPT`, `NKJV`, `NLT`, `ESV`, `AMP`, `MSG`, `CSB`, `NASB`) and dozens more searchable BibleGateway translations by name or abbreviation.
  - Choosing `KJV` renders instantly offline inside the card. Choosing any copyrighted translation opens BibleGateway's official live passage page (`https://www.biblegateway.com/passage/?search=...&version=...`) in Apple's native in-app Safari sheet (`SFSafariViewController`) with full readable width and a single-tap **Done** button back to the notes. Voice-triggered translation requests open that same sheet.
- **Pulpit state-machine safeguards:**
  - **Pause / Listen button (stops mic completely):** Prominent button in the header (`Pause` while listening, `Listen` while paused) that completely stops microphone capture and network calls whenever the preacher does not want the assistant listening at all.
  - **Hold (Freeze) mode:** Separate button that keeps listening quietly in the background while locking the current insight on screen so reading aloud is never interrupted. Incoming `new_insight` updates queue quietly behind a calm "New insight ready - Show" strip instead of replacing the card. Voice `switch_translation` requests STILL work for the held verse (so you can hold a verse and say "let's read that in AMPC").
  - **While BibleGateway sheet is open:** Incoming `new_insight` updates queue quietly behind the same strip rather than dismissing the BibleGateway sheet mid-reading.
  - **Minimized pill while listening:** Minimizing (`X`) keeps listening active quietly in the background (updating the floating pill badge with the latest reference) without auto-popping the card open unasked; tapping **Pause** stops the mic.
  - **Session persistence across notes:** `PreachingSession` (including the last 15 sermon insights) is owned by `AppModel`, so switching between two handwritten sermon notes mid-message preserves your verse history. Moving Dephx Notes to the background stops the microphone immediately (no background-audio entitlement needed).
- **Keychain-only secret storage:** The OpenAI API key is entered once in Settings and stored strictly in the iOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), which survives 7-day in-place renewals on the same bundle ID and team ID. No API key is ever written to git or baked into app bundles.

### Non-Goals
- Recording, saving, or exporting sermon audio or full sermon transcripts.
- Spoken voice output (TTS) from the assistant.
- Bundling BSB or any copyrighted Bible translation (NIV, AMPC, TPT, NKJV, NLT), or scraping BibleGateway HTML.
- Background audio recording while Dephx Notes is closed or another app is in front (`UIBackgroundModes: audio` is deliberately omitted).
- Modifying the Dephx Notes `.dephx` vault file format (`docs/vault-format.md` stays untouched).

### Anti-Goals (Failure Conditions)
- Flickering or replacing a Bible verse while the preacher is reading it out loud.
- Sending continuous non-stop audio to OpenAI during loud instrumental keyboard music or worship singing.
- Displaying AI-hallucinated verse numbers or altered Scripture wording instead of verified local KJV text.
- Interfering with Apple Pencil smoothness, `PKToolPicker` visibility, or page scrolling.
- Clipping controls off-screen when resized in Split View, Slide Over, or narrow Stage Manager windows.
- Leaking API keys into git, logs, or crash reports, or leaking internal technical words into UI text.

---

## 3. Constraints

- **Platform:** iPadOS 18.0+ (matching `apple/project.yml`), zero third-party Swift packages (`AVFoundation`, `SoundAnalysis`, `Security`, `SafariServices`, `URLSession`, `Compression`, `SwiftUI`).
- **Permissions:** Add `NSMicrophoneUsageDescription` in `apple/project.yml` -> `Info.plist` with plain-language copy explaining that the microphone listens live for Scripture suggestions and never saves audio.
- **Budget:** \$0 monthly subscription; owner's pay-as-you-go OpenAI API credit (~$0.20-$0.35 per active preaching hour).
- **Copy and repo rules:** Must pass `CopyRulesTests` (zero em-dashes or en-dashes anywhere; no forbidden internal words in user-facing UI strings).
- **Self-contained builds:** Bundled KJV dataset is committed inside `apple/DephxKit` resources (~1.5 MB compressed) so both `swift test` and `skills/reinstall-ipad/reinstall.sh` (which builds via `git archive`) work cleanly offline.

---

## 4. Approaches Considered

### Approach 1: On-Device Voice Processing + Speech-vs-Music Filter + OpenAI Transcription + OpenAI Text Scripture Reasoner + Bundled KJV + BibleGateway Sheet (Selected)
- **Pros:** Handles Nigerian English accents and Biblical names well; filters loud church keyboard/worship music locally before sending audio; deepest canonical/prophetic reasoning; ~$0.20-$0.35/hr; zero hallucinated verse text; searchable BibleGateway translations via native Safari sheet.
- **Tradeoff:** ~2-3s latency after a sentence ends; requires internet connection for live AI and BibleGateway (KJV lookups remain instant offline).

### Approach 2: Apple `SFSpeechRecognizer` + OpenAI Text Reasoner (Rejected)
- **Tradeoff:** Lower cost, but no dedicated Nigerian English model and noticeably weaker accuracy on West African accents, church reverb, and Old Testament names.

### Approach 3: OpenAI Continuous Realtime Audio API (Rejected)
- **Tradeoff:** Slightly lower latency (~1-1.5s), but 5-10x higher cost ($1.20-$2.50+/hr) and weaker deep prophetic/typological reasoning on lighter live-audio models.

---

## 5. Architecture and Boundaries

### Module Split

1. **In `DephxKit` (new `Scripture/` and `Preaching/` folders - pure Swift, tested fast on macOS via `swift test`):**
   - **`BibleStore`**: Loads the bundled compressed 66-book plain-text `KJV` resource from `Bundle.module`, parses canonical references (`1 Corinthians 15:56`, `Romans 7:7-8`, `Genesis 2:17`, common book abbreviations), and returns exact verified verse text (or `nil` for invalid references so hallucinated citations never render).
   - **`BibleTranslationCatalog`**: Searchable catalog of Bible translations (`KJV` marked offline, plus pinned popular BibleGateway versions `AMPC`, `NIV`, `TPT`, `NKJV`, `NLT`, `ESV`, `AMP`, `MSG`, `CSB`, `NASB` and full searchable list) + `BibleGatewayURL.url(reference:versionCode:)`.
   - **`SpeechChunker`**: Pure state machine accepting 16kHz mono PCM audio frames paired with an `isSpeech: Bool` signal (supplied by on-device `SoundAnalysis` on iPadOS, or synthetic flags in unit tests). Opens a chunk on sustained speech, flushes on ~0.8s non-speech pause or ~8s max length with ~1s rolling overlap, drops sub-1s bursts (coughs/claps), and encodes WAV bytes strictly in memory.
   - **`SermonWindow`**: Rolling ~45-second transcript ring buffer plus active displayed verse references so the reasoner knows what the preacher is already reading.
   - **`OpenAIScriptureClient`**: `URLSession`-injectable client calling OpenAI `/v1/audio/transcriptions` (Nigerian English + Biblical names hint) and `/v1/responses` (or `/v1/chat/completions` with strict `json_schema` structured output supporting `stay_quiet`, `switch_translation`, and `new_insight` with `primary_verses` array of 1 to 3 items).
   - **`PreachingSession`**: `@MainActor @Observable` coordinator (owned by `AppModel` so it survives switching between notes mid-sermon) managing listening state, Hold/queue state, BibleGateway presentation request, 15-item history, multi-primary-verse active tab index, and plain-language status/error states.

2. **In `DephxNotes` (new `Preaching/` folder):**
   - **`KeychainSecretStore`**: Native `Security.framework` wrapper storing/reading/deleting the OpenAI key (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
   - **`LiveAudioCapture`**: `AVAudioEngine` capture at 16kHz mono with Voice Processing enabled (`setVoiceProcessingEnabled(true)`) + `SoundAnalysis` (`SNClassifySoundRequest` v1) classifying live audio into speech vs music/singing/noise so loud background keyboard music does not trigger false chunks. Handles microphone permission, route changes, audio interruptions, and immediate stop on app backgrounding.
   - **`PreachingAssistantOverlay`**: Sibling layer over `CanvasView` in `NoteScreen` (zero nested scroll views; hit-testing strictly bounded to the pill/card; touches outside pass straight to `PKCanvasView`):
     - **Toolbar trigger:** Compact Preaching Assistant button in `NoteScreen`'s top trailing toolbar beside Tools (active tint when open or listening).
     - **Three display states:** `.minimized` (corner floating pill), `.floating` (~380pt floating card on wide screens, adapting smoothly to a compact bottom sheet on narrow screens `< 760pt` in Split View / Slide Over), and `.expanded` (full writing-area pulpit view with larger text and one-tap shrink button).
     - **Multi-verse navigation:** Single primary verse renders directly with zero tab chrome; 2 or 3 primary verses show crisp tappable tabs in floating mode and generous stacked/grid readability in expanded mode.
     - **Translation dropdown:** Searchable popover/sheet on every verse (`KJV ▾`) with pinned favorites (`KJV`, `AMPC`, `NIV`, `TPT`, `NKJV`, `NLT`, `ESV`) and instant search across all BibleGateway versions.
   - **`BibleGatewaySheet`**: Native `SFSafariViewController` wrapper presenting the official BibleGateway passage page cleanly with a single **Done** button (keeping `PreachingSession` queued safely while open).
   - **`PreachingSettingsView`**: Reachable from both the app's main `SettingsView` and inside the Preaching Assistant card (OpenAI key in Keychain, Always show Prophetic Root toggle, Voice-triggered BibleGateway toggle, Fast vs Deeper Thinking model preset, default BibleGateway favorite translations).

---

## 6. UI Craft, UX States, and Safety Rules

- **Theme consistency:** All accent controls use SwiftUI `.tint` / `AppTheme` so switching Olive, Ink Blue, Graphite, or Clay updates the Preaching Assistant immediately while keeping paper and ink untouched.
- **Zero Apple Pencil interference:** Opening/minimizing the card never steals `PKCanvasView` focus except when typing in Settings or translation search (restoring focus via `commands.focusPage()` on dismissal).
- **Honest plain-language states:** Clear guidance for missing OpenAI key, denied microphone permission (button to open iPad Settings), offline/network error, invalid key, or empty OpenAI credit balance, always keeping the last displayed Scripture card visible and readable!
- **Copy rules:** Every user-facing string obeys `CopyRulesTests` (plain everyday words, zero em-dashes/en-dashes).

---

## 7. Ownership of Decisions

### Fixed by User
- **Approach 1:** On-device voice filtering + OpenAI transcription (Nigerian English) + OpenAI Scripture reasoning + offline Bible verification.
- **Toolbar opt-in + 3-size Floating UI:** Triggered from the note top bar (keeping normal notes clutter-free), collapses to a floating pill, expands to a responsive floating card (adapting to smaller Split View / Stage Manager windows) following `AppTheme` accent colors, and expands full-screen over the writing area when ministering (with one-tap shrink back).
- **Loud background music handling:** Voice Processing + on-device speech-vs-music filtering (`SoundAnalysis`) so church keyboard music behind the voice does not trigger false listens.
- **Multiple primary verses:** Supports 1 to 3 primary verses per sermon thought, each with its own context (`why`), prophetic root, and supporting verses ("comparing Scripture with Scripture"), shown cleanly with tabs in floating mode and generously in full-page mode.
- **Offline KJV only + searchable BibleGateway dropdown:** Bundle KJV offline; tap `KJV ▾` (or ask by voice) to search and open AMPC, NIV, TPT, or other translations via BibleGateway.
- **Privacy:** Zero audio saved to disk.

### My Calls (For User Check Before Approval)
1. **BibleGateway opens in Apple's native in-app browser sheet (`SFSafariViewController`):** Keeps BibleGateway's official page crisp and readable from the pulpit (rather than squeezed into a narrow floating card), with one tap on **Done** returning straight to your card.
2. **Keychain-only API key (no build-time seed file):** Because your 7-day renewal script builds from committed git history and in-place renewals preserve Apple Keychain items automatically, entering your OpenAI key once in Preaching Assistant Settings is simpler and keeps your key 100% out of build files and git.
3. **Calm pulpit state rules:** While **Hold** is on, new sermon thoughts queue behind a subtle "Show now" strip while voice translation requests ("open in AMPC") still work for the held verse. While BibleGateway is open, new thoughts also queue quietly so the passage you are reading is never closed on you. Minimizing (`X`) keeps listening quietly in the pill without auto-expanding the card.
4. **History survives switching notes; mic stops on background:** Your 15-item sermon history stays alive if you switch between two handwritten notes mid-sermon, while leaving Dephx Notes to another app stops the microphone immediately.
5. **Committed compressed KJV resource (~1.5 MB):** Plain 66-book KJV verse text bundled inside `DephxKit` so automated tests and 7-day renewals work offline with zero external fetches.
6. **Two model presets in Settings:** Default **Fast** (`gpt-4o-mini-transcribe` + `gpt-4.1-mini`, ~2-3s, ~$0.25/hr) and optional **Deeper Thinking** (`gpt-4o-transcribe` + `gpt-4.1`).

### Left to the Builder
- Exact compressed KJV file format (e.g., LZFSE/zlib JSON or SQLite resource) and book-name alias parser inside `DephxKit`.
- Exact `SoundAnalysis` speech confidence thresholds, overlap window tuning, and WAV frame encoder.
- Exact floating card corner-snap drag behavior and compact Split View breakpoints.
- Unit tests covering `BibleStore`, `BibleTranslationCatalog`, `SpeechChunker`, `SermonWindow`, `OpenAIScriptureClient` (mocked HTTP), and `PreachingSession` state transitions.
