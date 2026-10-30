//
//  AudioEngine.swift
//  LayRuna — end-game core (docs/END_GAME_SPEC.md §3)
//
//  The ONLY owner of AVAudioSession and the microphone. Every feature (lessons, Café, flashcards,
//  games, placement) plays and listens through here instead of configuring audio itself — the
//  old app had six places doing that, and they kept switching each other off.
//
//  • One session for the whole app run: .playAndRecord, speaker, Bluetooth, and .mixWithOthers so
//    the live tutor's web view (its own audio) keeps playing alongside.
//  • One AVAudioEngine with voice processing (echo cancellation): the learner can talk over the
//    tutor (hands-free barge-in) without the mic hearing the tutor's own voice.
//  • Playback of tutor audio (MP3, WAV or raw 16 kHz PCM) with an output level for the portrait.
//  • Listening with voice-activity detection: hands-free turns open/close by themselves; tap-to-talk
//    ends the turn explicitly. Each turn is delivered as 16 kHz mono 16-bit PCM.
//

import AVFoundation
import Combine
import Foundation

/// One spoken turn from the learner, 16 kHz mono s16le PCM.
nonisolated struct Utterance: Sendable {
    let pcm16k: Data
    var duration: TimeInterval { Double(pcm16k.count) / 32_000 }
}

enum AudioEngineError: LocalizedError {
    case microphoneDenied
    case unplayable
    case engine(String)

    var errorDescription: String? {
        switch self {
        case .microphoneDenied: return "Microphone access is off"
        case .unplayable: return "This audio couldn't be played"
        case .engine(let detail): return "Audio engine: \(detail)"
        }
    }
}

@MainActor
final class AudioEngine: ObservableObject {
    static let shared = AudioEngine()

    // MARK: Published state (for UI: speaking animation, mic meter)
    @Published private(set) var isPlaying = false
    @Published private(set) var isListening = false
    @Published private(set) var learnerIsSpeaking = false
    /// 0…1, smoothed. Tutor voice level (drives the portrait's speaking animation).
    @Published private(set) var outputLevel: Float = 0
    /// 0…1, smoothed. Microphone level (drives the mic meter).
    @Published private(set) var inputLevel: Float = 0

    // MARK: Engine
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let playerFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var engineReady = false
    private var playbackToken = 0
    private var playbackContinuation: CheckedContinuation<Void, Never>?

