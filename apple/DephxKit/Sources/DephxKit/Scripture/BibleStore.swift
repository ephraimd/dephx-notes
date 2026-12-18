import Foundation

/// A verified passage resolved locally from the bundled offline KJV Bible.
public struct VerifiedPassage: Equatable, Hashable, Sendable {
    public let reference: String
    public let book: String
    public let chapter: Int
    public let startVerse: Int
    public let endVerse: Int
    public let text: String

    public init(reference: String, book: String, chapter: Int, startVerse: Int, endVerse: Int, text: String) {
        self.reference = reference
        self.book = book
        self.chapter = chapter
        self.startVerse = startVerse
        self.endVerse = endVerse
        self.text = text
    }
}

/// Offline 66-book KJV Bible lookup. Every Scripture reference returned by AI passes through here
/// so a hallucinated book, chapter or verse number can never be displayed on screen.
public final class BibleStore: @unchecked Sendable {
    public static let shared: BibleStore = {
        do {
            return try BibleStore.loadBundledKJV()
        } catch {
            return BibleStore(books: [])
        }
    }()

    /// Maximum verses joined for a single range lookup so a card stays glanceable.
    public static let maxRangeLength = 12

    private struct RawBook: Decodable {
        let name: String
        let chapters: [[String]]
    }

    private let booksByCanonical: [String: [[String]]]
    private let aliasToCanonical: [String: String]
    public let bookCount: Int
    public let verseCount: Int

    public static func loadBundledKJV() throws -> BibleStore {
        guard let url = Bundle.module.url(forResource: "kjv", withExtension: "zlib") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let compressed = try Data(contentsOf: url)
        return try BibleStore(compressedData: compressed)
    }

    public convenience init(compressedData: Data) throws {
        let decompressed = try (compressedData as NSData).decompressed(using: .zlib) as Data
        let rawBooks = try JSONDecoder().decode([RawBook].self, from: decompressed)
        self.init(books: rawBooks.map { ($0.name, $0.chapters) })
    }

    init(books: [(String, [[String]])]) {
        var map: [String: [[String]]] = [:]
        var verses = 0
        for (name, chapters) in books {
            map[name] = chapters
            for ch in chapters { verses += ch.count }
        }
        self.booksByCanonical = map
        self.bookCount = map.count
        self.verseCount = verses
        self.aliasToCanonical = Self.buildAliasMap(canonicalNames: Array(map.keys))
    }

    /// Resolves a reference like "1 Corinthians 15:56", "1 Cor 15:56", "Romans 7:7-8",
    /// "Psalm 23:1", or "Jude 24". Returns nil if the book, chapter or verse does not exist.
    public func lookup(_ rawReference: String) -> VerifiedPassage? {
        let cleaned = rawReference
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{2013}", with: "-")
            .replacingOccurrences(of: "\u{2014}", with: "-")
            .replacingOccurrences(of: ".", with: " ")
        guard !cleaned.isEmpty else { return nil }

        // Split trailing chapter:verse(-endVerse) or single-chapter verse number from book name.
        guard let parsed = Self.parseReference(cleaned),
              let canonicalBook = aliasToCanonical[Self.normalizeKey(parsed.book)],
              let chapters = booksByCanonical[canonicalBook] else {
            return nil
        }

        let chapterIndex = parsed.chapter - 1
        guard chapterIndex >= 0, chapterIndex < chapters.count else { return nil }
        let chapterVerses = chapters[chapterIndex]

        let start = parsed.startVerse
        let end = min(parsed.endVerse, start + Self.maxRangeLength - 1)
        guard start >= 1, end >= start, end <= chapterVerses.count else { return nil }

        let joined = (start...end).map { chapterVerses[$0 - 1] }.joined(separator: " ")
        let formattedRef: String
        if chapters.count == 1 && parsed.implicitSingleChapter {
            formattedRef = start == end ? "\(canonicalBook) \(start)" : "\(canonicalBook) \(start)-\(end)"
        } else {
            formattedRef = start == end
                ? "\(canonicalBook) \(parsed.chapter):\(start)"
                : "\(canonicalBook) \(parsed.chapter):\(start)-\(end)"
        }

        return VerifiedPassage(
            reference: formattedRef,
            book: canonicalBook,
            chapter: parsed.chapter,
            startVerse: start,
            endVerse: end,
            text: joined
        )
    }

    // MARK: - Reference parsing

    private struct ParsedRef {
        let book: String
        let chapter: Int
        let startVerse: Int
        let endVerse: Int
        let implicitSingleChapter: Bool
    }

    private static let colonPattern = try! NSRegularExpression(
        pattern: #"^(.+?)\s+(\d+)\s*:\s*(\d+)(?:\s*-\s*(\d+))?$"#
    )
    private static let singleChapterPattern = try! NSRegularExpression(
        pattern: #"^(.+?)\s+(\d+)(?:\s*-\s*(\d+))?$"#
    )

