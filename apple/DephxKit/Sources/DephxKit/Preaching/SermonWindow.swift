import Foundation

/// Rolling in-memory transcript of the last ~45 seconds of preaching so the Scripture reasoner
/// sees the thread of the sermon rather than isolated fragments. Nothing is ever saved to disk.
public struct SermonWindow: Sendable {
    public struct Entry: Equatable, Sendable {
        public let timestamp: Date
        public let text: String
    }

    public let windowDuration: TimeInterval
    private var entries: [Entry] = []

    public init(windowDuration: TimeInterval = 45) {
        self.windowDuration = windowDuration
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
        return entries.filter { $0.timestamp >= cutoff }.map(\.text).joined(separator: " ")
    }

    private mutating func prune(relativeTo date: Date) {
        let cutoff = date.addingTimeInterval(-windowDuration)
        entries.removeAll { $0.timestamp < cutoff }
    }
}
