import Foundation

public enum PreachingClientError: Error, Equatable, Sendable {
    case missingAPIKey
    case invalidAPIKey
    case quotaExceeded
    case rateLimited
    case networkUnavailable
    case serverError(Int)
    case invalidResponse
}

/// Talks to OpenAI for Nigerian-English sermon transcription and structured Scripture-with-Scripture
/// reasoning, then verifies every returned verse reference against the offline KJV `BibleStore`.
public final class OpenAIScriptureClient: @unchecked Sendable {
    private let session: URLSession
    private let baseURL: URL

    /// Static domain hint for transcription: Nigerian English preaching cadence and Biblical names.
    static let transcriptionPrompt = """
    Nigerian English Christian sermon quoting Scripture. Common words and names: \
    Genesis, Exodus, Leviticus, Deuteronomy, Psalms, Proverbs, Ecclesiastes, Isaiah, Jeremiah, \
    Ezekiel, Habakkuk, Zephaniah, Malachi, Matthew, Corinthians, Galatians, Ephesians, \
    Philippians, Colossians, Thessalonians, Philemon, Hebrews, Revelation, Melchizedek, \
    Nebuchadnezzar, Jehoshaphat, Mephibosheth, Prophetic, Covenant, Remission, Sanctification, \
    KJV, AMPC, NIV, TPT, NKJV, NLT, ESV, Amplified Classic, Passion Translation.
    """

    /// Static system prompt (kept constant across turns so OpenAI prompt caching activates automatically).
    static let reasoningSystemPrompt = """
    You are a live Scripture assistant for a Nigerian Christian preacher ministering from handwritten notes.
    You think deeply in Scripture, comparing Scripture with Scripture, and tracing Old Testament types, \
    shadows, covenants, and prophecies to their New Testament fulfillment in Christ.

    Given the recent rolling sermon transcript, the latest spoken utterance, and the Bible references \
    currently displayed on screen, choose EXACTLY ONE action:

    1. "stay_quiet": Choose this whenever the latest utterance is:
       - Audience banter or church logistics ("turn to your neighbor", "say Amen", "lift your hands", \
         "can you hear me", "media team", greetings, announcements, laughter, filler).
       - Reading aloud or repeating a Bible verse that is ALREADY in currently_displayed_references.
       - Incomplete small talk with no clear biblical claim, quote, or theological point yet.

    2. "switch_translation": Choose this ONLY when the preacher explicitly asks to see a verse in a \
       specific Bible translation (e.g. "let's read that in AMPC", "give me that in NIV", \
       "show the Passion Translation", "put it in NKJV"). Return the standard translation code \
       (AMPC, NIV, TPT, NKJV, NLT, ESV, AMP, MSG, KJV, etc.) and optional target_reference if a \
       specific verse was named (empty string to use the currently displayed verse).

    3. "new_insight": Choose this when the preacher makes a clear biblical/doctrinal claim, quotes \
       part or all of a Scripture, or teaches a spiritual principle that benefits from Scripture backing.
       - triggered_by: short exact snippet (5 to 18 words) from the preacher's latest utterance.
       - primary_verses: 1 to 3 main Scripture analyses. Return 1 when the point centers on a single \
         anchor verse; return 2 or 3 ONLY when the preacher genuinely weaves multiple distinct main \
         verses or truths together in that thought.
       - For each primary verse:
         * reference: standard Protestant 66-book canonical reference (e.g. "1 Corinthians 15:56" or \
           "Romans 7:7-8"). NEVER invent or guess a reference you are unsure of.
         * why: 1 crisp sentence explaining why this verse matches what the preacher just said.
         * prophetic_reference: canonical Old or New Testament root reference showing the prophetic \
           origin, shadow, or covenant pattern behind the verse (e.g. "Genesis 2:17" for "the strength \
           of sin is the law"). Empty string only if no prophetic angle was requested.
         * prophetic_explanation: 2 to 3 crisp, pulpit-readable sentences tracing the shadow-to-fulfillment \
           logic (e.g. how God's command in Eden introduced law and death, placing Adam's line under \
           law until Christ fulfilled it).
         * supporting_verses: up to 2 cross-reference verses comparing Scripture with Scripture, each \
           with its canonical reference and a 1-sentence explanation of how it reinforces the point.

    Keep every explanation clear, concise, and immediately readable in a 2-second glance from the pulpit.
    Never use em-dashes or en-dashes.
    """

