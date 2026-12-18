import DephxKit
import Foundation
import Observation
import OSLog

struct BibleGatewayTarget: Identifiable, Equatable {
    let id = UUID()
    let reference: String
    let translation: BibleTranslation

    var url: URL? {
        BibleTranslationCatalog.bibleGatewayURL(reference: reference, versionCode: translation.code)
    }
}

/// Live preaching assistant state, owned by `AppModel` so recent insights stay intact when switching
/// between handwritten notes mid-sermon. Audio is never saved, and listening stops when paused or
/// when the app moves to the background.
@MainActor
@Observable
final class PreachingSession {
    enum PresentationMode: Equatable {
        case hidden
        case minimized
        case floating
        case expanded
    }

    static let maxHistoryCount = 15
    private static let log = Logger(subsystem: "com.dephx.notes", category: "preaching")

    var mode: PresentationMode = .hidden
    private(set) var isListening = false
    private(set) var isThinking = false
    var isHeld = false
    private(set) var currentInsight: ScriptureInsight?
    var selectedPrimaryIndex = 0
    private(set) var queuedInsight: ScriptureInsight?
    private(set) var history: [ScriptureInsight] = []
    var bibleGatewayTarget: BibleGatewayTarget?
    private(set) var statusNote: String?
    private(set) var needsMicrophoneSettings = false
    private(set) var needsAPIKey = false
    var showingSettings = false
    /// Current open note title, giving the Scripture engine immediate sermon context.
    var activeSermonTitle = ""

    // Persisted preferences
    var includePropheticAngle: Bool {
        didSet { UserDefaults.standard.set(includePropheticAngle, forKey: Keys.prophetic) }
    }
    var voiceTranslationSwitch: Bool {
        didSet { UserDefaults.standard.set(voiceTranslationSwitch, forKey: Keys.voiceSwitch) }
    }
    var preset: PreachingModelPreset {
        didSet { UserDefaults.standard.set(preset.rawValue, forKey: Keys.preset) }
    }

    private enum Keys {
        static let prophetic = "preaching.includePropheticAngle"
        static let voiceSwitch = "preaching.voiceTranslationSwitch"
        static let preset = "preaching.modelPreset"
    }

    @ObservationIgnored private let audioCapture: LiveAudioCapturing
    @ObservationIgnored private let client: OpenAIScriptureClient
    @ObservationIgnored private let bibleStore: BibleStore
    @ObservationIgnored private let apiKeyProvider: () -> String?
    @ObservationIgnored private var sermonWindow = SermonWindow(windowDuration: 120)
    @ObservationIgnored private var processingTask: Task<Void, Never>?
    @ObservationIgnored private var latestPendingWav: Data?

    init(audioCapture: LiveAudioCapturing = LiveAudioCapture(),
         client: OpenAIScriptureClient = OpenAIScriptureClient(),
         bibleStore: BibleStore = .shared,
         apiKeyProvider: @escaping () -> String? = { KeychainSecretStore.load() }) {
        self.audioCapture = audioCapture
        self.client = client
        self.bibleStore = bibleStore
        self.apiKeyProvider = apiKeyProvider
        let defaults = UserDefaults.standard
        self.includePropheticAngle = defaults.object(forKey: Keys.prophetic) as? Bool ?? true
        self.voiceTranslationSwitch = defaults.object(forKey: Keys.voiceSwitch) as? Bool ?? true
        self.preset = defaults.string(forKey: Keys.preset).flatMap(PreachingModelPreset.init(rawValue:)) ?? .fast
    }

    var activePrimaryVerse: PrimaryVerseAnalysis? {
        guard let insight = currentInsight, !insight.primaryVerses.isEmpty else { return nil }
        let safeIndex = min(max(selectedPrimaryIndex, 0), insight.primaryVerses.count - 1)
        return insight.primaryVerses[safeIndex]
    }

    var hasKey: Bool { apiKeyProvider() != nil }

    // MARK: - Window / Toolbar Controls

    /// Toolbar button opens the floating card, expands from minimized, or minimizes back to the corner pill.
    func toggleFromToolbar() {
        switch mode {
        case .hidden, .minimized:
            mode = .floating
        case .floating, .expanded:
            mode = isListening || currentInsight != nil ? .minimized : .hidden
        }
    }

    func toggleExpanded() {
        mode = (mode == .expanded) ? .floating : .expanded
    }

    func minimize() {
        mode = .minimized
    }

    func closePanel() {
        pauseListening()
        mode = .hidden
    }

    // MARK: - Listening Control (Explicit Pause / Listen)

    func toggleListening() {
        if isListening {
            pauseListening()
        } else {
            Task { await startListening() }
        }
    }

