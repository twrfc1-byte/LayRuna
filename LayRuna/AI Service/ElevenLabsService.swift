// ElevenLabsService.swift
// LayRuna - Text-to-Speech Service
// COMPLETE REPLACEMENT FILE - FIXED VERSION (Feb 3, 2026)
//
// FIXES APPLIED:
// ✅ Exponential backoff retry (2 → 5 attempts)
// ✅ Rate limiting protection (500ms between requests)
// ✅ Audio data validation before playback
// ✅ Audio session validation before API calls
// ✅ Increased timeout (10s → 15s)
// ✅ Uses LayRunaConfig instead of Info.plist for API key

import Foundation
import AVFoundation
import Combine
import Supabase

// MARK: - Voice Models

/// Voice metadata from ElevenLabs API
struct ElevenLabsVoice: Codable, Identifiable {
    let voice_id: String
    let name: String
    let labels: [String: String]?
    
    var id: String { voice_id }
    
    /// Get the accent from labels (e.g., "spanish", "mexican", "british")
    var accent: String? {
        labels?["accent"]?.lowercased()
    }
    
    /// Get the language from labels
    var language: String? {
        labels?["language"]?.lowercased()
    }
    
    /// Get gender from labels
    var gender: String? {
        labels?["gender"]?.lowercased()
    }
    
    /// Get use case from labels
    var useCase: String? {
        labels?["use case"]?.lowercased()
    }
    
    /// Get description from labels
    var voiceDescription: String? {
        labels?["description"]?.lowercased()
    }
}

struct ElevenLabsVoicesResponse: Codable {
    let voices: [ElevenLabsVoice]
}

// MARK: - ElevenLabs Service

