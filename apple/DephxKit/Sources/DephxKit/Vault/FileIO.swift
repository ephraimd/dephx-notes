import Foundation

public enum FileIOError: Error, Equatable {
    case invalidPath(String)
    case coordinationFailed(String)
}

/// Whether a file's bytes are on this device. iCloud Drive may hold a file in the cloud only.
public enum DownloadState: Equatable, Sendable {
    case current
    case notDownloaded
    case missing
}

/// Every vault read and write goes through here: coordinated (so iCloud Drive and the Files app
/// see a consistent file) and atomic (write to a temporary sibling, then rename into place).
public enum FileIO {
    public static let maxTitleLength = 120

    // MARK: Reading and writing

    public static func read(_ url: URL) throws -> Data {
        var result: Result<Data, Error> = .failure(FileIOError.coordinationFailed(url.path))
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    public static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var result: Result<Void, Error> = .failure(FileIOError.coordinationFailed(url.path))
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { writeURL in
            result = Result { try data.write(to: writeURL, options: .atomic) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    /// Moves a file or folder. Fails rather than replacing anything already at `destination`.
    public static func move(_ source: URL, to destination: URL) throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        var result: Result<Void, Error> = .failure(FileIOError.coordinationFailed(source.path))
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: source, options: .forMoving,
                                       writingItemAt: destination, options: .forReplacing,
                                       error: &coordinationError) { from, to in
            result = Result {
                try FileManager.default.moveItem(at: from, to: to)
            }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    /// Copies a file or folder. Fails rather than replacing anything already at `destination`.
    public static func copy(_ source: URL, to destination: URL) throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        var result: Result<Void, Error> = .failure(FileIOError.coordinationFailed(source.path))
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [],
                                       writingItemAt: destination, options: .forReplacing,
                                       error: &coordinationError) { from, to in
            result = Result { try FileManager.default.copyItem(at: from, to: to) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    // MARK: Names and paths

    /// Turns any typed title into a valid file name: never rejected, never empty.
    public static func cleanTitle(_ title: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in title.unicodeScalars {
            if scalar == "/" || scalar == ":" || scalar == "\\" {
                scalars.append("-")
            } else if CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) {
                scalars.append(" ")
            } else {
                scalars.append(scalar)
            }
        }
        var cleaned = String(scalars)
        while cleaned.contains("  ") { cleaned = cleaned.replacingOccurrences(of: "  ", with: " ") }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
        if cleaned.count > maxTitleLength {
            cleaned = String(cleaned.prefix(maxTitleLength)).trimmingCharacters(in: .whitespaces)
        }
        return cleaned.isEmpty ? "Untitled" : cleaned
    }

    /// A name in `directory` that no file, folder or iCloud placeholder already uses
    /// (compared without case, as APFS and iCloud Drive do): "Ideas.md", then "Ideas 2.md", ...
    /// `excluding` is the item's own current name when renaming, so it does not block itself.
    public static func uniqueName(base: String, ext: String?, in directory: URL, excluding: String? = nil) -> String {
        var taken = Set(existingNames(in: directory).map { $0.lowercased() })
        if let excluding { taken.remove(excluding.lowercased()) }
        let suffix = ext.map { ".\($0)" } ?? ""
        var n = 1
        while true {
            let candidate = (n == 1 ? base : "\(base) \(n)") + suffix
            if !taken.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }

    /// Names in a directory, with iCloud placeholders reported under the name they stand for.
    public static func existingNames(in directory: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.map { realName(ofPlaceholder: $0) ?? $0 }
    }

    /// Resolves a vault-relative path ("Work/Sub/A.md", "" for the root) under `root`.
    /// Rejects absolute paths, `..`, `.` and empty segments so nothing escapes the vault.
    public static func safeChild(_ relativePath: String, of root: URL) throws -> URL {
        if relativePath.isEmpty { return root }
        if relativePath.hasPrefix("/") { throw FileIOError.invalidPath(relativePath) }
        var url = root
        for segment in relativePath.split(separator: "/", omittingEmptySubsequences: false) {
            if segment.isEmpty || segment == "." || segment == ".." {
                throw FileIOError.invalidPath(relativePath)
            }
            url.appendPathComponent(String(segment))
        }
        return url
    }

    // MARK: iCloud placeholders

    /// iCloud Drive can show a cloud-only file `Name.md` as `.Name.md.icloud`.
    public static func placeholderURL(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
    }

    public static func realName(ofPlaceholder name: String) -> String? {
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > ".x.icloud".count - 1 else { return nil }
        let inner = name.dropFirst().dropLast(".icloud".count)
        return inner.isEmpty ? nil : String(inner)
    }

    /// Only the newest version counts as current: an older local copy (iCloud's "downloaded" status)
    /// must not be opened or saved over while a newer one is on its way.
    public static func downloadState(of url: URL) -> DownloadState {
        if FileManager.default.fileExists(atPath: url.path) {
            let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
            guard values?.isUbiquitousItem == true else { return .current }
            return state(forUbiquitousStatus: values?.ubiquitousItemDownloadingStatus)
        }
        if FileManager.default.fileExists(atPath: placeholderURL(for: url).path) { return .notDownloaded }
        return .missing
    }

    static func state(forUbiquitousStatus status: URLUbiquitousItemDownloadingStatus?) -> DownloadState {
        guard let status else { return .current }
        return status == .current ? .current : .notDownloaded
    }

    /// Asks iCloud Drive to bring a cloud-only file onto this device. Safe to call for local files.
    public static func startDownload(_ url: URL) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
    }
}
