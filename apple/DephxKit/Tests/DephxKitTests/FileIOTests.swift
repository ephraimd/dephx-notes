import XCTest
@testable import DephxKit

final class FileIOTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("fileio-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testWriteThenReadRoundTripsAndLeavesNoTempFiles() throws {
        let url = dir.appendingPathComponent("a/b/file.json")
        try FileIO.write(Data("one".utf8), to: url)
        try FileIO.write(Data("two".utf8), to: url)
        XCTAssertEqual(try FileIO.read(url), Data("two".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), ["file.json"])
    }

    func testUniqueNameNeverReusesExistingName() throws {
        XCTAssertEqual(FileIO.uniqueName(base: "Ideas", ext: "md", in: dir), "Ideas.md")
        try FileIO.write(Data(), to: dir.appendingPathComponent("Ideas.md"))
        XCTAssertEqual(FileIO.uniqueName(base: "Ideas", ext: "md", in: dir), "Ideas 2.md")
        try FileIO.write(Data(), to: dir.appendingPathComponent("Ideas 2.md"))
        XCTAssertEqual(FileIO.uniqueName(base: "Ideas", ext: "md", in: dir), "Ideas 3.md")
    }

    func testUniqueNameForFoldersHasNoExtension() throws {
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Work"), withIntermediateDirectories: false)
        XCTAssertEqual(FileIO.uniqueName(base: "Work", ext: nil, in: dir), "Work 2")
    }

    func testUniqueNameCountsICloudPlaceholdersAsTaken() throws {
        try FileIO.write(Data(), to: dir.appendingPathComponent(".Ideas.md.icloud"))
        XCTAssertEqual(FileIO.uniqueName(base: "Ideas", ext: "md", in: dir), "Ideas 2.md")
    }

    func testUniqueNameIsCaseInsensitive() throws {
        try FileIO.write(Data(), to: dir.appendingPathComponent("ideas.md"))
        XCTAssertEqual(FileIO.uniqueName(base: "Ideas", ext: "md", in: dir), "Ideas 2.md")
    }

    func testCleanTitleMakesAnyTitleAValidFileName() {
        XCTAssertEqual(FileIO.cleanTitle("Q3/Q4 plan"), "Q3-Q4 plan")
        XCTAssertEqual(FileIO.cleanTitle("a:b\\c"), "a-b-c")
        XCTAssertEqual(FileIO.cleanTitle("  ..hidden.  "), "hidden")
        XCTAssertEqual(FileIO.cleanTitle("tab\tand\nnewline"), "tab and newline")
        XCTAssertEqual(FileIO.cleanTitle("   "), "Untitled")
        XCTAssertEqual(FileIO.cleanTitle(""), "Untitled")
        XCTAssertEqual(FileIO.cleanTitle(String(repeating: "x", count: 300)).count, 120)
    }

    func testSafeChildRejectsTraversal() throws {
        XCTAssertThrowsError(try FileIO.safeChild("../escape.md", of: dir))
        XCTAssertThrowsError(try FileIO.safeChild("a/../../b.md", of: dir))
        XCTAssertThrowsError(try FileIO.safeChild("/etc/passwd", of: dir))
        XCTAssertThrowsError(try FileIO.safeChild("a//b", of: dir))
        XCTAssertEqual(try FileIO.safeChild("", of: dir).standardizedFileURL, dir.standardizedFileURL)
        XCTAssertEqual(try FileIO.safeChild("Work/Sub/A.md", of: dir).path, dir.appendingPathComponent("Work/Sub/A.md").path)
    }

    func testPlaceholderNaming() {
        let url = dir.appendingPathComponent("Work/Ideas.md")
        XCTAssertEqual(FileIO.placeholderURL(for: url).lastPathComponent, ".Ideas.md.icloud")
        XCTAssertEqual(FileIO.realName(ofPlaceholder: ".Ideas.md.icloud"), "Ideas.md")
        XCTAssertNil(FileIO.realName(ofPlaceholder: "Ideas.md"))
    }

    func testDownloadStateForLocalAndPlaceholderFiles() throws {
        let url = dir.appendingPathComponent("Ideas.md")
        XCTAssertEqual(FileIO.downloadState(of: url), .missing)
        try FileIO.write(Data(), to: FileIO.placeholderURL(for: url))
        XCTAssertEqual(FileIO.downloadState(of: url), .notDownloaded)
        try FileIO.write(Data("x".utf8), to: url)
        XCTAssertEqual(FileIO.downloadState(of: url), .current)
    }
}
