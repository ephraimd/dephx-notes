import Foundation

/// A Bible translation available either offline (KJV) or via official BibleGateway web view.
public struct BibleTranslation: Identifiable, Hashable, Sendable {
    public let code: String
    public let name: String
    public let isOffline: Bool
    public let isPinned: Bool

    public var id: String { code }

    public init(code: String, name: String, isOffline: Bool = false, isPinned: Bool = false) {
        self.code = code
        self.name = name
        self.isOffline = isOffline
        self.isPinned = isPinned
    }
}

/// Searchable catalog of KJV (offline) and BibleGateway translations, plus safe URL builder.
public enum BibleTranslationCatalog {
    public static let kjv = BibleTranslation(code: "KJV", name: "King James Version", isOffline: true, isPinned: true)

    public static let all: [BibleTranslation] = [
        kjv,
        BibleTranslation(code: "AMPC", name: "Amplified Bible, Classic Edition", isPinned: true),
        BibleTranslation(code: "NIV", name: "New International Version", isPinned: true),
        BibleTranslation(code: "TPT", name: "The Passion Translation", isPinned: true),
        BibleTranslation(code: "NKJV", name: "New King James Version", isPinned: true),
        BibleTranslation(code: "NLT", name: "New Living Translation", isPinned: true),
        BibleTranslation(code: "ESV", name: "English Standard Version", isPinned: true),
        BibleTranslation(code: "AMP", name: "Amplified Bible", isPinned: true),
        BibleTranslation(code: "MSG", name: "The Message"),
        BibleTranslation(code: "CSB", name: "Christian Standard Bible"),
        BibleTranslation(code: "NASB", name: "New American Standard Bible"),
        BibleTranslation(code: "NASB1995", name: "New American Standard Bible 1995"),
        BibleTranslation(code: "NET", name: "New English Translation"),
        BibleTranslation(code: "RSV", name: "Revised Standard Version"),
        BibleTranslation(code: "NRSVUE", name: "New Revised Standard Version Updated Edition"),
        BibleTranslation(code: "ASV", name: "American Standard Version"),
        BibleTranslation(code: "WEB", name: "World English Bible"),
        BibleTranslation(code: "GNT", name: "Good News Translation"),
        BibleTranslation(code: "CEV", name: "Contemporary English Version"),
        BibleTranslation(code: "HCSB", name: "Holman Christian Standard Bible"),
        BibleTranslation(code: "VOICE", name: "The Voice"),
        BibleTranslation(code: "TLB", name: "The Living Bible"),
        BibleTranslation(code: "ERV", name: "Easy-to-Read Version"),
        BibleTranslation(code: "YLT", name: "Young's Literal Translation")
    ]

    /// Searches translations by abbreviation or name, keeping exact code matches and pinned ones first.
    public static func search(_ query: String) -> [BibleTranslation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return all }
        let matched = all.filter {
            $0.code.lowercased().contains(trimmed) || $0.name.lowercased().contains(trimmed)
        }
        return matched.sorted { lhs, rhs in
            let lExact = lhs.code.lowercased() == trimmed
            let rExact = rhs.code.lowercased() == trimmed
            if lExact != rExact { return lExact }
            let lPrefix = lhs.code.lowercased().hasPrefix(trimmed)
            let rPrefix = rhs.code.lowercased().hasPrefix(trimmed)
            if lPrefix != rPrefix { return lPrefix }
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.code < rhs.code
        }
    }

    /// Maps spoken or model-returned translation names ("AMPC", "Passion", "Amplified Classic",
    /// "NIV", "King James") to a known catalog entry.
    public static func resolve(_ raw: String) -> BibleTranslation? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        if let exact = all.first(where: { $0.code.lowercased() == key }) { return exact }
        let spokenAliases: [String: String] = [
            "passion": "TPT",
            "passion translation": "TPT",
            "the passion translation": "TPT",
            "amplified classic": "AMPC",
            "amplified bible classic": "AMPC",
            "amp classic": "AMPC",
            "amplified": "AMP",
            "king james": "KJV",
            "new king james": "NKJV",
            "new international": "NIV",
            "new living": "NLT",
            "english standard": "ESV",
            "message": "MSG",
            "the message": "MSG",
            "good news": "GNT"
        ]
        if let mapped = spokenAliases[key] {
            return all.first(where: { $0.code == mapped })
        }
        return all.first(where: { $0.name.lowercased().contains(key) })
    }

    /// Builds the official BibleGateway passage URL for viewing copyrighted translations in-app.
    public static func bibleGatewayURL(reference: String, versionCode: String) -> URL? {
        let ref = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let ver = versionCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !ref.isEmpty, !ver.isEmpty else { return nil }
        var components = URLComponents(string: "https://www.biblegateway.com/passage/")
        components?.queryItems = [
            URLQueryItem(name: "search", value: ref),
            URLQueryItem(name: "version", value: ver)
        ]
        return components?.url
    }
}