/// Service for ElevenLabs text-to-speech.
/// TTS uses curated tutor + target-language voice IDs (`TutorVoiceCatalog`) — no full voice list required.
/// Optional `fetchVoices()` loads all account voices (e.g. for debugging or future settings). Falls back to iOS TTS if ElevenLabs fails.
final class ElevenLabsService: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = ElevenLabsService()
    static let preferredVoiceGenderKey = "LayRuna_preferred_voice_gender"   // "female" | "male" | "any"
    static let preferredVoiceRegionKey = "LayRuna_preferred_voice_region"   // free-text accent/region keyword or "auto"
    static let speechRateKey = "speechRate"                                   // 0.3...0.7 from settings slider
    
    // MARK: - Published Properties
    @Published var isSpeaking: Bool = false
    @Published var lastError: String?
    @Published var availableVoices: [ElevenLabsVoice] = []
    @Published var voicesLoaded: Bool = false
    
    // MARK: - Private Properties
    private let apiKey: String
    private var audioPlayer: AVAudioPlayer?
    private var tts: SpeechSynthesizerService { SpeechSynthesizerService.shared }
    
    // Track ElevenLabs availability
    private var useElevenLabs: Bool
    private var consecutiveFailures: Int = 0
    private let maxConsecutiveFailures = 3
    private var lastFailureAt: Date?
    /// Only real server/network failures count, and the pause is temporary (60 s) — a few
    /// hiccups must never leave the tutor on the robotic system voice for the whole session.
    private var tooManyRecentFailures: Bool {
        guard consecutiveFailures >= maxConsecutiveFailures, let last = lastFailureAt else { return false }
        if Date().timeIntervalSince(last) > 60 { consecutiveFailures = 0; return false }
        return true
    }
    
    // Callbacks
    private var onCompleteCallback: (() -> Void)?
    private var playbackContinuation: CheckedContinuation<Bool, Never>?
    private var playbackGeneration = 0

    /// While true, `audioPlayerDidFinishPlaying` skips `resetAudioSessionAfterPlayback()` so back-to-back lesson clips don't deactivate/reconfigure the session (avoids gaps/stutter).
    private var lessonPlaybackSkipsSessionReset = false

    private func playAndRecordSessionOptions() -> AVAudioSession.CategoryOptions {
        [.defaultToSpeaker, .allowBluetoothA2DP]
    }
    
    // 🔧 FIX: Improved retry configuration
    private let maxRetries = 2  // quick retry only — long backoffs meant long silences
    private let retryDelay: UInt64 = 500_000_000 // 0.5 seconds (base delay)
    
    // 🔧 FIX: Rate limiting to prevent API overload
    private var requestQueue = DispatchQueue(label: "com.LayRuna.elevenlabs", qos: .userInitiated)
    private var lastRequestTime: Date?
    private let minimumRequestInterval: TimeInterval = 0.5  // 500ms between requests
    
    // MARK: - Language Matching
    
    /// Maps language codes to possible accent/language labels in ElevenLabs
    /// This helps match voices when labels vary (e.g., "spanish" vs "spain" vs "castilian")
    private let languageKeywords: [String: [String]] = [
        "es": ["spanish", "spain", "español", "castilian", "mexican", "latin", "argentina", "colombia"],
        "en": ["english", "american", "british", "australian", "us", "uk"],
        "fr": ["french", "france", "français"],
        "de": ["german", "germany", "deutsch"],
        "it": ["italian", "italy", "italiano"],
        "pt": ["portuguese", "portugal", "brazil", "brazilian", "português"],
        "ja": ["japanese", "japan", "日本語"],
        "ko": ["korean", "korea", "한국어"],
        "zh": ["chinese", "mandarin", "cantonese", "中文"],
        "ar": ["arabic", "عربي"],
        "ru": ["russian", "russia", "русский"],
        "nl": ["dutch", "netherlands", "holland"],
        "pl": ["polish", "poland", "polski"],
        "ca": ["catalan", "català", "valencian"],
        "sv": ["swedish", "sweden", "svenska"],
        "da": ["danish", "denmark", "dansk"],
        "no": ["norwegian", "norway", "norsk"],
        "fi": ["finnish", "finland", "suomi"],
        "tr": ["turkish", "turkey", "türkçe"],
        "hi": ["hindi", "india", "हिन्दी"],
        "he": ["hebrew", "israel", "עברית"],
        "th": ["thai", "thailand", "ไทย"],
        "vi": ["vietnamese", "vietnam", "tiếng việt"],
        "id": ["indonesian", "indonesia"],
        "ms": ["malay", "malaysia"],
        "uk": ["ukrainian", "ukraine", "українська"],
        "cs": ["czech", "czechia", "čeština"],
        "el": ["greek", "greece", "ελληνικά"],
        "ro": ["romanian", "romania", "română"],
        "hu": ["hungarian", "hungary", "magyar"]
    ]
    
    // MARK: - Initialization
    
    override init() {
        // ✅ Load API key from LayRunaConfig
        let key = LayRunaConfig.elevenLabsKey
        self.apiKey = key
        // Speech goes through the `elevenlabs-tts` edge function (server key), so it's always available.
        self.useElevenLabs = true
        
        super.init()
        
        print("🔊 ElevenLabs Service Initialized")
        print("   API Key found: \(!apiKey.isEmpty)")
        
        if !apiKey.isEmpty {
            print("   API Key prefix: \(String(apiKey.prefix(15)))...")
            print("   Voice list: loaded on demand (tutor picker); TTS uses curated tutor+language IDs.")
        } else {
            print("   ⚠️ No API key - will use iOS TTS fallback")
        }
        
        configureAudioSession()
    }
    
    // MARK: - Fetch Voices from ElevenLabs API
    
    /// Fetch all available voices from your ElevenLabs account
    func fetchVoices() async {
        guard !apiKey.isEmpty else {
            print("⚠️ Cannot fetch voices - no API key")
            return
        }
        
        print("🔊 Fetching voices from ElevenLabs API...")
        
        guard let url = URL(string: "https://api.elevenlabs.io/v1/voices") else { return }
        
        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                print("❌ Invalid response fetching voices")
                return
            }
            
            if httpResponse.statusCode == 200 {
                let voicesResponse = try JSONDecoder().decode(ElevenLabsVoicesResponse.self, from: data)
                
                await MainActor.run {
                    self.availableVoices = voicesResponse.voices
                    self.voicesLoaded = true
                }
                
                print("✅ ElevenLabs: loaded \(voicesResponse.voices.count) voices (for accent picker only)")
                
            } else {
                print("❌ Failed to fetch voices: HTTP \(httpResponse.statusCode)")
                if let errorText = String(data: data, encoding: .utf8) {
                    print("   Error: \(errorText)")
                }
            }
        } catch {
            print("❌ Error fetching voices: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Voice Selection
    
    /// ElevenLabs voice for the **active** tutor and target language. No voice-list API call.
    func voiceId(for languageCode: String) -> String? {
        let id = TutorVoiceCatalog.resolvedVoiceId(
            personalityId: UserSession.shared.activeTutor.id,
            languageCode: languageCode
        )
        return id.isEmpty ? nil : id
    }
    
    /// ElevenLabs voice for a tutor + target language. Uses `TutorVoiceCatalog` (curated overrides + default multilingual voice per tutor). No voice-list API call.
    func voiceId(for personalityId: String, language: String) -> String {
        let id = TutorVoiceCatalog.resolvedVoiceId(personalityId: personalityId, languageCode: language)
        if id.isEmpty {
            print("⚠️ Empty voice id for tutor \(personalityId); using library default")
            return TutorPersonalityLibrary.voiceId(for: personalityId)
        }
        return id
    }

    /// Voices likely compatible with a target language/locale.
    func voicesForLanguage(_ languageCode: String) -> [ElevenLabsVoice] {
        guard !availableVoices.isEmpty else { return [] }
        let codeLower = languageCode.lowercased()
        let shortCode = codeLower.contains("-") ? String(codeLower.prefix(2)) : codeLower
        let keywords = languageKeywords[shortCode] ?? [shortCode]
        return availableVoices.filter { voice in
            let accent = (voice.accent ?? "").lowercased()
            let language = (voice.language ?? "").lowercased()
            let name = voice.name.lowercased()
            let desc = (voice.voiceDescription ?? "").lowercased()
            let combined = "\(accent) \(language) \(name) \(desc)"
            return keywords.contains(where: { combined.contains($0) })
        }
    }
    
    // MARK: - Audio Session
    
    private func configureAudioSession() {
        if LiveAudioSession.isHeld { LiveAudioSession.ensurePlayAndRecord(); return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .spokenAudio,
                options: playAndRecordSessionOptions()
            )
            try session.setActive(true)
            print("🔊 Audio session configured with Bluetooth support")
        } catch {
            print("❌ Failed to configure audio session: \(error)")
            lastError = "Audio configuration failed: \(error.localizedDescription)"
        }
    }
    
    /// Call when entering classroom / tutor lesson full-screen flow; pair with `endLessonPlaybackSessionCoalescing()` on dismiss or `stop()`.
    func beginLessonPlaybackSessionCoalescing() {
        lessonPlaybackSkipsSessionReset = true
        configureAudioSession()
        prepareForPlayback()
    }
    
    /// Restores normal post-playback session handling after a chained lesson.
    func endLessonPlaybackSessionCoalescing() {
        guard lessonPlaybackSkipsSessionReset else { return }
        lessonPlaybackSkipsSessionReset = false
        resetAudioSessionAfterPlayback()
    }
    
    func prepareForPlayback() {
        do {
            let session = AVAudioSession.sharedInstance()
            let currentRoute = session.currentRoute
            let hasHeadphones = currentRoute.outputs.contains { output in
                output.portType == .bluetoothA2DP ||
                output.portType == .bluetoothLE ||
                output.portType == .bluetoothHFP ||
                output.portType == .headphones ||
                output.portType == .airPlay
            }
            
            if hasHeadphones {
                print("🎧 Using headphones/Bluetooth for audio output")
            } else {
                try session.overrideOutputAudioPort(.speaker)
                print("🔊 Using speaker for audio output")
            }
        } catch {
            print("❌ Failed to prepare audio: \(error)")
        }
    }
    
    // MARK: - Public Speak Methods

    /// App-level rate slider (0.3...0.7) mapped to ElevenLabs speed (approx 0.8...1.1).
    private func elevenLabsSpeedFromUserSetting() -> Double {
        let raw = UserDefaults.standard.double(forKey: Self.speechRateKey)
        let rate = raw == 0 ? 0.5 : min(max(raw, 0.3), 0.7)
        let normalized = (rate - 0.3) / 0.4 // 0...1
        return 0.8 + normalized * 0.3
    }
    
    /// Speak text in the specified language
    func speak(_ text: String, language: String = "es") async {
        guard let voiceId = voiceId(for: language) else {
            // No matching voice - use iOS TTS
            print("⚠️ No ElevenLabs voice for \(language) - using iOS TTS")
            await speakWithiOSTTS(text: text, language: language)
            return
        }
        
        await speakWithVoice(text, voiceId: voiceId, language: language)
    }
    
    /// Speak text with a specific personality voice
    func speak(_ text: String, language: String, personalityId: String) async {
        let voiceId = self.voiceId(for: personalityId, language: language)
        
        if voiceId.isEmpty {
            print("⚠️ No voice available - using iOS TTS")
            await speakWithiOSTTS(text: text, language: language)
            return
        }
        
        await speakWithVoice(text, voiceId: voiceId, language: language)
    }
    
    /// Speak feedback in English
    func speakFeedback(_ text: String) async {
        await speak(text, language: "en")
    }

    private func speakWithVoice(_ text: String, voiceId: String, language: String) async {
        guard !text.isEmpty else { return }
        
        print("🔊 ElevenLabs speak request:")
        print("   Text: \(text.prefix(50))...")
        print("   Language: \(language)")
        print("   Voice ID: \(voiceId)")
        print("   Using ElevenLabs: \(useElevenLabs && !tooManyRecentFailures)")
        
        prepareForPlayback()
        
        await MainActor.run {
            isSpeaking = true
            lastError = nil
        }
        
        let shouldTryElevenLabs = useElevenLabs && !tooManyRecentFailures && !voiceId.isEmpty
        
        if shouldTryElevenLabs {
            let success = await speakWithElevenLabsRetry(text: text, voiceId: voiceId, language: language)
            if !success {
                await speakWithiOSTTS(text: text, language: language)
            }
        } else {
            if tooManyRecentFailures {
                print("⚠️ ElevenLabs paused for a minute after \(consecutiveFailures) server failures")
            }
            await speakWithiOSTTS(text: text, language: language)
        }
        
        await MainActor.run { isSpeaking = false }
    }
    
    /// Speak text with start and complete callbacks
    func speak(_ text: String, onStart: @escaping () -> Void, onComplete: @escaping () -> Void) async {
        await MainActor.run {
            onStart()
            isSpeaking = true
        }
        
        self.onCompleteCallback = onComplete
        prepareForPlayback()
        
        let voiceId = self.voiceId(for: UserSession.shared.activeTutor.id, language: "es")
        let shouldTryElevenLabs = useElevenLabs && !tooManyRecentFailures && !voiceId.isEmpty
        
        if shouldTryElevenLabs {
            await speakWithElevenLabs(text: text, voiceId: voiceId, completion: onComplete)
        } else {
            await speakWithiOSTTS(text: text, language: "es")
            await MainActor.run {
                isSpeaking = false
                onComplete()
            }
        }
    }
    
    // MARK: - iOS TTS Fallback
    
    private func speakWithiOSTTS(text: String, language: String) async {
        // If already a full locale (e.g. es-ES, pt-BR), use it; otherwise map short code
        let localeMap: [String: String] = [
            "es": "es-ES",
            "en": "en-US",
            "fr": "fr-FR",
            "de": "de-DE",
            "it": "it-IT",
            "pt": "pt-BR",
            "ja": "ja-JP",
            "ko": "ko-KR",
            "zh": "zh-CN",
            "ar": "ar-SA",
            "ru": "ru-RU",
            "nl": "nl-NL",
            "pl": "pl-PL",
            "ca": "ca-ES",
            "sv": "sv-SE",
            "da": "da-DK",
            "no": "nb-NO",
            "fi": "fi-FI",
            "tr": "tr-TR",
            "hi": "hi-IN",
            "he": "he-IL",
            "th": "th-TH",
            "vi": "vi-VN",
            "id": "id-ID",
            "ms": "ms-MY",
            "uk": "uk-UA",
            "cs": "cs-CZ",
            "el": "el-GR",
            "ro": "ro-RO",
            "hu": "hu-HU"
        ]
        
        let languageCode: String
        if language.contains("-") {
            languageCode = language
        } else {
            languageCode = localeMap[language] ?? "\(language)-\(language.uppercased())"
        }
        print("📱 Using iOS TTS fallback (\(languageCode))")
        
        await MainActor.run {
            tts.speak(text, languageCode: languageCode)
        }
        
        let estimatedDuration = UInt64(text.count) * 70_000_000
        try? await Task.sleep(nanoseconds: max(estimatedDuration, 500_000_000))
    }
    
    // MARK: - ElevenLabs API with Improved Retry Logic
    
    /// 🔧 FIX: Wait to avoid rate limiting
    private func waitForRateLimit() async {
        if let lastTime = lastRequestTime {
            let elapsed = Date().timeIntervalSince(lastTime)
            if elapsed < minimumRequestInterval {
                let waitTime = UInt64((minimumRequestInterval - elapsed) * 1_000_000_000)
                print("⏳ Rate limit: waiting \(Int((minimumRequestInterval - elapsed) * 1000))ms")
                try? await Task.sleep(nanoseconds: waitTime)
            }
        }
        lastRequestTime = Date()
    }
    
    /// 🔧 FIX: Improved retry logic with exponential backoff
    private func speakWithElevenLabsRetry(text: String, voiceId: String, language: String) async -> Bool {
        var delay: UInt64 = 500_000_000  // Start at 0.5s
        
        for attempt in 1...maxRetries {
            // Check if we should still try ElevenLabs
            guard isElevenLabsAvailable else {
                print("⚠️ ElevenLabs disabled due to too many failures")
                return false
            }
            
            // Rate limiting check
            await waitForRateLimit()
            
            // Try the request
            let success = await speakWithElevenLabsOnce(text: text, voiceId: voiceId)
            
            if success {
                // Success! Reset failure counter
                await MainActor.run {
                    consecutiveFailures = 0
                }
                return true
            }
            
            // Failed - increment failure counter
            await MainActor.run {
                consecutiveFailures += 1
                lastFailureAt = Date()
            }
            
            // Last attempt? Give up
            if attempt == maxRetries {
                print("⚠️ ElevenLabs failed after \(maxRetries) attempts (consecutive failures: \(consecutiveFailures))")
                return false
            }
            
            // Exponential backoff: 0.5s, 1s, 2s, 4s, 8s
            let waitSeconds = Double(delay) / 1_000_000_000
            print("🔄 Retry attempt \(attempt + 1) for ElevenLabs (waiting \(waitSeconds)s)")
            try? await Task.sleep(nanoseconds: delay)
            delay *= 2  // Double the delay for next retry
            
            // Cap at 8 seconds max
            if delay > 8_000_000_000 {
                delay = 8_000_000_000
            }
        }
        
        return false
    }
    
    // MARK: - Tutor Lesson Mode (fast fetch + preloaded playback)
    
    /// Lesson TTS via the shared `elevenlabs-tts` edge function — the same request the web app makes,
    /// so voice, model and speed match exactly and no ElevenLabs key lives in the app.
    /// While the live tutor is on screen the server returns 16 kHz PCM (Anam's format) directly,
    /// so the phone doesn't decode/resample anything.
    func fetchSpeechAudioDataFast(text: String, voiceId: String, timeoutSeconds: TimeInterval = 4) async -> Data? {
        guard !text.isEmpty else { return nil }
        let pcm = await MainActor.run { LiveTutorController.shared.wantsPCM }
        let timeout = max(timeoutSeconds, 12)
        // Short single phrases use the fast model; longer explanations mix the learner's language with
        // target phrases, and only the quality multilingual model switches languages naturally.
        let fast = text.count <= 80
        if fast, let data = await serverSpeech(text: text, voiceId: voiceId, fast: true, pcm: pcm, timeoutSeconds: timeout) {
            return data
        }
        if fast { print("⚠️ TTS (fast) failed; retrying quality model") }
        return await serverSpeech(text: text, voiceId: voiceId, fast: false, pcm: pcm, timeoutSeconds: timeout)
    }

    /// POST /functions/v1/elevenlabs-tts (signed-in user). Returns MP3, or raw PCM s16le 16 kHz when `pcm`.
    private func serverSpeech(text: String, voiceId: String, fast: Bool, pcm: Bool, timeoutSeconds: TimeInterval) async -> Data? {
        guard let access = try? await LayRunaSupabaseService.shared.client.auth.session.accessToken else { return nil }
        let url = LayRunaConfig.supabaseURL.appendingPathComponent("functions/v1/elevenlabs-tts")
        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        request.setValue(LayRunaConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        var body: [String: Any] = [
            "text": text,
            "voiceId": voiceId,
            "personalityId": UserSession.shared.activeTutor.id,
            // Locale being learned: the server picks the tutor's native voice for that dialect.
            "targetLocale": UserSession.shared.targetLanguage.code,
            "speed": elevenLabsSpeedFromUserSetting(),
        ]
        if fast { body["model"] = "fast" }
        if pcm { body["format"] = "pcm16" }
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let type = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
            guard (200..<300).contains(status), type.hasPrefix("audio/"), data.count > 256 else {
                print("⚠️ elevenlabs-tts failed: status=\(status) type=\(type) bytes=\(data.count)")
                return nil
            }
            return data
        } catch {
            await MainActor.run { self.lastError = error.localizedDescription }
            return nil
        }
    }

    /// Raw PCM from the server has no container header (MP3 starts with ID3/frame sync, WAV with RIFF).
    nonisolated static func isRawPCM(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let b = [UInt8](data.prefix(4))
        if b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33 { return false }      // "ID3"
        if b[0] == 0xFF && (b[1] & 0xE0) == 0xE0 { return false }             // MP3 frame
        if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 { return false } // "RIFF"
        return true
    }

    /// Wraps 16 kHz mono s16le PCM in a WAV header so AVAudioPlayer can play it locally.
    nonisolated static func wav(fromPCM16k pcm: Data) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + pcm.count)); d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(16_000); u32(32_000); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(UInt32(pcm.count)); d.append(pcm)
        return d
    }

    /// Play audio from `fetchSpeechAudioDataFast`. Returns whether playback completed successfully.
    func playPreloadedLessonAudio(_ data: Data) async -> Bool {
        prepareForPlayback()
        await MainActor.run {
            isSpeaking = true
            lastError = nil
        }
        let ok = await playAudioData(data)
        await MainActor.run { isSpeaking = false }
        return ok
    }
    
    /// 🔧 FIX: Single API request with validation
    private func speakWithElevenLabsOnce(text: String, voiceId: String) async -> Bool {
        guard !text.isEmpty else { return false }
        
        // 🔧 FIX: Validate audio session BEFORE making request
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback && session.category != .playAndRecord {
            // Fix the session instead of counting this as a voice failure.
            configureAudioSession()
        }
        
        let pcm = await MainActor.run { LiveTutorController.shared.wantsPCM }
        // Same model rule as VoiceService everywhere else: fast for short phrases, quality for explanations.
        guard let data = await serverSpeech(text: text, voiceId: voiceId, fast: text.count <= 80, pcm: pcm, timeoutSeconds: 15) else {
            return false   // a real server/network failure
        }
        print("✅ Tutor audio received: \(data.count) bytes")
        // The voice request worked. Whether playback then ran to the end (the learner may tap
        // the mic, or the screen may close) is NOT a voice failure — never retry or fall back for it.
        let played = await playAudioData(data)
        if !played { print("ℹ️ Tutor audio interrupted before the end") }
        return true
    }
    
    private func speakWithElevenLabs(text: String, voiceId: String, completion: (() -> Void)? = nil) async {
        guard !text.isEmpty else {
            completion?()
            return
        }
        
        let success = await speakWithElevenLabsRetry(text: text, voiceId: voiceId, language: "es")
        
        if !success {
            await speakWithiOSTTS(text: text, language: "es")
        }
        
        await MainActor.run {
            isSpeaking = false
            completion?()
        }
    }
    
    // MARK: - Audio Playback
    
    private func playAudioData(_ input: Data) async -> Bool {
        // Premium live tutor on screen: the face speaks this clip (same voice), no local playback.
        if Self.isRawPCM(input) {
            if await LiveTutorController.shared.speak(pcm16k: input) { return true }
        } else if await LiveTutorController.shared.speak(mp3: input) {
            return true
        }
        // Everything else plays through the app-wide AudioEngine (the one owner of the audio session).
        await MainActor.run { isSpeaking = true }
        playbackGeneration += 1
        let mine = playbackGeneration
        do {
            try await AudioEngine.shared.play(input)
        } catch {
            print("⚠️ Tutor audio playback failed: \(error.localizedDescription)")
            await MainActor.run { if mine == self.playbackGeneration { self.isSpeaking = false } }
            return false
        }
        let finished = mine == playbackGeneration
        await MainActor.run { if finished { self.isSpeaking = false } }
        return finished
    }
    
    // MARK: - AVAudioPlayerDelegate
    
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isSpeaking = false
            
            if let continuation = self.playbackContinuation {
                self.playbackContinuation = nil
                continuation.resume(returning: flag)
            }
            
            if !self.lessonPlaybackSkipsSessionReset {
                self.resetAudioSessionAfterPlayback()
            }
            self.onCompleteCallback?()
            self.onCompleteCallback = nil
        }
    }
    
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            print("❌ Audio decode error: \(error?.localizedDescription ?? "unknown")")
            self.isSpeaking = false
            self.lastError = error?.localizedDescription
            
            if let continuation = self.playbackContinuation {
                self.playbackContinuation = nil
                continuation.resume(returning: false)
            }
            
            if !self.lessonPlaybackSkipsSessionReset {
                self.resetAudioSessionAfterPlayback()
            }
            self.onCompleteCallback?()
            self.onCompleteCallback = nil
        }
    }
    
    private func resetAudioSessionAfterPlayback() {
        if LiveAudioSession.isHeld { return }   // never deactivate under the live tutor
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setActive(false, options: .notifyOthersOnDeactivation)
                Thread.sleep(forTimeInterval: 0.05)
                try session.setCategory(
                    .playAndRecord,
                    mode: .default,
                    options: self.playAndRecordSessionOptions()
                )
                try session.setActive(true)
                print("🔊 Audio session reset after playback - ready for recording")
            } catch {
                print("⚠️ Failed to reset audio session after playback: \(error)")
            }
        }
    }
    
    // MARK: - Control Methods
    
    func stop() {
        playbackGeneration += 1
        Task { @MainActor in AudioEngine.shared.stopPlayback() }
        if let continuation = playbackContinuation {
            playbackContinuation = nil
            continuation.resume(returning: false)
        }
        
        audioPlayer?.stop()
        audioPlayer = nil
        
        if lessonPlaybackSkipsSessionReset {
            lessonPlaybackSkipsSessionReset = false
            resetAudioSessionAfterPlayback()
        }
        tts.stop()
        isSpeaking = false
        onCompleteCallback = nil
        Task { @MainActor in LiveTutorController.shared.interrupt() }
    }
    
    func resetFailureCounter() {
        consecutiveFailures = 0
        print("🔄 ElevenLabs failure counter reset")
    }
    
    func setElevenLabsEnabled(_ enabled: Bool) {
        useElevenLabs = enabled
        if enabled {
            consecutiveFailures = 0
        }
        print("🔊 ElevenLabs \(useElevenLabs ? "enabled" : "disabled")")
    }
    
    var isElevenLabsAvailable: Bool {
        return useElevenLabs && !tooManyRecentFailures
    }
    
    /// Refresh voices from API (call if voices change in the ElevenLabs dashboard)
    func refreshVoices() async {
        await fetchVoices()
    }
    
    /// Legacy no-op: TTS no longer requires the full voice list. Accent/region UI uses `loadVoicesForAccentPreferencesIfNeeded()`.
    func ensureVoicesLoaded() async {}
    
    /// Legacy no-op at launch: avoids downloading every account voice on startup.
    func preloadVoicesForFirstUse(timeoutSeconds: TimeInterval = 6) async {
        _ = timeoutSeconds
    }
    
    /// Fetches the full voice list once (e.g. when opening **Choose tutor** for accent/region labels). Safe to call multiple times.
    func loadVoicesForAccentPreferencesIfNeeded() async {
        guard !apiKey.isEmpty else { return }
        guard !voicesLoaded || availableVoices.isEmpty else { return }
        await fetchVoices()
    }
}
