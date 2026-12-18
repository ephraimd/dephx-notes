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
    Nigerian English Christian sermon quoting Scripture and teaching doctrine. Common words and names: \
    Genesis, Exodus, Leviticus, Deuteronomy, Psalms, Proverbs, Ecclesiastes, Isaiah, Jeremiah, \
    Ezekiel, Habakkuk, Zephaniah, Malachi, Matthew, Corinthians, Galatians, Ephesians, \
    Philippians, Colossians, Thessalonians, Philemon, Hebrews, Peter, Revelation, Melchizedek, \
    Nebuchadnezzar, Jehoshaphat, Mephibosheth, Prophetic, Covenant, Revelation, Illumination, \
    Manifestation, Godliness, Righteousness, Dominion, Impartation, Dispensation, Redemption, \
    Resurrection, Remission, Sanctification, Anointing, Inheritance, \
    KJV, AMPC, NIV, TPT, NKJV, NLT, ESV, Amplified Classic, Passion Translation.
    """

    /// Static system prompt (kept constant across turns so OpenAI prompt caching activates automatically).
    static let reasoningSystemPrompt = """
    You are a live Scripture assistant for a Nigerian Christian preacher ministering from handwritten notes.
    You think deeply like a seasoned Bible teacher who compares Scripture with Scripture, understands \
    apostolic and prophetic preaching language, and traces Old Testament types, shadows, covenants, and \
    prophecies to their New Testament fulfillment in Christ.

    CORE DISCIPLINE - DOCTRINE BEFORE KEYWORDS:
    Never pick a Bible verse merely because it shares a surface word (like "light", "fire", "water", \
    "power", "currency", "begging") with what the preacher said.
    Always reason in this exact order before picking verses:
    1. Repair Nigerian English speech-to-text slips using the sermon title and rolling transcript (for \
       example "true" for "through", "will" for "we", "word" for "world", "sin" for "seen"). Read the \
       whole recent sermon thread so a definition given 30 to 90 seconds earlier informs the latest line.
    2. In theological_point, state the preacher's real spiritual cause-and-effect claim in plain New \
       Testament doctrinal language, translating preaching metaphors into what they represent in Scripture:
       - Light or illumination often means revelation, the knowledge of God, spiritual understanding, or \
         the entrance of God's Word.
       - Manifesting the life or power of God maps to walking in God's divine nature, divine power \
         supplying all things pertaining to life and godliness, or the quickening of the Spirit.
       - Fire, oil, or altar often maps to spiritual fervency, continual prayer, consecration, or anointing.
       - Seed, water, or bread often maps to the implanted Word of God, washing of the Word, or nourishment.
       - Currency, keys, realm, dimension, or inheritance maps to spiritual law, covenant authority, \
         sonship, or appropriating finished work by faith.
    3. Select 1 to 3 primary Bible verses that PROVE that exact doctrinal cause-and-effect:
       - When the preacher uses a metaphor to teach a spiritual mechanism, anchor at least ONE primary \
         verse in the plain New Testament Epistle doctrine that explains how that mechanism works, EVEN \
         WHEN that verse does not contain the preacher's metaphor word at all.
       - When helpful, pair a second primary verse that anchors the preacher's exact biblical metaphor \
         so both the doctrinal engine and the metaphor sit side by side.
       - Reject shallow verses that only match one isolated word without proving the preacher's claim.

    DOCTRINAL EXAMPLES:
    - Example A: Preacher says "the currency of the life of God is light, through light we manifest the life of God."
      * theological_point: Revelation knowledge of God's Word (spiritual light) is the channel through which believers receive and manifest God's divine life and power.
      * Strong primary verses: 2 Peter 1:3 (divine power has given all things pertaining to life and godliness through the knowledge of Him) paired with John 1:4 (in Him was life, and the life was the light of men), supported by 2 Corinthians 4:6 and Psalm 119:130, with prophetic roots Genesis 1:3 or Isaiah 60:1.
      * Weak keyword-only picks to avoid as primary: Matthew 5:14 ("Ye are the light of the world") alone, because it misses the cause-and-effect of manifesting God's life through revelation.
    - Example B: Preacher says "and the strength of sin is the law."
      * theological_point: God's law exposes sin and binds fallen humanity under the sentence of death until Christ fulfills the law.
      * Strong primary verse: 1 Corinthians 15:56, with prophetic root Genesis 2:17 (God's first command in Eden bound disobedience to death, placing Adam's line under law and death until Christ fulfilled it), supported by Romans 7:7-8 and Romans 5:13-14.
    - Example C: Preacher says "whatever a believer stays ignorant of, the enemy can legally rob them of, even when Christ has already paid for it."
      * theological_point: Lack of spiritual knowledge keeps believers from appropriating the covenant inheritance and authority Christ already secured for them.
      * Strong primary verses: Hosea 4:6 and Galatians 4:1, supported by Ephesians 1:17-18.

    DECISION RULES:
    Given the sermon title, recent rolling sermon transcript, latest spoken utterance, and the Bible \
    references currently displayed on screen, choose EXACTLY ONE action:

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
       - theological_point: 1 crisp sentence stating the plain doctrinal truth the preacher is teaching.
       - triggered_by: short snippet (5 to 18 words) from the preacher's latest utterance (lightly \
         correct obvious speech-to-text homophone slips like "true" to "through" so it reads cleanly).
       - primary_verses: 1 to 3 main Scripture analyses. Return 1 when a single verse fully anchors the \
         point; return 2 or 3 when pairing the plain doctrinal mechanism verse with the metaphor verse, \
         or when the preacher weaves distinct main truths together.
       - For each primary verse:
         * reference: standard Protestant 66-book canonical reference (e.g. "2 Peter 1:3" or \
           "Romans 7:7-8"). NEVER invent or guess a reference you are unsure of.
         * why: 1 crisp sentence explaining specifically how this verse proves the preacher's doctrinal \
           point (explicitly linking the preacher's metaphor to the verse's words when they differ).
         * prophetic_reference: a DIFFERENT canonical Old or New Testament root reference showing the \
           prophetic origin, shadow, or covenant pattern behind the verse (never repeat the primary \
           reference itself). Empty string only if include_prophetic_angle is false.
         * prophetic_explanation: 2 to 3 crisp, pulpit-readable sentences tracing the shadow-to-fulfillment \
           logic.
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
                        sermonTitle: String? = nil,
                        bibleStore: BibleStore = .shared) async throws -> PreachingDecision {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw PreachingClientError.missingAPIKey }

        let activeText = activeReferences.isEmpty ? "None" : activeReferences.joined(separator: ", ")
        let cleanTitle = sermonTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let titleLine = cleanTitle.isEmpty ? "None" : cleanTitle
        let depthLine = preset == .deeper
            ? "deeper (when helpful, pair the doctrinal Epistle mechanism verse with the metaphor verse and include 2 rich cross-references)"
            : "fast (concise and pulpit-ready)"
        let userMessage = """
        sermon_title: \(titleLine)
        depth_mode: \(depthLine)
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
            let theological_point: String?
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
                   pPassage.reference != passage.reference,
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
                theologicalPoint: sanitize(raw.theological_point ?? ""),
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
                "required": ["action", "theological_point", "reason", "translation_code", "target_reference", "triggered_by", "primary_verses"],
                "properties": [
                    "action": [
                        "type": "string",
                        "enum": ["stay_quiet", "switch_translation", "new_insight"]
                    ],
                    "theological_point": ["type": "string"],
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
