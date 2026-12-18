import Foundation

/// Rolling in-memory transcript of the last ~2 minutes of preaching so the Scripture reasoner
/// sees the full thread of a doctrinal build-up rather than isolated fragments. Nothing is ever saved to disk.
public struct SermonWindow: Sendable {
    public struct Entry: Equatable, Sendable {
        public let timestamp: Date
        public let text: String
    }

    public let windowDuration: TimeInterval
    public let maxCharacters: Int
    private var entries: [Entry] = []

    public init(windowDuration: TimeInterval = 120, maxCharacters: Int = 2400) {
        self.windowDuration = windowDuration
        self.maxCharacters = max(200, maxCharacters)
    }

    public mutating func append(_ text: String, at date: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        entries.append(Entry(timestamp: date, text: trimmed))
        prune(relativeTo: date)
    }

    public mutating func clear() {
        entries.removeAll()
    }

    public func combinedText(asOf date: Date = Date()) -> String {
        let cutoff = date.addingTimeInterval(-windowDuration)
        let joined = entries.filter { $0.timestamp >= cutoff }.map(\.text).joined(separator: " ")
        guard joined.count > maxCharacters else { return joined }
        return String(joined.suffix(maxCharacters))
    }

    private mutating func prune(relativeTo date: Date) {
        let cutoff = date.addingTimeInterval(-windowDuration)
        entries.removeAll { $0.timestamp < cutoff }
        // Keep the in-memory array bounded even during rapid continuous speech.
        var totalChars = entries.reduce(0) { $0 + $1.text.count + 1 }
        while totalChars > maxCharacters && entries.count > 1 {
            let dropped = entries.removeFirst()
            totalChars -= (dropped.text.count + 1)
        }
    }
}