    public init(session: URLSession = .shared, baseURL: URL = URL(string: "https://api.openai.com/v1")!) {
        self.session = session
        self.baseURL = baseURL
    }

    // MARK: - Transcription

    public func transcribe(wavData: Data, apiKey: String, preset: PreachingModelPreset) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw PreachingClientError.missingAPIKey }

        let boundary = "DephxBoundary-\(UUID().uuidString)"
        var body = Data()
        func addField(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }
        addField("model", preset.transcriptionModel)
        addField("language", "en")
        addField("response_format", "json")
        addField("prompt", Self.transcriptionPrompt)

        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\n".utf8))
        body.append(Data("Content-Type: audio/wav\r\n\r\n".utf8))
        body.append(wavData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: baseURL.appendingPathComponent("audio/transcriptions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let data = try await send(request)
        struct TranscriptionResponse: Decodable { let text: String }
        guard let decoded = try? JSONDecoder().decode(TranscriptionResponse.self, from: data) else {
            throw PreachingClientError.invalidResponse
        }
        return decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Scripture reasoning

    public func analyze(transcriptWindow: String,
                        latestUtterance: String,
                        activeReferences: [String],
                        includePropheticAngle: Bool,
                        apiKey: String,
                        preset: PreachingModelPreset,
                        bibleStore: BibleStore = .shared) async throws -> PreachingDecision {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw PreachingClientError.missingAPIKey }

        let activeText = activeReferences.isEmpty ? "None" : activeReferences.joined(separator: ", ")
        let userMessage = """
        currently_displayed_references: \(activeText)
        include_prophetic_angle: \(includePropheticAngle ? "true" : "false")
        recent_sermon_context: \(transcriptWindow)
        latest_utterance: \(latestUtterance)
        """

        let payload: [String: Any] = [
            "model": preset.reasoningModel,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": Self.reasoningSystemPrompt],
                ["role": "user", "content": userMessage]
            ],
            "response_format": Self.responseFormatSchema
        ]

        var request = URLRequest(url: baseURL.appendingPathComponent("chat/completions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data = try await send(request)
        return try Self.parseDecision(from: data, includePropheticAngle: includePropheticAngle, bibleStore: bibleStore)
    }

    // MARK: - Networking & Parsing

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw PreachingClientError.networkUnavailable
        }
        guard let http = response as? HTTPURLResponse else {
            throw PreachingClientError.invalidResponse
        }
        switch http.statusCode {
        case 200...299:
            return data
        case 401:
            throw PreachingClientError.invalidAPIKey
        case 429:
            let body = String(decoding: data, as: UTF8.self).lowercased()
            if body.contains("insufficient_quota") || body.contains("quota") || body.contains("billing") {
                throw PreachingClientError.quotaExceeded
            }
            throw PreachingClientError.rateLimited
        default:
            throw PreachingClientError.serverError(http.statusCode)
        }
    }

    static func parseDecision(from data: Data, includePropheticAngle: Bool, bibleStore: BibleStore) throws -> PreachingDecision {
        struct ChatEnvelope: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
            }
            let choices: [Choice]
        }
        struct RawSupporting: Decodable {
            let reference: String
            let why: String
        }
        struct RawPrimary: Decodable {
            let reference: String
            let why: String
            let prophetic_reference: String
            let prophetic_explanation: String
            let supporting_verses: [RawSupporting]
        }
        struct RawPayload: Decodable {
            let action: String
            let reason: String
            let translation_code: String
            let target_reference: String
            let triggered_by: String
            let primary_verses: [RawPrimary]
        }

        guard let envelope = try? JSONDecoder().decode(ChatEnvelope.self, from: data),
              let content = envelope.choices.first?.message.content,
              let contentData = content.data(using: .utf8),
              let raw = try? JSONDecoder().decode(RawPayload.self, from: contentData) else {
            throw PreachingClientError.invalidResponse
        }

        switch raw.action {
        case "stay_quiet":
            return .stayQuiet(reason: sanitize(raw.reason))
        case "switch_translation":
            let code = BibleTranslationCatalog.resolve(raw.translation_code)?.code
                ?? raw.translation_code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !code.isEmpty else { return .stayQuiet(reason: "No translation named") }
            let target = raw.target_reference.trimmingCharacters(in: .whitespacesAndNewlines)
            let verifiedTarget = target.isEmpty ? nil : (bibleStore.lookup(target)?.reference ?? target)
            return .switchTranslation(versionCode: code, targetReference: verifiedTarget)
        case "new_insight":
            // Verify every returned Scripture citation locally against the bundled KJV Bible.
            let verifiedPrimaries: [PrimaryVerseAnalysis] = raw.primary_verses.prefix(3).compactMap { item in
                guard let passage = bibleStore.lookup(item.reference) else { return nil }
                let prophetic: PropheticAngle?
                if includePropheticAngle,
                   let pPassage = bibleStore.lookup(item.prophetic_reference),
                   !item.prophetic_explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    prophetic = PropheticAngle(
                        reference: pPassage.reference,
                        text: pPassage.text,
                        explanation: sanitize(item.prophetic_explanation)
                    )
                } else {
                    prophetic = nil
                }
                let supporting: [SupportingVerseAnalysis] = item.supporting_verses.prefix(2).compactMap { sup in
                    guard let sPassage = bibleStore.lookup(sup.reference) else { return nil }
                    return SupportingVerseAnalysis(
                        reference: sPassage.reference,
                        text: sPassage.text,
                        why: sanitize(sup.why)
                    )
                }
                return PrimaryVerseAnalysis(
                    reference: passage.reference,
                    text: passage.text,
                    why: sanitize(item.why),
                    propheticAngle: prophetic,
                    supportingVerses: supporting
                )
            }
            guard !verifiedPrimaries.isEmpty else {
                return .stayQuiet(reason: "No verified Scripture reference matched")
            }
            let insight = ScriptureInsight(
                triggeredBy: sanitize(raw.triggered_by),
                primaryVerses: verifiedPrimaries
            )
            return .newInsight(insight)
        default:
            return .stayQuiet(reason: "Unknown action")
        }
    }

    /// Removes em-dashes and en-dashes so generated insights match the app's typography rules.
    private static func sanitize(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2014}", with: ", ")
            .replacingOccurrences(of: "\u{2013}", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let responseFormatSchema: [String: Any] = [
        "type": "json_schema",
        "json_schema": [
            "name": "preaching_decision",
            "strict": true,
            "schema": [
                "type": "object",
                "additionalProperties": false,
                "required": ["action", "reason", "translation_code", "target_reference", "triggered_by", "primary_verses"],
                "properties": [
                    "action": [
                        "type": "string",
                        "enum": ["stay_quiet", "switch_translation", "new_insight"]
                    ],
                    "reason": ["type": "string"],
                    "translation_code": ["type": "string"],
                    "target_reference": ["type": "string"],
                    "triggered_by": ["type": "string"],
                    "primary_verses": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "additionalProperties": false,
                            "required": ["reference", "why", "prophetic_reference", "prophetic_explanation", "supporting_verses"],
                            "properties": [
                                "reference": ["type": "string"],
                                "why": ["type": "string"],
                                "prophetic_reference": ["type": "string"],
                                "prophetic_explanation": ["type": "string"],
                                "supporting_verses": [
                                    "type": "array",
                                    "items": [
                                        "type": "object",
                                        "additionalProperties": false,
                                        "required": ["reference", "why"],
                                        "properties": [
                                            "reference": ["type": "string"],
                                            "why": ["type": "string"]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
    ]
}