    private let vad = VoiceActivityDetector()
    private var onSpeechStart: (() -> Void)?
    private var onUtterance: ((Utterance) -> Void)?
    private var observers: [NSObjectProtocol] = []

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playerFormat)
        observeSession()
    }

    // MARK: - Session

    /// Configures the app-wide audio session once. Safe to call repeatedly.
    func prepare() throws {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
        if session.category != .playAndRecord || session.mode != .default || session.categoryOptions != options {
            try session.setCategory(.playAndRecord, mode: .default, options: options)
        }
        try session.setActive(true)
        try startEngineIfNeeded()
    }

    /// Echo cancellation is only needed when the tutor plays through the phone's own speaker.
    /// With headphones or Bluetooth there's no echo — and voice processing would pull the audio
    /// route off Bluetooth (seen on device), so it stays off there.
    /// Also off while the live video tutor is on screen: her voice plays through WebKit, which the
    /// echo canceller can't hear anyway, and switching voice processing on interrupts WebKit's
    /// media — seen on device as the live video freezing at 0.8 s.
    private var wantsVoiceProcessing: Bool {
        if LiveTutorController.shared.state != .off { return false }
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        return outputs.allSatisfy { $0 == .builtInSpeaker || $0 == .builtInReceiver }
    }

    private func startEngineIfNeeded() throws {
        if !engineReady {
            installOutputMeter()
            engineReady = true
        }
        let wantVP = wantsVoiceProcessing
        if engine.inputNode.isVoiceProcessingEnabled != wantVP {
            if engine.isRunning { engine.stop() }
            do {
                try engine.inputNode.setVoiceProcessingEnabled(wantVP)
                if wantVP {
                    engine.inputNode.voiceProcessingOtherAudioDuckingConfiguration =
                        AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
                }
            } catch {
                print("⚠️ AudioEngine: voice processing \(wantVP ? "on" : "off") failed (\(error.localizedDescription))")
            }
            reinstallInputTapIfListening()
        }
        if engine.isRunning { return }
        engine.prepare()
        do { try engine.start() } catch { throw AudioEngineError.engine(error.localizedDescription) }
    }

    private func observeSession() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            Task { @MainActor in try? self?.prepare() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.engineReady = false
                try? self?.prepare()
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            // Route changed (headphones, Bluetooth): the engine stops itself. Never leave a line
            // "playing" forever (that froze the screen) — end it, then restart for the new route.
            Task { @MainActor in
                guard let self else { return }
                self.finishPlayback(self.playbackToken)
                self.reinstallInputTapIfListening()
                try? self.startEngineIfNeeded()
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in try? self?.startEngineIfNeeded() }
        })
    }

    // MARK: - Playback

    /// Plays tutor audio (MP3/M4A/WAV, or raw 16 kHz mono 16-bit PCM) and returns when it has finished
    /// or was stopped. Throws only if the audio can't be played at all.
    func play(_ data: Data) async throws {
        try prepare()
        let buffer = try await Task.detached(priority: .userInitiated) { [playerFormat] in
            try AudioDecoding.buffer(from: data, as: playerFormat)
        }.value
        stopPlayback()
        playbackToken += 1
        let token = playbackToken
        isPlaying = true
        if !engine.isRunning { try startEngineIfNeeded() }
        let seconds = Double(buffer.frameLength) / playerFormat.sampleRate
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            playbackContinuation = c
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor in self?.finishPlayback(token) }
            }
            if engine.isRunning, !player.isPlaying { player.play() }
            // Safety net: whatever happens to the audio route, the line ends.
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((seconds + 3) * 1_000_000_000))
                self?.finishPlayback(token)
            }
        }
    }

    /// Stops the tutor immediately (barge-in, screen closed).
    func stopPlayback() {
        guard isPlaying || player.isPlaying else { return }
        player.stop()
        finishPlayback(playbackToken)
    }

    private func finishPlayback(_ token: Int) {
        guard token == playbackToken, let c = playbackContinuation else { return }
        playbackContinuation = nil
        isPlaying = false
        outputLevel = 0
        c.resume()
    }

    private func installOutputMeter() {
        player.installTap(onBus: 0, bufferSize: 1024, format: playerFormat) { [weak self] buffer, _ in
            let level = AudioDecoding.rms(buffer)
            Task { @MainActor in
                guard let self else { return }
                self.outputLevel = self.isPlaying ? self.outputLevel * 0.6 + level * 0.4 : 0
            }
        }
    }

    // MARK: - Listening

    /// Starts listening. Hands-free: turns end on their own after a short silence. Tap-to-talk: call
    /// `finishTurn()` when the learner taps again. `onSpeechStart` fires when the learner starts talking
    /// (use it for barge-in); `onUtterance` delivers each finished turn.
    func startListening(handsFree: Bool,
                        onSpeechStart: @escaping () -> Void,
                        onUtterance: @escaping (Utterance) -> Void) async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw AudioEngineError.microphoneDenied }
        try prepare()
        stopListening()
        self.onSpeechStart = onSpeechStart
        self.onUtterance = onUtterance

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioEngineError.engine("no microphone input") }
        vad.reset(handsFree: handsFree, inputFormat: format)
        listeningHandsFree = handsFree
        installInputTap(format: format)
        isListening = true
    }

    private var listeningHandsFree = true

    private func installInputTap(format: AVAudioFormat) {
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, vad] buffer, _ in
            let events = vad.process(buffer)
            let level = vad.lastLevel
            Task { @MainActor in self?.handle(events, level: level) }
        }
    }

    /// The input format changes with the route / voice processing: re-attach the mic tap.
    private func reinstallInputTapIfListening() {
        guard isListening else { return }
        engine.inputNode.removeTap(onBus: 0)
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        vad.reset(handsFree: listeningHandsFree, inputFormat: format)
        installInputTap(format: format)
    }

    /// Tap-to-talk: end the learner's turn now and deliver what they said.
    func finishTurn() {
        let events = vad.flush()
        handle(events, level: 0)
    }

    /// Stops the microphone without delivering a turn.
    func stopListening() {
        guard isListening else { return }
        engine.inputNode.removeTap(onBus: 0)
        vad.reset(handsFree: true, inputFormat: nil)
        isListening = false
        learnerIsSpeaking = false
        inputLevel = 0
        onSpeechStart = nil
        onUtterance = nil
    }

    private func handle(_ events: [VoiceActivityDetector.Event], level: Float) {
        inputLevel = inputLevel * 0.5 + level * 0.5
        for e in events {
            switch e {
            case .speechStarted:
                learnerIsSpeaking = true
                onSpeechStart?()
            case .utterance(let u):
                learnerIsSpeaking = false
                onUtterance?(u)
            case .discarded:
                learnerIsSpeaking = false
            }
        }
    }
}

