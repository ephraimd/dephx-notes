import Foundation

/// What the app reads from a handwritten note's companion `.md` frontmatter.
public struct CompanionInfo: Equatable, Sendable {
    public var id: String
    public var paper: PaperStyle
    public var created: Date?
    public var updated: Date?

    public init(id: String, paper: PaperStyle, created: Date?, updated: Date?) {
        self.id = id
        self.paper = paper
        self.created = created
        self.updated = updated
    }
}

/// Creates, reads and surgically updates the companion `.md` of a handwritten note.
/// The shape is defined in docs/vault-format.md. Every edit is line based so keys, prose and
/// formatting the app does not own survive byte for byte; there is no YAML round trip.
public enum CompanionMarkdown {
    /// How much of a file the vault scan reads to identify a note. Frontmatter longer than this
    /// is not recognized by `parseHeader`.
    public static let headerByteCount = 4096

    public static let noteType = "handwritten"
    public static let pastedTextStart = "<!-- dephx:pasted-text:start -->"
    public static let pastedTextEnd = "<!-- dephx:pasted-text:end -->"
    public static let recognizedTextStart = "<!-- dephx:recognized-text:start -->"
    public static let recognizedTextEnd = "<!-- dephx:recognized-text:end -->"
    static let previewLinePrefix = "![Handwriting]("

    private enum Key {
        static let id = "id", type = "type", paper = "paper", created = "created", updated = "updated"
    }

    // MARK: Reading

    /// Returns nil unless the frontmatter has `type: handwritten` and a non-empty `id`.
    /// Unknown or missing `paper` reads as blank, like an unknown style in strokes.json.
    public static func parse(_ raw: String) -> CompanionInfo? {
        let lines = raw.components(separatedBy: "\n")
        guard let close = closingFenceIndex(lines) else { return nil }
        var values: [String: String] = [:]
        for line in lines[1..<close] {
            guard let (key, value) = keyValue(content(line)), values[key] == nil else { continue }
            values[key] = value
        }
        guard values[Key.type] == noteType, let id = values[Key.id], !id.isEmpty else { return nil }
        return CompanionInfo(id: id,
                             paper: values[Key.paper].flatMap(PaperStyle.init(rawValue:)) ?? .blank,
                             created: values[Key.created].flatMap(parseDate),
                             updated: values[Key.updated].flatMap(parseDate))
    }

    /// Same as `parse`, for the first `headerByteCount` bytes of a file. Returns nil when the
    /// frontmatter does not close inside the prefix.
    public static func parseHeader(_ prefix: String) -> CompanionInfo? {
        parse(prefix)
    }

    // MARK: Writing

    public static func make(id: String, title: String, paper: PaperStyle, created: Date, updated: Date,
                            relativePreviewPath: String) -> String {
        let lines = [
            "---",
            "\(Key.id): \(id)",
            "\(Key.type): \(noteType)",
            "\(Key.paper): \(paper.rawValue)",
            "\(Key.created): \(formatDate(created))",
            "\(Key.updated): \(formatDate(updated))",
            "---",
            "",
            headingLine(title),
            "",
            previewLine(relativePreviewPath),
            "",
            pastedTextStart,
            pastedTextEnd,
            "",
            recognizedTextStart,
            recognizedTextEnd,
            ""
        ]
        return lines.joined(separator: "\n")
    }

    /// Replaces only the app's parts: frontmatter `id`, `type`, `paper`, `updated` (`created` is kept),
    /// the first `# ` heading and the preview image line. Missing parts are added in their canonical
    /// place. Everything else, including CRLF line endings, is left exactly as it was.
    public static func patch(_ raw: String, id: String, title: String, paper: PaperStyle, updated: Date,
                             relativePreviewPath: String) -> String {
        var doc = LineBuffer(raw)

        if closingFenceIndex(doc.lines) == nil {
            var header = ["---", "\(Key.id): \(id)", "\(Key.type): \(noteType)",
                          "\(Key.paper): \(paper.rawValue)", "\(Key.updated): \(formatDate(updated))", "---"]
            if !isBlank(doc.lines[0]) { header.append("") }
            doc.insert(header, at: 0)
        }
        guard var close = closingFenceIndex(doc.lines) else { return raw }

        // Frontmatter keys in canonical order; nil means keep whatever is there.
        let managed: [(String, String?)] = [(Key.id, id), (Key.type, noteType), (Key.paper, paper.rawValue),
                                            (Key.created, nil), (Key.updated, formatDate(updated))]
        var anchor = 1
        for (key, value) in managed {
            if let start = (1..<close).first(where: { keyValue(content(doc.lines[$0]))?.0 == key }) {
                var end = start + 1
                while end < close, isContinuation(content(doc.lines[end])) { end += 1 }
                if let value {
                    doc.replace(start, with: "\(key): \(value)")
                    doc.remove(start + 1..<end)
                    close -= end - (start + 1)
                    anchor = start + 1
                } else {
                    anchor = end
                }
            } else if let value {
                doc.insert(["\(key): \(value)"], at: anchor)
                close += 1
                anchor += 1
            }
        }

        let body = close + 1
        let headingIndex: Int
        if let found = firstBodyLine(doc.lines, from: body, where: { $0 == "#" || $0.hasPrefix("# ") }) {
            doc.replace(found, with: headingLine(title))
            headingIndex = found
        } else {
            headingIndex = doc.insertBlock(headingLine(title), after: close)
        }

        if let found = firstBodyLine(doc.lines, from: body, where: { $0.hasPrefix(previewLinePrefix) }) {
            doc.replace(found, with: previewLine(relativePreviewPath))
        } else {
            _ = doc.insertBlock(previewLine(relativePreviewPath), after: headingIndex)
        }

        return doc.joined
    }