    func startListening() async {
        needsMicrophoneSettings = false
        needsAPIKey = false
        statusNote = nil

        guard apiKeyProvider() != nil else {
            needsAPIKey = true
            statusNote = "Add your OpenAI key in Preaching Assistant Settings to start listening."
            showingSettings = true
            return
        }

        let permission = await audioCapture.requestPermission()
        guard permission == .granted else {
            needsMicrophoneSettings = true
            statusNote = "Microphone access is turned off. Turn it on in iPad Settings to listen live."
            return
        }

        do {
            try audioCapture.start(
                onChunk: { [weak self] wav in
                    Task { @MainActor in self?.enqueueAudioChunk(wav) }
                },
                onInterrupted: { [weak self] in
                    Task { @MainActor in
                        self?.isListening = false
                        self?.isThinking = false
                        self?.statusNote = "Listening paused because another audio session started."
                    }
                }
            )
            isListening = true
            statusNote = nil
        } catch {
            Self.log.error("Audio capture failed: \(String(describing: error), privacy: .public)")
            isListening = false
            statusNote = "Could not start the microphone. Try again in a moment."
        }
    }

    /// Stops the microphone completely so the assistant is not listening at all.
    func pauseListening() {
        audioCapture.stop()
        latestPendingWav = nil
        processingTask?.cancel()
        processingTask = nil
        isListening = false
        isThinking = false
    }

    func handleAppBackground() {
        if isListening { pauseListening() }
    }

    // MARK: - Hold, History, and Translation Switching

    func toggleHold() {
        isHeld.toggle()
        if !isHeld, queuedInsight != nil {
            applyQueuedInsight()
        }
    }

    func applyQueuedInsight() {
        guard let next = queuedInsight else { return }
        queuedInsight = nil
        isHeld = false
        bibleGatewayTarget = nil
        setDisplayedInsight(next)
    }

    func selectFromHistory(_ insight: ScriptureInsight) {
        queuedInsight = nil
        bibleGatewayTarget = nil
        showingSettings = false
        currentInsight = insight
        selectedPrimaryIndex = 0
    }

    func openTranslation(_ translation: BibleTranslation, for reference: String) {
        if translation.isOffline {
            bibleGatewayTarget = nil
            return
        }
        bibleGatewayTarget = BibleGatewayTarget(reference: reference, translation: translation)
    }

    func dismissBibleGateway() {
        bibleGatewayTarget = nil
    }

    func clearStatusNote() {
        statusNote = nil
        needsMicrophoneSettings = false
        needsAPIKey = false
    }

    // MARK: - Live Pipeline

    private func enqueueAudioChunk(_ wav: Data) {
        guard isListening else { return }
        guard apiKeyProvider() != nil else {
            pauseListening()
            needsAPIKey = true
            statusNote = "Add your OpenAI key in Preaching Assistant Settings to start listening."
            return
        }
        // Keep only the freshest waiting audio chunk so a slow network never piles up stale speech.
        latestPendingWav = wav
        guard processingTask == nil else { return }
        processingTask = Task { [weak self] in
            await self?.drainAudioQueue()
        }
    }

    private func drainAudioQueue() async {
        defer { processingTask = nil }
        while !Task.isCancelled, isListening, let nextWav = latestPendingWav {
            latestPendingWav = nil
            guard let apiKey = apiKeyProvider() else {
                pauseListening()
                needsAPIKey = true
                statusNote = "Add your OpenAI key in Preaching Assistant Settings to start listening."
                return
            }
            await process(wav: nextWav, apiKey: apiKey)
        }
    }

    private func process(wav: Data, apiKey: String) async {
        isThinking = true
        defer { isThinking = false }

        do {
            let transcript = try await client.transcribe(wavData: wav, apiKey: apiKey, preset: preset)
            guard !Task.isCancelled, isListening else { return }
            // Ignore tiny 1-2 word filler noises.
            guard transcript.split(separator: " ").count >= 3 else { return }

            let now = Date()
            sermonWindow.append(transcript, at: now)
            let activeRefs = currentInsight?.primaryVerses.map(\.reference) ?? []

            let trimmedTitle = activeSermonTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let sermonTitle = (trimmedTitle.isEmpty || trimmedTitle.caseInsensitiveCompare("Untitled") == .orderedSame) ? nil : trimmedTitle

            let decision = try await client.analyze(
                transcriptWindow: sermonWindow.combinedText(asOf: now),
                latestUtterance: transcript,
                activeReferences: activeRefs,
                includePropheticAngle: includePropheticAngle,
                apiKey: apiKey,
                preset: preset,
                sermonTitle: sermonTitle,
                bibleStore: bibleStore
            )
            guard !Task.isCancelled, isListening else { return }
            statusNote = nil
            apply(decision: decision)
        } catch let error as PreachingClientError {
            handleClientError(error)
        } catch {
            Self.log.error("Preaching pipeline error: \(String(describing: error), privacy: .public)")
            statusNote = "Could not reach the assistant just now. Listening continues."
        }
    }

