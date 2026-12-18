# Preaching Assistant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a voice-aware Preaching Assistant to Dephx Notes on iPadOS that listens through loud church music without saving audio, transcribes Nigerian English speech via OpenAI, returns structured Scripture-with-Scripture analyses (1 to 3 primary verses, supporting verses, context, and prophetic roots), verifies every verse against a bundled offline KJV Bible, opens AMPC/NIV/TPT via a searchable BibleGateway sheet, and runs inside a responsive 3-size floating UI tinted with the active app theme.

**Architecture:** All pure logic (compressed KJV `BibleStore`, `BibleTranslationCatalog`, `SpeechChunker` PCM/WAV state machine, `SermonWindow`, `OpenAIScriptureClient`, and verified `ScriptureInsight` models) lives in `DephxKit` and is unit tested on macOS via `swift test`. iPadOS-specific hardware and UI (`KeychainSecretStore`, `LiveAudioCapture` with Voice Processing + `SoundAnalysis` speech-vs-music classifier, `PreachingSession` owned by `AppModel`, `PreachingAssistantOverlay`, `BibleGatewaySheet`, `TranslationPickerSheet`, and `PreachingSettingsView`) live in `DephxNotes/Preaching/`.

**Tech Stack:** Swift 6.2 (Swift 5 language mode), SwiftUI, UIKit, AVFoundation, SoundAnalysis, Security (Keychain), SafariServices, URLSession, Compression (zlib), XCTest, XcodeGen. Zero third-party Swift packages.

**Spec:** `docs/superpowers/specs/2026-12-18-preaching-assistant-design.md`

## Global Constraints