    /// Path from the note's folder to its preview: `A.md` -> `.dephx/notes/<id>/preview.svg`,
    /// `W/S/A.md` -> `../../.dephx/notes/<id>/preview.svg`.
    public static func previewPath(noteRelativePath: String, noteId: String) -> String {
        let parts = noteRelativePath.split(separator: "/").filter { $0 != "." }
        return String(repeating: "../", count: max(parts.count - 1, 0)) + ".dephx/notes/\(noteId)/preview.svg"
    }

    // MARK: Line helpers

    private static func headingLine(_ title: String) -> String {
        let oneLine = title.components(separatedBy: .newlines).joined(separator: " ")
        return "# " + oneLine.trimmingCharacters(in: .whitespaces)
    }

    private static func previewLine(_ path: String) -> String {
        previewLinePrefix + path + ")"
    }

    /// The line without its trailing `\r` (CRLF files are split on `\n`).
    private static func content(_ line: String) -> String {
        line.hasSuffix("\r") ? String(line.dropLast()) : line
    }

    private static func isBlank(_ line: String) -> Bool {
        content(line).trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Index of the frontmatter's closing fence, or nil when the file has no closed frontmatter.
    private static func closingFenceIndex(_ lines: [String]) -> Int? {
        guard let first = lines.first else { return nil }
        var opening = content(first)
        if opening.hasPrefix("\u{FEFF}") { opening.removeFirst() }
        guard opening.trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        for index in 1..<lines.count {
            let fence = content(lines[index]).trimmingCharacters(in: .whitespaces)
            if fence == "---" || fence == "..." { return index }
        }
        return nil
    }

    /// A top-level `key: value` line. Indented lines, list items and comments are not keys.
    private static func keyValue(_ line: String) -> (String, String)? {
        guard let first = line.first, !first.isWhitespace, first != "#", first != "-",
              let colon = line.firstIndex(of: ":") else { return nil }
        let after = line[line.index(after: colon)...]
        guard after.isEmpty || after.first?.isWhitespace == true else { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        return (key, scalarValue(after))
    }

    /// Unquotes a scalar and drops a trailing ` # comment`.
    private static func scalarValue(_ raw: Substring) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if let quote = trimmed.first, quote == "\"" || quote == "'" {
            let rest = trimmed.dropFirst()
            if let end = rest.firstIndex(of: quote) { return String(rest[..<end]) }
            return String(rest)
        }
        if let comment = trimmed.range(of: " #") {
            return trimmed[..<comment.lowerBound].trimmingCharacters(in: .whitespaces)
        }
        return trimmed
    }

    /// Lines that belong to the value of the key above them (indented lines and list items).
    private static func isContinuation(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        return first == " " || first == "\t" || line == "-" || line.hasPrefix("- ")
    }

    /// First body line matching `predicate`, skipping fenced code blocks.
    private static func firstBodyLine(_ lines: [String], from start: Int, where predicate: (String) -> Bool) -> Int? {
        var inFence = false
        for index in start..<lines.count {
            let line = content(lines[index])
            let leading = line.drop(while: { $0 == " " })
            if leading.hasPrefix("```") || leading.hasPrefix("~~~") {
                inFence.toggle()
                continue
            }
            if !inFence, predicate(line) { return index }
        }
        return nil
    }

    /// Lines of a file split on `\n`, keeping each line's own `\r` so CRLF files stay CRLF.
    private struct LineBuffer {
        var lines: [String]
        let crlf: Bool

        init(_ raw: String) {
            lines = raw.components(separatedBy: "\n")
            crlf = raw.contains("\r\n")
        }

        var joined: String { lines.joined(separator: "\n") }

        mutating func replace(_ index: Int, with text: String) {
            lines[index] = lines[index].hasSuffix("\r") ? text + "\r" : text
        }

        mutating func insert(_ texts: [String], at index: Int) {
            lines.insert(contentsOf: texts.map { crlf ? $0 + "\r" : $0 }, at: index)
        }

        mutating func remove(_ range: Range<Int>) {
            lines.removeSubrange(range)
        }

        /// Inserts a blank line and `text` after `index`, plus a blank line when the next line is
        /// not already blank. Returns the index of `text`.
        mutating func insertBlock(_ text: String, after index: Int) -> Int {
            var block = ["", text]
            let next = index + 1
            if next < lines.count, !CompanionMarkdown.isBlank(lines[next]) { block.append("") }
            insert(block, at: next)
            return next + 1
        }
    }

    // MARK: Dates

    /// ISO 8601 in UTC with a `Z`, whole seconds: `2026-12-07T09:00:00Z`.
    static func formatDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// Accepts the written form plus fractional seconds, offsets and date-only values from other editors.
    static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime],
                                                       [.withInternetDateTime, .withFractionalSeconds],
                                                       [.withFullDate]] {
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