    private static func parseReference(_ input: String) -> ParsedRef? {
        let nsRange = NSRange(input.startIndex..., in: input)
        if let m = colonPattern.firstMatch(in: input, range: nsRange),
           let bookR = Range(m.range(at: 1), in: input),
           let chR = Range(m.range(at: 2), in: input),
           let v1R = Range(m.range(at: 3), in: input),
           let chapter = Int(input[chR]),
           let start = Int(input[v1R]) {
            let end: Int
            if m.range(at: 4).location != NSNotFound, let v2R = Range(m.range(at: 4), in: input), let v2 = Int(input[v2R]) {
                end = v2
            } else {
                end = start
            }
            return ParsedRef(book: String(input[bookR]), chapter: chapter, startVerse: start, endVerse: end, implicitSingleChapter: false)
        }

        // Support single-chapter books written as "Jude 24" or "Philemon 6-7".
        if let m = singleChapterPattern.firstMatch(in: input, range: nsRange),
           let bookR = Range(m.range(at: 1), in: input),
           let v1R = Range(m.range(at: 2), in: input),
           let start = Int(input[v1R]) {
            let book = String(input[bookR])
            let key = normalizeKey(book)
            let singleChapterKeys: Set<String> = ["obadiah", "obad", "oba", "philemon", "phlm", "phm",
                                                  "2john", "2jn", "2jo", "3john", "3jn", "3jo", "jude", "jud"]
            guard singleChapterKeys.contains(key) else { return nil }
            let end: Int
            if m.range(at: 3).location != NSNotFound, let v2R = Range(m.range(at: 3), in: input), let v2 = Int(input[v2R]) {
                end = v2
            } else {
                end = start
            }
            return ParsedRef(book: book, chapter: 1, startVerse: start, endVerse: end, implicitSingleChapter: true)
        }
        return nil
    }

    private static func normalizeKey(_ text: String) -> String {
        var s = text.lowercased()
            .replacingOccurrences(of: "first ", with: "1")
            .replacingOccurrences(of: "second ", with: "2")
            .replacingOccurrences(of: "third ", with: "3")
            .replacingOccurrences(of: "iii ", with: "3")
            .replacingOccurrences(of: "ii ", with: "2")
            .replacingOccurrences(of: "i ", with: "1")
        s.removeAll { !$0.isLetter && !$0.isNumber }
        return s
    }

    private static func buildAliasMap(canonicalNames: [String]) -> [String: String] {
        var map: [String: String] = [:]
        for name in canonicalNames {
            map[normalizeKey(name)] = name
        }
        let aliases: [String: [String]] = [
            "Genesis": ["gen", "ge", "gn"],
            "Exodus": ["exod", "exo", "ex"],
            "Leviticus": ["lev", "le", "lv"],
            "Numbers": ["num", "nu", "nm", "nb"],
            "Deuteronomy": ["deut", "deu", "dt"],
            "Joshua": ["josh", "jos", "jsh"],
            "Judges": ["judg", "jdg", "jg", "jdgs"],
            "Ruth": ["rth", "ru"],
            "1 Samuel": ["1sam", "1sa", "1sm"],
            "2 Samuel": ["2sam", "2sa", "2sm"],
            "1 Kings": ["1kgs", "1ki", "1king"],
            "2 Kings": ["2kgs", "2ki", "2king"],
            "1 Chronicles": ["1chron", "1chr", "1ch"],
            "2 Chronicles": ["2chron", "2chr", "2ch"],
            "Ezra": ["ezr"],
            "Nehemiah": ["neh", "ne"],
            "Esther": ["est", "esth", "es"],
            "Job": ["jb"],
            "Psalms": ["psalm", "psa", "ps", "pss"],
            "Proverbs": ["prov", "pro", "prv", "pr"],
            "Ecclesiastes": ["eccl", "ecc", "eccles", "qoh"],
            "Song of Solomon": ["songofsongs", "song", "sos", "sng", "cant", "canticles"],
            "Isaiah": ["isa", "is"],
            "Jeremiah": ["jer", "je", "jr"],
            "Lamentations": ["lam", "la"],
            "Ezekiel": ["ezek", "eze", "ezk"],
            "Daniel": ["dan", "da", "dn"],
            "Hosea": ["hos", "ho"],
            "Joel": ["jl", "joe"],
            "Amos": ["am"],
            "Obadiah": ["obad", "ob", "oba"],
            "Jonah": ["jon", "jnh"],
            "Micah": ["mic", "mc"],
            "Nahum": ["nah", "na"],
            "Habakkuk": ["hab", "hb"],
            "Zephaniah": ["zeph", "zep", "zp"],
            "Haggai": ["hag", "hg"],
            "Zechariah": ["zech", "zec", "zc"],
            "Malachi": ["mal", "ml"],
            "Matthew": ["matt", "mat", "mt"],
            "Mark": ["mrk", "mar", "mk", "mr"],
            "Luke": ["luk", "lk"],
            "John": ["jhn", "jn", "joh"],
            "Acts": ["act", "ac"],
            "Romans": ["rom", "ro", "rm"],
            "1 Corinthians": ["1cor", "1co"],
            "2 Corinthians": ["2cor", "2co"],
            "Galatians": ["gal", "ga"],
            "Ephesians": ["eph", "ephes"],
            "Philippians": ["phil", "php", "pp"],
            "Colossians": ["col", "co"],
            "1 Thessalonians": ["1thess", "1thes", "1th"],
            "2 Thessalonians": ["2thess", "2thes", "2th"],
            "1 Timothy": ["1tim", "1ti"],
            "2 Timothy": ["2tim", "2ti"],
            "Titus": ["tit", "ti"],
            "Philemon": ["phlm", "phm", "philem"],
            "Hebrews": ["heb", "he"],
            "James": ["jas", "jm", "jam"],
            "1 Peter": ["1pet", "1pe", "1pt"],
            "2 Peter": ["2pet", "2pe", "2pt"],
            "1 John": ["1jn", "1jo", "1jhn"],
            "2 John": ["2jn", "2jo", "2jhn"],
            "3 John": ["3jn", "3jo", "3jhn"],
            "Jude": ["jud", "jd"],
            "Revelation": ["revelations", "rev", "re"]
        ]
        for (canonical, list) in aliases where map[normalizeKey(canonical)] != nil {
            for alias in list { map[alias] = canonical }
        }
        return map
    }
}