    func apply(decision: PreachingDecision) {
        switch decision {
        case .stayQuiet:
            return
        case .switchTranslation(let versionCode, let targetReference):
            guard voiceTranslationSwitch else { return }
            let resolvedRef = targetReference ?? activePrimaryVerse?.reference
            guard let ref = resolvedRef, !ref.isEmpty else { return }
            if let translation = BibleTranslationCatalog.resolve(versionCode) {
                openTranslation(translation, for: ref)
            } else {
                let custom = BibleTranslation(code: versionCode, name: versionCode)
                openTranslation(custom, for: ref)
            }
        case .newInsight(let insight):
            recordInHistory(insight)
            // Never replace a verse while the preacher has Hold on or is reading BibleGateway.
            if isHeld || bibleGatewayTarget != nil {
                queuedInsight = insight
            } else {
                setDisplayedInsight(insight)
            }
        }
    }

    private func setDisplayedInsight(_ insight: ScriptureInsight) {
        currentInsight = insight
        selectedPrimaryIndex = 0
        recordInHistory(insight)
    }

    private func recordInHistory(_ insight: ScriptureInsight) {
        if history.first?.id == insight.id { return }
        history.removeAll { $0.id == insight.id }
        history.insert(insight, at: 0)
        if history.count > Self.maxHistoryCount {
            history.removeLast(history.count - Self.maxHistoryCount)
        }
    }

    private func handleClientError(_ error: PreachingClientError) {
        switch error {
        case .missingAPIKey:
            pauseListening()
            needsAPIKey = true
            statusNote = "Add your OpenAI key in Preaching Assistant Settings to listen."
        case .invalidAPIKey:
            pauseListening()
            needsAPIKey = true
            statusNote = "Your OpenAI key was rejected. Check or replace it in Settings."
        case .quotaExceeded:
            pauseListening()
            statusNote = "Your OpenAI credit balance appears empty. Add credit to resume listening."
        case .rateLimited:
            statusNote = "OpenAI asked us to slow down briefly. Listening continues."
        case .networkUnavailable:
            statusNote = "No internet connection right now. Your last verse stays on screen."
        case .serverError, .invalidResponse:
            statusNote = "OpenAI returned an unexpected reply. Listening continues."
        }
    }

    #if DEBUG
    /// Seeds realistic sample multi-verse sermon insight for simulator UI screenshots.
    func loadDebugSample(expanded: Bool = false) {
        let store = BibleStore.shared
        let cor = store.lookup("1 Corinthians 15:56")!
        let gen = store.lookup("Genesis 2:17")!
        let rom7 = store.lookup("Romans 7:7-8")!
        let rom5 = store.lookup("Romans 5:13-14")!
        let isa = store.lookup("Isaiah 53:5")!
        let ex = store.lookup("Exodus 12:13")!
        let mat = store.lookup("Matthew 8:17")!

        let v1 = PrimaryVerseAnalysis(
            reference: cor.reference,
            text: cor.text,
            why: "Matches the exact verse you quoted, linking sin's power directly to the law.",
            propheticAngle: PropheticAngle(
                reference: gen.reference,
                text: gen.text,
                explanation: "In Eden, God's command introduced the first law bound to death. Adam and his line stood under that law until Christ fulfilled it and stripped sin of its power."
            ),
            supportingVerses: [
                SupportingVerseAnalysis(reference: rom7.reference, text: rom7.text, why: "Explains how the commandment reveals sin without removing it."),
                SupportingVerseAnalysis(reference: rom5.reference, text: rom5.text, why: "Traces death's reign directly from Adam's transgression forward.")
            ]
        )
        let v2 = PrimaryVerseAnalysis(
            reference: isa.reference,
            text: isa.text,
            why: "Connects redemption from the curse directly to Christ bearing our penalty.",
            propheticAngle: PropheticAngle(
                reference: ex.reference,
                text: ex.text,
                explanation: "The Passover lamb's blood turned judgment away from Israel, foreshadowing Christ's sacrifice."
            ),
            supportingVerses: [
                SupportingVerseAnalysis(reference: mat.reference, text: mat.text, why: "Confirms Isaiah's prophecy fulfilled in Jesus' ministry.")
            ]
        )
        let sample = ScriptureInsight(
            triggeredBy: "...and the strength of sin is the law, yet by His stripes we are healed.",
            theologicalPoint: "God's law exposes sin and binds fallen humanity to death, while Christ's sacrifice breaks the curse and brings healing.",
            primaryVerses: [v1, v2]
        )
        setDisplayedInsight(sample)
        mode = expanded ? .expanded : .floating
    }
    #endif
}