// MARK: - Voice activity detection (audio thread)

/// Energy-based voice-activity detection with an adaptive noise floor. Runs on the audio thread;
/// all state is behind a lock. Converts captured audio to 16 kHz mono PCM as it goes.
nonisolated final class VoiceActivityDetector: @unchecked Sendable {
    enum Event: Sendable { case speechStarted, utterance(Utterance), discarded }

    private let lock = NSLock()
    private var handsFree = true
    private var converter: AVAudioConverter?
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private var noiseFloor: Float = 0.004
    private var speaking = false
    private var aboveMs: Double = 0
    private var belowMs: Double = 0
    private var captured = Data()
    private var preRoll = Data()          // ~300 ms before speech start, so first syllables aren't cut
    private(set) var lastLevel: Float = 0

    // Tuning
    private let startAfterMs: Double = 120
    /// Learners pause mid-sentence to find the next word: 0.8 s cut them off (seen on device).
    /// A turn ends after 1.8 s of silence — 2.2 s while they've said less than 1.5 s (still
    /// forming the sentence). Tapping the mic ends a turn straight away.
    private let endAfterSilenceMs: Double = 1_800
    private let endAfterSilenceShortTurnMs: Double = 2_200
    private let shortTurnSeconds: Double = 1.5
    private let minSpeechSeconds: Double = 0.3
    private let maxSpeechSeconds: Double = 20
    private let preRollBytes = 9_600        // 300 ms at 16 kHz s16

    func reset(handsFree: Bool, inputFormat: AVAudioFormat?) {
        lock.lock(); defer { lock.unlock() }
        self.handsFree = handsFree
        converter = inputFormat.flatMap { AVAudioConverter(from: $0, to: outFormat) }
        speaking = false; aboveMs = 0; belowMs = 0
        captured = Data(); preRoll = Data()
        // Tap-to-talk: the learner chose to speak, so record from the first sample.
        if !handsFree { speaking = true }
    }

    func process(_ buffer: AVAudioPCMBuffer) -> [Event] {
        lock.lock(); defer { lock.unlock() }
        let level = AudioDecoding.rms(buffer)
        lastLevel = level
        let ms = Double(buffer.frameLength) / buffer.format.sampleRate * 1000
        let pcm = convert(buffer)
        var events: [Event] = []

        let startThreshold = max(noiseFloor * 3.0, 0.012)
        let endThreshold = max(noiseFloor * 2.0, 0.008)

        if !speaking {
            noiseFloor = noiseFloor * 0.95 + min(level, 0.05) * 0.05
            preRoll.append(pcm)
            if preRoll.count > preRollBytes { preRoll.removeFirst(preRoll.count - preRollBytes) }
            aboveMs = level > startThreshold ? aboveMs + ms : 0
            if aboveMs >= startAfterMs {
                speaking = true; belowMs = 0
                captured = preRoll; preRoll = Data()
                events.append(.speechStarted)
            }
            return events
        }

        captured.append(pcm)
        let seconds = Double(captured.count) / 32_000
        if handsFree {
            belowMs = level < endThreshold ? belowMs + ms : 0
            let needed = seconds - belowMs / 1000 < shortTurnSeconds ? endAfterSilenceShortTurnMs : endAfterSilenceMs
            if belowMs >= needed || seconds >= maxSpeechSeconds {
                events.append(finishLocked())
            }
        } else if seconds >= maxSpeechSeconds {
            events.append(finishLocked())
        }
        return events
    }

    /// Ends the current turn (tap-to-talk) and returns it.
    func flush() -> [Event] {
        lock.lock(); defer { lock.unlock() }
        guard speaking || !captured.isEmpty else { return [] }
        return [finishLocked()]
    }

    private func finishLocked() -> Event {
        let data = captured
        captured = Data(); preRoll = Data()
        speaking = false
        aboveMs = 0; belowMs = 0
        let seconds = Double(data.count) / 32_000
        return seconds >= minSpeechSeconds ? .utterance(Utterance(pcm16k: data)) : .discarded
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> Data {
        guard let converter else { return Data() }
        let ratio = outFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return Data() }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let ch = out.int16ChannelData, out.frameLength > 0 else { return Data() }
        return Data(bytes: ch[0], count: Int(out.frameLength) * 2)
    }
}

