import XCTest
@testable import DephxKit

final class BibleStoreTests: XCTestCase {
    func testBundledKJVLoadsAll66BooksAnd31102Verses() throws {
        let store = try BibleStore.loadBundledKJV()
        XCTAssertEqual(store.bookCount, 66)
        XCTAssertEqual(store.verseCount, 31_102)
    }

    func testCanonicalAndAbbreviatedLookupsReturnExactKJVText() {
        let store = BibleStore.shared
        let cor = store.lookup("1 Cor 15:56")
        XCTAssertEqual(cor?.reference, "1 Corinthians 15:56")
        XCTAssertEqual(cor?.text, "The sting of death is sin; and the strength of sin is the law.")

        let gen = store.lookup("Gen. 2:17")
        XCTAssertEqual(gen?.reference, "Genesis 2:17")
        XCTAssertTrue(gen?.text.contains("thou shalt surely die") == true)

        let ps = store.lookup("Psalm 23:1")
        XCTAssertEqual(ps?.reference, "Psalms 23:1")
        XCTAssertEqual(ps?.text, "The LORD is my shepherd; I shall not want.")

        let jude = store.lookup("Jude 24")
        XCTAssertEqual(jude?.reference, "Jude 24")
        XCTAssertTrue(jude?.text.contains("able to keep you from falling") == true)
    }

    func testVerseRangeJoinsMultipleVersesCleanly() {
        let store = BibleStore.shared
        let rom = store.lookup("Romans 7:7-8")
        XCTAssertEqual(rom?.reference, "Romans 7:7-8")
        XCTAssertEqual(rom?.startVerse, 7)
        XCTAssertEqual(rom?.endVerse, 8)
        XCTAssertTrue(rom?.text.contains("I had not known sin") == true)
        XCTAssertTrue(rom?.text.contains("For without the law sin was dead") == true)
    }

    func testHallucinatedOrInvalidReferencesAreRejected() {
        let store = BibleStore.shared
        XCTAssertNil(store.lookup("Hezekiah 4:2"))
        XCTAssertNil(store.lookup("John 25:1"))
        XCTAssertNil(store.lookup("Genesis 1:99"))
        XCTAssertNil(store.lookup("Romans 7:9-5"))
        XCTAssertNil(store.lookup(""))
    }

    func testTranslationCatalogSearchAndBibleGatewayURL() {
        XCTAssertEqual(BibleTranslationCatalog.resolve("passion")?.code, "TPT")
        XCTAssertEqual(BibleTranslationCatalog.resolve("Amplified Classic")?.code, "AMPC")
        XCTAssertEqual(BibleTranslationCatalog.resolve("niv")?.code, "NIV")
        XCTAssertEqual(BibleTranslationCatalog.search("ampc").first?.code, "AMPC")
        XCTAssertTrue(BibleTranslationCatalog.search("passion").contains { $0.code == "TPT" })

        let url = BibleTranslationCatalog.bibleGatewayURL(reference: "1 Corinthians 15:56", versionCode: "AMPC")
        XCTAssertEqual(url?.host, "www.biblegateway.com")
        XCTAssertTrue(url?.absoluteString.contains("version=AMPC") == true)
        XCTAssertTrue(url?.absoluteString.contains("15%3A56") == true || url?.absoluteString.contains("15:56") == true)
    }
}
