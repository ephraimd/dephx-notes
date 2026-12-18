import Foundation

/// Pure in-memory speech chunker over 16 kHz mono Int16 PCM audio paired with an `isSpeech`
/// classification signal (from on-device SoundAnalysis speech-vs-music gating).
///
/// Audio is never written to disk. Keeps a short pre-roll buffer so sentence openings are not
/// clipped, flushes on a natural breath pause or at the maximum chunk duration (with overlap so
/// quotes are not sliced in half), and drops brief non-speech bursts like coughs or claps.
public final class SpeechChunker {
    public struct Config: Sendable {
        public var sampleRate: Int = 16_000
        public var trailingSilenceSeconds: Double = 0.55
        public var maxChunkSeconds: Double = 5.5
        public var overlapSeconds: Double = 0.75
        public var minSpeechSeconds: Double = 0.9
        /// Longer than the 0.50s SoundAnalysis window so opening syllables are never clipped.
        public var preRollSeconds: Double = 0.75
        /// Reject near-silent microphone hum so the transcription model never hallucinates on quiet audio.
        public var minRMS: Float = 0.004

        public init() {}
    }

    public let config: Config
    private var preRoll: [Int16] = []
    private var activeSamples: [Int16] = []
    private var spokenSampleCount = 0
    private var trailingSilentSamples = 0
    private var isRecordingSpeech = false

    private var preRollLimit: Int { Int(Double(config.sampleRate) * config.preRollSeconds) }
    private var silenceFlushSamples: Int { Int(Double(config.sampleRate) * config.trailingSilenceSeconds) }
    private var maxChunkSamples: Int { Int(Double(config.sampleRate) * config.maxChunkSeconds) }
    private var overlapSamples: Int { Int(Double(config.sampleRate) * config.overlapSeconds) }
    private var minSpeechSamples: Int { Int(Double(config.sampleRate) * config.minSpeechSeconds) }

    public init(config: Config = Config()) {
        self.config = config
    }

    /// Feeds PCM samples and whether the classifier currently hears speech (as opposed to silence
    /// or background church music). Returns a ready WAV chunk in memory when a thought completes.
    public func append(samples: [Int16], isSpeech: Bool) -> Data? {
        guard !samples.isEmpty else { return nil }

        if !isRecordingSpeech {
            if isSpeech {
                isRecordingSpeech = true
                activeSamples = preRoll
                activeSamples.append(contentsOf: samples)
                preRoll.removeAll(keepingCapacity: true)
                spokenSampleCount = samples.count
                trailingSilentSamples = 0
            } else {
                appendPreRoll(samples)
                return nil
            }
        } else {
            activeSamples.append(contentsOf: samples)
            if isSpeech {
                spokenSampleCount += samples.count
                trailingSilentSamples = 0
            } else {
                trailingSilentSamples += samples.count
            }
        }

        // Flush on natural breath pause.
        if trailingSilentSamples >= silenceFlushSamples {
            return finishChunk(keepOverlap: false)
        }

        // Cap continuous speech at maxChunkSeconds, carrying a short overlap into the next chunk.
        if activeSamples.count >= maxChunkSamples {
            return finishChunk(keepOverlap: true)
        }

        return nil
    }

    /// Flushes any pending spoken audio (for example when pausing listening) and clears buffers.
    public func flush() -> Data? {
        guard isRecordingSpeech else {
            reset()
            return nil
        }
        return finishChunk(keepOverlap: false)
    }

    /// Discards all buffered audio immediately.
    public func reset() {
        preRoll.removeAll(keepingCapacity: false)
        activeSamples.removeAll(keepingCapacity: false)
        spokenSampleCount = 0
        trailingSilentSamples = 0
        isRecordingSpeech = false
    }

    private func appendPreRoll(_ samples: [Int16]) {
        preRoll.append(contentsOf: samples)
        let overflow = preRoll.count - preRollLimit
        if overflow > 0 { preRoll.removeFirst(overflow) }
    }

    private func finishChunk(keepOverlap: Bool) -> Data? {
        let enoughSpeech = spokenSampleCount >= minSpeechSamples && Self.rms(activeSamples) >= config.minRMS
        let encoded = enoughSpeech ? Self.encodeWAV(samples: activeSamples, sampleRate: config.sampleRate) : nil

        if keepOverlap && overlapSamples > 0 && activeSamples.count > overlapSamples {
            let tail = Array(activeSamples.suffix(overlapSamples))
            activeSamples = tail
            spokenSampleCount = tail.count
            trailingSilentSamples = 0
            isRecordingSpeech = true
        } else {
            activeSamples.removeAll(keepingCapacity: true)
            spokenSampleCount = 0
            trailingSilentSamples = 0
            isRecordingSpeech = false
        }
        return encoded
    }

    private static func rms(_ samples: [Int16]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Double = 0
        for s in samples {
            let v = Double(s) / 32768.0
            sum += v * v
        }
        return Float(sqrt(sum / Double(samples.count)))
    }

    /// Encodes 16-bit signed little-endian mono PCM into a standard 44-byte RIFF WAV container.
    public static func encodeWAV(samples: [Int16], sampleRate: Int) -> Data {
        let dataSize = UInt32(samples.count * 2)
        let chunkSize = 36 + dataSize
        let byteRate = UInt32(sampleRate * 2)
        let blockAlign: UInt16 = 2
        let bitsPerSample: UInt16 = 16
        let channels: UInt16 = 1
        let audioFormat: UInt16 = 1

        var wav = Data(capacity: 44 + Int(dataSize))
        wav.append(contentsOf: "RIFF".utf8)
        wav.appendLE(chunkSize)
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        wav.appendLE(UInt32(16))
        wav.appendLE(audioFormat)
        wav.appendLE(channels)
        wav.appendLE(UInt32(sampleRate))
        wav.appendLE(byteRate)
        wav.appendLE(blockAlign)
        wav.appendLE(bitsPerSample)
        wav.append(contentsOf: "data".utf8)
        wav.appendLE(dataSize)
        samples.withUnsafeBytes { wav.append(contentsOf: $0) }
        return wav
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
