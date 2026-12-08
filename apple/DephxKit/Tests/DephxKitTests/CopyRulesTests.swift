import XCTest

/// Project rules that are easy to break by accident, enforced on every test run:
/// no em-dashes or en-dashes anywhere, and no internal terms in text the person can see.
final class CopyRulesTests: XCTestCase {
    private var repoRoot: URL {
        var url = URL(fileURLWithPath: #filePath)
        while url.path != "/" {
            url.deleteLastPathComponent()
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("CLAUDE.md").path) { return url }
        }
        return url
    }

    private func files(under folder: String, extensions: Set<String>) -> [URL] {
        let base = repoRoot.appendingPathComponent(folder)
        let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil,
                                                        options: [.skipsHiddenFiles])
        var result: [URL] = []
        while let url = enumerator?.nextObject() as? URL {
            if url.path.contains("/.build/") || url.path.contains(".xcodeproj/") { continue }
            if extensions.contains(url.pathExtension) { result.append(url) }
        }
        return result
    }

    func testNoEmDashesOrEnDashesAnywhere() throws {
        let targets = files(under: "apple", extensions: ["swift", "yml", "md", "plist", "json"])
            + files(under: "docs", extensions: ["md", "json", "svg"])
            + files(under: "skills", extensions: ["md", "sh", "example"])
            + ["README.md", "LICENSE", "CLAUDE.md"].map { repoRoot.appendingPathComponent($0) }
        XCTAssertFalse(targets.isEmpty)
        for url in targets {
            let text = try String(contentsOf: url, encoding: .utf8)
            for (index, line) in text.components(separatedBy: "\n").enumerated()
            where line.contains("\u{2014}") || line.contains("\u{2013}") {
                XCTFail("dash in \(url.path):\(index + 1): \(line)")
            }
        }
    }

    /// Words the person should never see in the app. Comments may use them; string literals may not.
    func testAppTextUsesPlainLanguage() throws {
        let forbidden = ["PKDrawing", "PencilKit", "strokes.json", "pkdrawing", "bookmark", "OCR",
                         "VNRecognize", "schema", "sidecar", "vault", "Vault"]
        let literal = try NSRegularExpression(pattern: #""(?:[^"\\\n]|\\.)*""#)
        let appFiles = files(under: "apple/DephxNotes", extensions: ["swift"])
        for url in appFiles {
            let text = try String(contentsOf: url, encoding: .utf8)
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                if code.hasPrefix("//") || code.hasPrefix("///") { continue }
                let range = NSRange(line.startIndex..., in: line)
                for match in literal.matches(in: line, range: range) {
                    guard let r = Range(match.range, in: line) else { continue }
                    // Interpolated code like \(model.vaultName) is not visible text.
                    let value = String(line[r]).replacingOccurrences(of: #"\\\([^)]*\)"#, with: "",
                                                                     options: .regularExpression)
                    // Storage keys and identifiers are not shown to the person.
                    if value.contains(".") && !value.contains(" ") { continue }
                    if value.hasPrefix("\"vault.") { continue }
                    for word in forbidden where value.contains(word) {
                        XCTFail("internal term \"\(word)\" in \(url.lastPathComponent):\(index + 1): \(value)")
                    }
                }
            }
        }
    }
}
