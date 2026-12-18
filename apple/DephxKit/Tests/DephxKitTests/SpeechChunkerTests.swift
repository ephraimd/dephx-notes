import XCTest
@testable import DephxKit

final class SpeechChunkerTests: XCTestCase {
    private func frame(seconds: Double, sampleRate: Int = 16_000, value: Int16 = 500) -> [Int16] {
        [Int16](repeating: value, count: Int(Double(sampleRate) * seconds))
    }

    func testNonSpeechMusicFramesNeverProduceAudioChunk() {
        let chunker = SpeechChunker()
        for _ in 0..<20 {
            XCTAssertNil(chunker.append(samples: frame(seconds: 0.5, value: 4000), isSpeech: false))
        }
        XCTAssertNil(chunker.flush())
    }

    func testBriefBurstShorterThanMinimumSpeechIsDropped() {
        let chunker = SpeechChunker()
        XCTAssertNil(chunker.append(samples: frame(seconds: 0.4), isSpeech: true))
        XCTAssertNil(chunker.append(samples: frame(seconds: 1.0, value: 0), isSpeech: false))
    }

    func testSpokenSentenceFollowedByPauseEmitsValidWAV() {
        let chunker = SpeechChunker()
        XCTAssertNil(chunker.append(samples: frame(seconds: 0.2, value: 10), isSpeech: false))
        XCTAssertNil(chunker.append(samples: frame(seconds: 1.5, value: 1200), isSpeech: true))
        let wav = chunker.append(samples: frame(seconds: 0.9, value: 0), isSpeech: false)
        XCTAssertNotNil(wav)
        if let wav {
            XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF")
            XCTAssertEqual(String(decoding: wav[8..<12], as: UTF8.self), "WAVE")
            XCTAssertGreaterThan(wav.count, 44)
        }
    }

    func testContinuousSpeechCutsAtMaxLengthWithOverlap() {
        let chunker = SpeechChunker()
        var emitted: [Data] = []
        for _ in 0..<18 {
            if let wav = chunker.append(samples: frame(seconds: 1.0, value: 800), isSpeech: true) {
                emitted.append(wav)
            }
        }
        XCTAssertGreaterThanOrEqual(emitted.count, 2)
    }

    func testSermonWindowDropsExpiredEntries() {
        var window = SermonWindow(windowDuration: 45)
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        window.append("Old intro remark", at: t0)
        window.append("The strength of sin is the law", at: t0.addingTimeInterval(50))
        let text = window.combinedText(asOf: t0.addingTimeInterval(55))
        XCTAssertFalse(text.contains("Old intro"))
        XCTAssertTrue(text.contains("strength of sin"))
    }
}
