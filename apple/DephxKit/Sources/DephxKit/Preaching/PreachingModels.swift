import Foundation

/// Speed vs depth preset for OpenAI transcription and Scripture thinking.
public enum PreachingModelPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case fast
    case deeper

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .fast: return "Fast & Accurate"
        case .deeper: return "Deeper Study"
        }
    }

    public var detail: String {
        switch self {
        case .fast: return "Best Nigerian English voice capture and fast doctrinal thinking."
        case .deeper: return "Best voice capture plus deeper multi-angle Scripture cross-referencing."
        }
    }

    public var transcriptionModel: String {
        switch self {
        case .fast: return "gpt-4o-transcribe"
        case .deeper: return "gpt-4o-transcribe"
        }
    }

    public var reasoningModel: String {
        switch self {
        case .fast: return "gpt-4.1"
        case .deeper: return "gpt-4.1"
        }
    }
}

public struct SupportingVerseAnalysis: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let reference: String
    public let text: String
    public let why: String

    public init(id: String = UUID().uuidString, reference: String, text: String, why: String) {
        self.id = id
        self.reference = reference
        self.text = text
        self.why = why
    }
}

public struct PropheticAngle: Equatable, Hashable, Sendable {
    public let reference: String
    public let text: String
    public let explanation: String

    public init(reference: String, text: String, explanation: String) {
        self.reference = reference
        self.text = text
        self.explanation = explanation
    }
}

public struct PrimaryVerseAnalysis: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let reference: String
    public let text: String
    public let why: String
    public let propheticAngle: PropheticAngle?
    public let supportingVerses: [SupportingVerseAnalysis]

    public init(id: String = UUID().uuidString,
                reference: String,
                text: String,
                why: String,
                propheticAngle: PropheticAngle?,
                supportingVerses: [SupportingVerseAnalysis]) {
        self.id = id
        self.reference = reference
        self.text = text
        self.why = why
        self.propheticAngle = propheticAngle
        self.supportingVerses = supportingVerses
    }
}

/// One verified Scripture card produced from a spoken sermon thought (1 to 3 primary verses).
public struct ScriptureInsight: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let createdAt: Date
    public let triggeredBy: String
    public let theologicalPoint: String
    public let primaryVerses: [PrimaryVerseAnalysis]

    public init(id: String = UUID().uuidString,
                createdAt: Date = Date(),
                triggeredBy: String,
                theologicalPoint: String = "",
                primaryVerses: [PrimaryVerseAnalysis]) {
        self.id = id
        self.createdAt = createdAt
        self.triggeredBy = triggeredBy
        self.theologicalPoint = theologicalPoint
        self.primaryVerses = primaryVerses
    }

    public var headlineReference: String {
        primaryVerses.first?.reference ?? ""
    }
}

/// The three-way sermon decision returned by the Scripture reasoner.
public enum PreachingDecision: Equatable, Sendable {
    /// Audience remark, filler, silence, or reading aloud a verse already displayed.
    case stayQuiet(reason: String)
    /// Preacher asked to view the current (or named) verse in another translation (e.g. AMPC, NIV, TPT).
    case switchTranslation(versionCode: String, targetReference: String?)
    /// A new doctrinal claim or Scripture quote verified against the offline KJV Bible.
    case newInsight(ScriptureInsight)
}