- iPadOS 18.0 deployment target, zero third-party packages, zero paid subscriptions (owner's OpenAI pay-as-you-go key stored strictly in iOS Keychain, never committed to git or baked into bundles).
- Zero audio written to disk; audio lives strictly in short temporary memory buffers.
- Never replace a displayed verse while Hold is active or BibleGateway is open (queue behind a calm "Show now" strip).
- Explicit **Pause** / **Listen** button stops the microphone completely; separate **Hold** / **Held** button locks the card while listening quietly.
- Must pass `CopyRulesTests` (zero em-dashes or en-dashes anywhere; zero forbidden internal words in user-facing UI strings).
- Never nest `PKCanvasView` or intercept touches outside the floating pill/card frame.

## Review Focus

1. **Hallucinated or malformed Bible references:** AI returning `Hezekiah 4:2` or `John 25:1` must be rejected by `BibleStore` rather than displayed as verified Scripture (pinned in Task 2).
2. **Loud background music gating:** `SpeechChunker` must drop non-speech frames (`isSpeech == false`), drop sub-1s bursts (coughs/claps), cut long continuous speech at ~8s with ~1s overlap, and produce valid 16kHz mono PCM WAV headers (pinned in Task 3).
3. **Hold / BibleGateway / Minimized state-machine discipline:** Incoming `new_insight` queues while held or reading BibleGateway; `switch_translation` still works while held; `stay_quiet` makes zero UI changes; `Pause` stops audio capture completely (pinned in Task 4 & Task 5).
4. **Multiple primary verses (1 to 3) & responsive window resizing:** Floating mode shows tabs only when `primaryVerses.count > 1`; narrow viewports (`width < 760`) switch to a compact bottom card; expanded mode covers the full writing area with one-tap shrink back (pinned in Task 6).
5. **Secret hygiene:** OpenAI API key is never logged, never stored in UserDefaults, and never committed to git (pinned in Task 5 & final verification).

---

## File Structure

- `apple/DephxKit/Package.swift` - Add `.process("Resources")` to `DephxKit` target.
- `apple/DephxKit/Sources/DephxKit/Resources/kjv.zlib` - Compressed 66-book plain-text public-domain KJV Bible (~1.3 MB).
- `apple/DephxKit/Sources/DephxKit/Scripture/BibleStore.swift` - Loads `kjv.zlib`, parses canonical references and ranges (`1 Corinthians 15:56`, `Romans 7:7-8`, abbreviations), returns verified exact text.
- `apple/DephxKit/Sources/DephxKit/Scripture/BibleTranslationCatalog.swift` - Searchable Bible translation list (KJV offline + BibleGateway versions `AMPC`, `NIV`, `TPT`, `NKJV`, `NLT`, `ESV`, etc.) and official `BibleGatewayURL` builder.
- `apple/DephxKit/Sources/DephxKit/Preaching/PreachingModels.swift` - Verified `ScriptureInsight`, `PrimaryVerseAnalysis`, `SupportingVerseAnalysis`, `PropheticAngle`, `PreachingModelPreset`, `PreachingDecision`.
- `apple/DephxKit/Sources/DephxKit/Preaching/SpeechChunker.swift` - Pure 16kHz PCM chunking state machine with speech gating, pause flush, 8s cap + 1s overlap, WAV encoding.
- `apple/DephxKit/Sources/DephxKit/Preaching/SermonWindow.swift` - Rolling ~45s sermon transcript window + active verse references.
- `apple/DephxKit/Sources/DephxKit/Preaching/OpenAIScriptureClient.swift` - Injectable `URLSession` client for OpenAI transcription (Nigerian English + Biblical names hint) and structured JSON Scripture reasoning.
- `apple/DephxKit/Tests/DephxKitTests/BibleStoreTests.swift`, `SpeechChunkerTests.swift`, `OpenAIScriptureClientTests.swift`.
- `apple/project.yml` - Add `NSMicrophoneUsageDescription`.
- `apple/DephxNotes/Preaching/KeychainSecretStore.swift` - Native `Security` Keychain wrapper for OpenAI key.
- `apple/DephxNotes/Preaching/LiveAudioCapture.swift` - `AVAudioEngine` (Voice Processing enabled) + `SoundAnalysis` speech-vs-music classifier feeding `SpeechChunker`.
- `apple/DephxNotes/Preaching/PreachingSession.swift` - `@MainActor @Observable` session owned by `AppModel` (Pause/Listen, Hold/queue, BibleGateway request, 15-item history, multi-verse active index, plain-language error states).
- `apple/DephxNotes/Preaching/PreachingAssistantOverlay.swift` - 3-size responsive overlay (minimized pill, floating card / compact bottom card, full-page expanded view) styled with `AppTheme`.
- `apple/DephxNotes/Preaching/TranslationPickerSheet.swift` - Searchable translation dropdown on each verse.
- `apple/DephxNotes/Preaching/BibleGatewaySheet.swift` - Native `SFSafariViewController` wrapper for official BibleGateway pages.
- `apple/DephxNotes/Preaching/PreachingSettingsView.swift` - Settings view reachable from both the floating card and `SettingsView`.
- Modify: `apple/DephxNotes/App/AppModel.swift`, `apple/DephxNotes/Note/NoteScreen.swift`, `apple/DephxNotes/Library/SettingsView.swift`.

---

### Task 1: Bundle public-domain KJV resource
- [ ] Download verified public-domain 66-book KJV text, normalize to compact plain JSON (`{"Genesis":{"1":{"1":"In the beginning..."}},...}`), verify exactly 66 books and 31,102 verses, compress with zlib into `apple/DephxKit/Sources/DephxKit/Resources/kjv.zlib`, and wire `.process("Resources")` in `Package.swift`.

### Task 2: `BibleStore` & `BibleTranslationCatalog` (TDD)
- [ ] Write failing tests in `BibleStoreTests.swift` covering exact lookups (`1 Corinthians 15:56`, `Genesis 2:17`, `Romans 7:7-8`, `Psalms 23:1`, `1 Cor 15:56`), rejecting invalid/hallucinated references (`Hezekiah 4:2`, `John 25:1`), searchable translation filtering (`"passion"` -> `TPT`, `"amplified"` -> `AMPC`), and `BibleGatewayURL` encoding.
- [ ] Implement `BibleStore.swift` and `BibleTranslationCatalog.swift`, verify tests pass.

### Task 3: `SpeechChunker`, `SermonWindow`, `PreachingModels` & `OpenAIScriptureClient` (TDD)
- [ ] Write failing tests in `SpeechChunkerTests.swift` and `OpenAIScriptureClientTests.swift` (using mocked `URLProtocol`) covering silence/music gating, sub-1s burst rejection, 8s cap with 1s overlap, valid WAV header, multipart transcription upload, structured JSON decoding for `stay_quiet` / `switch_translation` / `new_insight` (single & multi-primary verses), and rejecting hallucinated verses via `BibleStore`.
- [ ] Implement all four files and verify `swift test --package-path apple/DephxKit` passes 100%.

### Task 4: `KeychainSecretStore`, `LiveAudioCapture` & `PreachingSession`
- [ ] Add `NSMicrophoneUsageDescription` in `apple/project.yml` and regenerate `DephxNotes.xcodeproj`.
- [ ] Implement `KeychainSecretStore.swift`, `LiveAudioCapture.swift` (Voice Processing + `SoundAnalysis` speech-vs-music classifier, immediate stop on pause/background), and `PreachingSession.swift` (owned by `AppModel`).
- [ ] Add `DephxNotesTests/PreachingSessionTests.swift` verifying Pause/Listen, Hold queuing, voice translation switch while held, BibleGateway-open queuing, 15-item history cap, and error states.

### Task 5: 3-Size Responsive Floating UI, Searchable Translation Picker, BibleGateway Sheet & Settings
- [ ] Implement `PreachingAssistantOverlay.swift` (minimized pill, floating card on wide viewports / compact bottom card on narrow `< 760pt` viewports, full-page expanded pulpit view, multi-verse tabs, explicit `Pause`/`Listen` and `Hold`/`Held` controls, full `AppTheme` accent support), `TranslationPickerSheet.swift`, `BibleGatewaySheet.swift`, and `PreachingSettingsView.swift`.
- [ ] Wire into `NoteScreen.swift` (toolbar button beside Tools + overlay without interfering with `PKCanvasView` touches or focus) and `SettingsView.swift`.

### Task 6: Real Verification (Tests, Live OpenAI Smoke Test, Simulator Screenshots, Trap Pass)
- [ ] Run full `swift test --package-path apple/DephxKit` (including `CopyRulesTests`).
- [ ] Run a one-time live API smoke test against OpenAI in memory (never saved to disk) verifying Nigerian-English scripture prompt returns verified `1 Corinthians 15:56` + `Genesis 2:17` prophetic root cleanly.
- [ ] Build and run `DephxNotesTests` on iPad Pro simulator; capture and visually inspect screenshots of Floating Card, Expanded Full-Page, Compact/Split View, and Translation Picker / Settings.
- [ ] Run trap pass, verify zero secrets anywhere in `git diff` / `git status`, commit cleanly on `feat/preaching-assistant`.
