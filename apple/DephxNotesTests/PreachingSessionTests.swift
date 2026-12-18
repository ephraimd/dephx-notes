import DephxKit
import XCTest
@testable import DephxNotes

@MainActor
final class PreachingSessionTests: XCTestCase {
    private final class StubCapture: LiveAudioCapturing {
        var permission: MicrophonePermissionState = .granted
        var startCount = 0
        var stopCount = 0

        func requestPermission() async -> MicrophonePermissionState { permission }

        func start(onChunk: @escaping @Sendable (Data) -> Void, onInterrupted: @escaping @Sendable () -> Void) throws {
            startCount += 1
        }

        func stop() {
            stopCount += 1
        }
    }

    private func sampleInsight(ref: String, secondRef: String? = nil) -> ScriptureInsight {
        let p1 = PrimaryVerseAnalysis(reference: ref, text: "Verse text for \(ref)", why: "Context",
                                      propheticAngle: nil, supportingVerses: [])
        var list = [p1]
        if let secondRef {
            list.append(PrimaryVerseAnalysis(reference: secondRef, text: "Verse text for \(secondRef)", why: "Second",
                                             propheticAngle: nil, supportingVerses: []))
        }
        return ScriptureInsight(triggeredBy: "Sample quote", primaryVerses: list)
    }

    func testPauseStopsMicrophoneCompletely() async {
        let capture = StubCapture()
        let session = PreachingSession(audioCapture: capture, apiKeyProvider: { "test-key" })
        await session.startListening()
        XCTAssertTrue(session.isListening)
        XCTAssertEqual(capture.startCount, 1)

        session.pauseListening()
        XCTAssertFalse(session.isListening)
        XCTAssertEqual(capture.stopCount, 1)
    }

    func testMissingKeyPromptsSettingsWithoutStartingMic() async {
        let capture = StubCapture()
        let session = PreachingSession(audioCapture: capture, apiKeyProvider: { nil })
        await session.startListening()
        XCTAssertFalse(session.isListening)
        XCTAssertTrue(session.needsAPIKey)
        XCTAssertTrue(session.showingSettings)
        XCTAssertEqual(capture.startCount, 0)
    }

    func testHoldQueuesNewInsightWhileStillAllowingVoiceTranslationSwitch() {
        let session = PreachingSession(audioCapture: StubCapture(), apiKeyProvider: { "test-key" })
        let first = sampleInsight(ref: "1 Corinthians 15:56")
        let second = sampleInsight(ref: "Hebrews 9:22")

        session.apply(decision: .newInsight(first))
        XCTAssertEqual(session.currentInsight?.headlineReference, "1 Corinthians 15:56")

        session.toggleHold()
        XCTAssertTrue(session.isHeld)

        // New insight queues quietly rather than replacing the held card.
        session.apply(decision: .newInsight(second))
        XCTAssertEqual(session.currentInsight?.headlineReference, "1 Corinthians 15:56")
        XCTAssertEqual(session.queuedInsight?.headlineReference, "Hebrews 9:22")

        // Voice translation switch still works for the held verse.
        session.apply(decision: .switchTranslation(versionCode: "AMPC", targetReference: nil))
        XCTAssertEqual(session.bibleGatewayTarget?.reference, "1 Corinthians 15:56")
        XCTAssertEqual(session.bibleGatewayTarget?.translation.code, "AMPC")

        // Releasing Hold promotes the queued insight.
        session.dismissBibleGateway()
        session.toggleHold()
        XCTAssertFalse(session.isHeld)
        XCTAssertEqual(session.currentInsight?.headlineReference, "Hebrews 9:22")
        XCTAssertNil(session.queuedInsight)
    }

    func testBibleGatewayOpenQueuesIncomingInsight() {
        let session = PreachingSession(audioCapture: StubCapture(), apiKeyProvider: { "test-key" })
        let first = sampleInsight(ref: "1 Corinthians 15:56")
        let second = sampleInsight(ref: "Romans 8:1")

        session.apply(decision: .newInsight(first))
        session.openTranslation(BibleTranslationCatalog.resolve("NIV")!, for: "1 Corinthians 15:56")
        XCTAssertNotNil(session.bibleGatewayTarget)

        session.apply(decision: .newInsight(second))
        XCTAssertEqual(session.currentInsight?.headlineReference, "1 Corinthians 15:56")
        XCTAssertEqual(session.queuedInsight?.headlineReference, "Romans 8:1")
        XCTAssertNotNil(session.bibleGatewayTarget)
    }

    func testStayQuietAndMultiPrimaryTabsAndHistoryCap() {
        let session = PreachingSession(audioCapture: StubCapture(), apiKeyProvider: { "test-key" })
        let multi = sampleInsight(ref: "1 Corinthians 15:56", secondRef: "Isaiah 53:5")
        session.apply(decision: .newInsight(multi))
        session.selectedPrimaryIndex = 1
        XCTAssertEqual(session.activePrimaryVerse?.reference, "Isaiah 53:5")

        session.apply(decision: .stayQuiet(reason: "Audience greeting"))
        XCTAssertEqual(session.activePrimaryVerse?.reference, "Isaiah 53:5")

        for i in 1...20 {
            session.apply(decision: .newInsight(sampleInsight(ref: "Psalms 119:\(i)")))
        }
        XCTAssertEqual(session.history.count, PreachingSession.maxHistoryCount)
        XCTAssertEqual(session.selectedPrimaryIndex, 0)
    }
}
