@preconcurrency import AVFoundation
import DephxKit
import Foundation
import SoundAnalysis

enum MicrophonePermissionState: Sendable {
    case granted
    case denied
}

protocol LiveAudioCapturing: AnyObject {
    func requestPermission() async -> MicrophonePermissionState
    func start(onChunk: @escaping @Sendable (Data) -> Void, onInterrupted: @escaping @Sendable () -> Void) throws
    func stop()
}

/// Captures live microphone audio strictly in memory using Apple Voice Processing (to suppress
/// room reverb and keyboard hum) paired with on-device SoundAnalysis speech-vs-music gating,
/// then feeds 16 kHz mono PCM into `SpeechChunker`. Nothing is ever written to disk.
final class LiveAudioCapture: NSObject, LiveAudioCapturing, SNResultsObserving, @unchecked Sendable {
    private let lock = NSLock()
    private let analysisQueue = DispatchQueue(label: "com.dephx.notes.audio-analysis", qos: .userInitiated)
    private let chunker = SpeechChunker()
    private var engine: AVAudioEngine?
    private var analyzer: SNAudioStreamAnalyzer?
    private var converter: AVAudioConverter?
    private var interruptionObserver: NSObjectProtocol?
    private var onChunk: (@Sendable (Data) -> Void)?
    private var onInterrupted: (@Sendable () -> Void)?
    private var lastSpeechDetectedAt: CFAbsoluteTime = 0
    private var soundAnalysisActive = false

    private static let speechIdentifiers: Set<String> = [
        "speech", "narration", "monologue", "conversation", "shout", "yell", "whispering"
    ]
    private static let speechHangoverSeconds: CFAbsoluteTime = 0.45
    private static let speechConfidenceThreshold: Double = 0.30
    /// Fallback RMS threshold only used when SoundAnalysis cannot initialize (e.g. simulator).
    private static let fallbackRMSThreshold: Float = 0.015

    func requestPermission() async -> MicrophonePermissionState {
        let granted = await AVAudioApplication.requestRecordPermission()
        return granted ? .granted : .denied
    }

    func start(onChunk: @escaping @Sendable (Data) -> Void, onInterrupted: @escaping @Sendable () -> Void) throws {
        stop()

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers])
        try session.setActive(true, options: [])

        let engine = AVAudioEngine()
        let input = engine.inputNode
        // Apple's hardware voice processing suppresses church room echo and background keyboard hum.
        try? input.setVoiceProcessingEnabled(true)

        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(domain: "LiveAudioCapture", code: 1)
        }
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                               sampleRate: Double(chunker.config.sampleRate),
                                               channels: 1,
                                               interleaved: true),
              let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw NSError(domain: "LiveAudioCapture", code: 2)
        }

        let streamAnalyzer = SNAudioStreamAnalyzer(format: inputFormat)
        var analysisReady = false
        if let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) {
            request.windowDuration = CMTime(seconds: 0.75, preferredTimescale: 1000)
            request.overlapFactor = 0.5
            if (try? streamAnalyzer.add(request, withObserver: self)) != nil {
                analysisReady = true
            }
        }

        lock.lock()
        self.engine = engine
        self.analyzer = analysisReady ? streamAnalyzer : nil
        self.soundAnalysisActive = analysisReady
        self.converter = converter
        self.onChunk = onChunk
        self.onInterrupted = onInterrupted
        self.lastSpeechDetectedAt = 0
        self.chunker.reset()
        lock.unlock()

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: nil
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw),
                  type == .began else { return }
            self?.handleInterruption()
        }

        let tapBufferSize = AVAudioFrameCount(max(1024, Int(inputFormat.sampleRate * 0.1)))
        input.installTap(onBus: 0, bufferSize: tapBufferSize, format: inputFormat) { [weak self] buffer, when in
            self?.process(buffer: buffer, at: when, targetFormat: targetFormat)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        lock.lock()
        let activeEngine = engine
        let observer = interruptionObserver
        engine = nil
        analyzer = nil
        converter = nil
        interruptionObserver = nil
        onChunk = nil
        onInterrupted = nil
        soundAnalysisActive = false
        chunker.reset()
        lock.unlock()

        if let observer { NotificationCenter.default.removeObserver(observer) }
        activeEngine?.inputNode.removeTap(onBus: 0)
        activeEngine?.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func handleInterruption() {
        lock.lock()
        let callback = onInterrupted
        lock.unlock()
        stop()
        callback?()
    }

    private func process(buffer: AVAudioPCMBuffer, at when: AVAudioTime, targetFormat: AVAudioFormat) {
        lock.lock()
        let activeAnalyzer = analyzer
        let useSoundAnalysis = soundAnalysisActive
        let activeConverter = converter
        let speechAge = CFAbsoluteTimeGetCurrent() - lastSpeechDetectedAt
        lock.unlock()

        if let activeAnalyzer, let bufferCopy = Self.copyBuffer(buffer) {
            let sampleTime = when.sampleTime
            analysisQueue.async {
                activeAnalyzer.analyze(bufferCopy, atAudioFramePosition: sampleTime)
            }
        }

        guard let activeConverter else { return }
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let outFrames = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrames) else { return }

        var provided = false
        var error: NSError?
        activeConverter.convert(to: converted, error: &error) { _, outStatus in
            if provided {
                outStatus.pointee = .noDataNow
                return nil
            }
            provided = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = converted.int16ChannelData else { return }
        let count = Int(converted.frameLength)
        guard count > 0 else { return }
        let samples = Array(UnsafeBufferPointer(start: channel[0], count: count))

        let isSpeech: Bool
        if useSoundAnalysis {
            isSpeech = speechAge <= Self.speechHangoverSeconds
        } else {
            isSpeech = Self.rms(samples) >= Self.fallbackRMSThreshold
        }

        lock.lock()
        let wav = chunker.append(samples: samples, isSpeech: isSpeech)
        let callback = onChunk
        lock.unlock()

        if let wav { callback?(wav) }
    }

    // MARK: - SNResultsObserving

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let classification = result as? SNClassificationResult else { return }
        let speechHeard = classification.classifications.contains {
            Self.speechIdentifiers.contains($0.identifier) && $0.confidence >= Self.speechConfidenceThreshold
        }
        if speechHeard {
            lock.lock()
            lastSpeechDetectedAt = CFAbsoluteTimeGetCurrent()
            lock.unlock()
        }
    }

    private static func copyBuffer(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength) else {
            return nil
        }
        copy.frameLength = source.frameLength
        let srcList = UnsafeMutableAudioBufferListPointer(source.mutableAudioBufferList)
        let dstList = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        guard srcList.count == dstList.count else { return nil }
        for index in 0..<srcList.count {
            let byteCount = Int(min(srcList[index].mDataByteSize, dstList[index].mDataByteSize))
            if let srcData = srcList[index].mData, let dstData = dstList[index].mData, byteCount > 0 {
                memcpy(dstData, srcData, byteCount)
            }
        }
        return copy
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
}