// MARK: - Decoding helpers

nonisolated enum AudioDecoding {
    /// RMS level of a buffer, mapped to 0…1.
    static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        let n = Int(buffer.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        if let f = buffer.floatChannelData {
            for i in 0..<n { sum += f[0][i] * f[0][i] }
        } else if let s = buffer.int16ChannelData {
            for i in 0..<n { let v = Float(s[0][i]) / 32_768; sum += v * v }
        }
        let rms = (sum / Float(n)).squareRoot()
        return min(1, max(0, (rms - 0.003) * 6))
    }

    /// Decodes tutor audio into a buffer in `format`. Accepts compressed files (MP3/M4A/WAV) or
    /// raw 16 kHz mono s16le PCM (what the server returns while the live tutor is on screen).
    static func buffer(from data: Data, as format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        if isRawPCM(data) { return try convert(pcm16k: data, to: format) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tts-\(UUID().uuidString).audio")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0,
              let src = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw AudioEngineError.unplayable
        }
        try file.read(into: src)
        return try resample(src, to: format)
    }

    /// Raw PCM from the server has no container header (MP3 starts with ID3/frame sync, WAV with RIFF).
    static func isRawPCM(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let b = [UInt8](data.prefix(4))
        if b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33 { return false }      // "ID3"
        if b[0] == 0xFF && (b[1] & 0xE0) == 0xE0 { return false }             // MP3 frame
        if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 { return false } // "RIFF"
        return true
    }

    static func convert(pcm16k: Data, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let inFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
        let frames = AVAudioFrameCount(pcm16k.count / 2)
        guard frames > 0, let src = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: frames) else { throw AudioEngineError.unplayable }
        src.frameLength = frames
        pcm16k.withUnsafeBytes { raw in
            if let base = raw.baseAddress { memcpy(src.int16ChannelData![0], base, Int(frames) * 2) }
        }
        return try resample(src, to: format)
    }

    static func resample(_ src: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        if src.format == format { return src }
        guard let converter = AVAudioConverter(from: src.format, to: format) else { throw AudioEngineError.unplayable }
        let capacity = AVAudioFrameCount(Double(src.frameLength) * format.sampleRate / src.format.sampleRate) + 4096
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { throw AudioEngineError.unplayable }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true
            status.pointee = .haveData
            return src
        }
        if let error { throw error }
        return out
    }

    /// 16 kHz mono s16le PCM → WAV (Azure Speech REST input).
    static func wav(pcm16k pcm: Data) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + pcm.count)); d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(16_000); u32(32_000); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(UInt32(pcm.count)); d.append(pcm)
        return d
    }

    /// 16 kHz mono s16le PCM → M4A/AAC file data (server Whisper fallback input).
    static func m4a(pcm16k pcm: Data) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("utt-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let inFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000]
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
            let frames = AVAudioFrameCount(pcm.count / 2)
            guard let buf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: frames) else { throw AudioEngineError.unplayable }
            buf.frameLength = frames
            pcm.withUnsafeBytes { raw in if let base = raw.baseAddress { memcpy(buf.int16ChannelData![0], base, Int(frames) * 2) } }
            try file.write(from: buf)
        }
        return try Data(contentsOf: url)
    }
}
