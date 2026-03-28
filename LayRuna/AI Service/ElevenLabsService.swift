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
    
    // Callbacks
    private var onCompleteCallback: (() -> Void)?
    private var playbackContinuation: CheckedContinuation<Bool, Never>?

    // MARK: - Anam audio passthrough (Sofia / café only; gated by configureAnamAudioPassthrough)
    private let anamStateLock = NSLock()
    private var isAnamAudioPassthroughEnabled = false
    private var playbackPersonalityId: String?
    private var anamPassthroughStreamTask: Task<Void, Never>?
    private var anamPassthroughActiveForPlayback = false

    /// When Sofia uses Anam in WKWebView, add `.mixWithOthers` so activating the session for ElevenLabs (fallback) doesn't abort WebKit `video.play()` / WebRTC.
    private var cafeAnamWebViewActive = false
    
    /// While true, `audioPlayerDidFinishPlaying` skips `resetAudioSessionAfterPlayback()` so back-to-back lesson clips don't deactivate/reconfigure the session (avoids gaps/stutter).
    private var lessonPlaybackSkipsSessionReset = false

    /// Call from Practice Café when Anam `WKWebView` is shown (Sofia / friendly).
    func setCafeAnamWebViewActive(_ active: Bool) {
        cafeAnamWebViewActive = active
    }

    private func playAndRecordSessionOptions() -> AVAudioSession.CategoryOptions {
        var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]
        if cafeAnamWebViewActive {
            options.insert(.mixWithOthers)
        }
        return options
    }
    
    // 🔧 FIX: Improved retry configuration
    private let maxRetries = 5  // Increased from 2 to 5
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
        self.useElevenLabs = !key.isEmpty
        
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
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .spokenAudio,
                options: playAndRecordSessionOptions()
            )
            try session.setActive(true)
            print("🔊 Audio session configured with Bluetooth support\(cafeAnamWebViewActive ? " (+ mixWithOthers for Anam WebView)" : "")")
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
        
        await speakWithVoice(text, voiceId: voiceId, language: language, personalityId: nil)
    }
    
    /// Speak text with a specific personality voice
    func speak(_ text: String, language: String, personalityId: String) async {
        let voiceId = self.voiceId(for: personalityId, language: language)
        
        if voiceId.isEmpty {
            print("⚠️ No voice available - using iOS TTS")
            await speakWithiOSTTS(text: text, language: language)
            return
        }
        
        await speakWithVoice(text, voiceId: voiceId, language: language, personalityId: personalityId)
    }
    
    /// Speak feedback in English
    func speakFeedback(_ text: String) async {
        await speak(text, language: "en")
    }

    /// Enables forwarding of ElevenLabs PCM output to the Anam WKWebView (café + Sofia only).
    func configureAnamAudioPassthrough(enabled: Bool) {
        anamStateLock.lock()
        isAnamAudioPassthroughEnabled = enabled
        anamStateLock.unlock()
    }
    
    private func speakWithVoice(_ text: String, voiceId: String, language: String, personalityId: String? = nil) async {
        guard !text.isEmpty else { return }
        
        anamStateLock.lock()
        self.playbackPersonalityId = personalityId
        anamStateLock.unlock()
        defer {
            anamStateLock.lock()
            self.playbackPersonalityId = nil
            anamStateLock.unlock()
        }
        
        print("🔊 ElevenLabs speak request:")
        print("   Text: \(text.prefix(50))...")
        print("   Language: \(language)")
        print("   Voice ID: \(voiceId)")
        print("   Using ElevenLabs: \(useElevenLabs && consecutiveFailures < maxConsecutiveFailures)")
        
        prepareForPlayback()
        
        await MainActor.run {
            isSpeaking = true
            lastError = nil
        }
        
        let shouldTryElevenLabs = useElevenLabs && consecutiveFailures < maxConsecutiveFailures && !voiceId.isEmpty
        
        if shouldTryElevenLabs {
            let success = await speakWithElevenLabsRetry(text: text, voiceId: voiceId, language: language)
            if !success {
                await speakWithiOSTTS(text: text, language: language)
            }
        } else {
            if consecutiveFailures >= maxConsecutiveFailures {
                print("⚠️ ElevenLabs disabled due to \(consecutiveFailures) consecutive failures")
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
        let shouldTryElevenLabs = useElevenLabs && consecutiveFailures < maxConsecutiveFailures && !voiceId.isEmpty
        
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
    
    /// Lesson TTS: tries low-latency turbo first, then multilingual v2 if the account/voice rejects turbo.
    func fetchSpeechAudioDataFast(text: String, voiceId: String, timeoutSeconds: TimeInterval = 4) async -> Data? {
        guard !apiKey.isEmpty, !voiceId.isEmpty, !text.isEmpty else { return nil }
        print("🔊 ElevenLabs fast TTS request: voiceId=\(voiceId) chars=\(text.count)")
        if let data = await requestLessonSpeechAudio(text: text, voiceId: voiceId, modelId: "eleven_turbo_v2_5", timeoutSeconds: timeoutSeconds) {
            return data
        }
        print("⚠️ ElevenLabs turbo failed; retrying multilingual model")
        return await requestLessonSpeechAudio(text: text, voiceId: voiceId, modelId: "eleven_multilingual_v2", timeoutSeconds: timeoutSeconds)
    }
    
    private func requestLessonSpeechAudio(text: String, voiceId: String, modelId: String, timeoutSeconds: TimeInterval) async -> Data? {
        let urlString = "https://api.elevenlabs.io/v1/text-to-speech/\(voiceId)"
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.timeoutInterval = timeoutSeconds
        let body: [String: Any] = [
            "text": text,
            "model_id": modelId,
            "voice_settings": [
                "stability": 0.5,
                "similarity_boost": 0.75,
                "style": 0.0,
                "use_speaker_boost": true,
                "speed": elevenLabsSpeedFromUserSetting()
            ] as [String: Any]
        ]
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return nil
            }
            guard (200..<300).contains(http.statusCode),
                  data.count > 50 else {
                print("⚠️ ElevenLabs request failed: model=\(modelId) status=\(http.statusCode) bytes=\(data.count)")
                return nil
            }
            return data
        } catch {
            await MainActor.run {
                self.lastError = error.localizedDescription
            }
            return nil
        }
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
        guard !text.isEmpty, !apiKey.isEmpty else { return false }
        
        // 🔧 FIX: Validate audio session BEFORE making request
        do {
            let session = AVAudioSession.sharedInstance()
            guard session.category == .playback || session.category == .playAndRecord else {
                print("⚠️ Audio session not configured for playback (category: \(session.category))")
                return false
            }
        } catch {
            print("⚠️ Audio session check failed: \(error)")
            return false
        }
        
        let urlString = "https://api.elevenlabs.io/v1/text-to-speech/\(voiceId)"
        guard let url = URL(string: urlString) else {
            print("❌ Invalid ElevenLabs URL")
            return false
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.timeoutInterval = 15  // 🔧 Increased from 10 to 15 seconds
        
        let body: [String: Any] = [
            "text": text,
            "model_id": "eleven_multilingual_v2",
            "voice_settings": [
                "stability": 0.5,
                "similarity_boost": 0.75,
                "style": 0.0,
                "use_speaker_boost": true,
                "speed": elevenLabsSpeedFromUserSetting()
            ]
        ]
        
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                print("❌ No HTTP response")
                return false
            }
            
            guard (200..<300).contains(httpResponse.statusCode) else {
                print("❌ ElevenLabs API error: \(httpResponse.statusCode)")
                if let errorText = String(data: data, encoding: .utf8) {
                    print("❌ Error body: \(errorText)")
                    await MainActor.run {
                        lastError = "API error \(httpResponse.statusCode)"
                    }
                }
                return false
            }
            
            // 🔧 FIX: Validate audio data before playing
            guard data.count > 0 else {
                print("❌ Empty audio data received")
                return false
            }
            
            print("✅ ElevenLabs audio received: \(data.count) bytes")
            return await playAudioData(data)
            
        } catch let error as URLError {
            // Network errors - worth retrying
            print("❌ Network error: \(error.localizedDescription)")
            await MainActor.run {
                lastError = "Network error: \(error.localizedDescription)"
            }
            return false
        } catch {
            print("❌ ElevenLabs request failed: \(error)")
            await MainActor.run {
                lastError = error.localizedDescription
            }
            return false
        }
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
    
    private func scheduleAnamPassthroughIfNeeded(audioData: Data) {
        anamStateLock.lock()
        let passthrough = isAnamAudioPassthroughEnabled
        let pid = playbackPersonalityId
        anamStateLock.unlock()
        guard passthrough && pid == "friendly" else { return }
        
        anamStateLock.lock()
        anamPassthroughActiveForPlayback = true
        anamStateLock.unlock()
        
        anamPassthroughStreamTask?.cancel()
        anamPassthroughStreamTask = Task(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let pcm: Data
            do {
                pcm = try await Task.detached {
                    try AnamAudioPCMEncoder.pcmS16le16kMono(fromMPEGData: audioData)
                }.value
            } catch {
                self.anamStateLock.lock()
                self.anamPassthroughActiveForPlayback = false
                self.anamStateLock.unlock()
                return
            }
            var offset = 0
            let chunkSize = 3200
            while offset < pcm.count {
                if Task.isCancelled { break }
                let end = min(offset + chunkSize, pcm.count)
                let chunk = pcm.subdata(in: offset..<end)
                let b64 = chunk.base64EncodedString()
                await AnamPassthroughBridge.shared.sendAudioChunkBase64(b64)
                offset = end
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }
    
    private func cancelAnamPassthroughStream() {
        anamPassthroughStreamTask?.cancel()
        anamPassthroughStreamTask = nil
    }
    
    /// - Parameter interrupted: `true` when playback is stopped early (maps to Anam `interrupt`); `false` when playback finished (`endSpeech`).
    private func notifyAnamPassthroughPlaybackEnded(interrupted: Bool) {
        anamStateLock.lock()
        let wasActive = anamPassthroughActiveForPlayback
        anamPassthroughActiveForPlayback = false
        anamStateLock.unlock()
        guard wasActive else { return }
        if interrupted {
            Task { await AnamPassthroughBridge.shared.interrupt() }
        } else {
            Task { await AnamPassthroughBridge.shared.endSpeech() }
        }
    }
    
    private func playAudioData(_ data: Data) async -> Bool {
        await MainActor.run {
            if let existingContinuation = self.playbackContinuation {
                print("⚠️ Cancelling previous playback to start new one")
                self.playbackContinuation = nil
                self.audioPlayer?.stop()
                existingContinuation.resume(returning: false)
            }
        }
        
        return await withCheckedContinuation { continuation in
            DispatchQueue.main.async { [weak self] in
                guard let self = self else {
                    continuation.resume(returning: false)
                    return
                }
                
                do {
                    self.audioPlayer?.stop()
                    let audioData = data
                    self.audioPlayer = try AVAudioPlayer(data: audioData)
                    self.audioPlayer?.delegate = self
                    guard self.audioPlayer?.prepareToPlay() == true else {
                        print("❌ Audio player prepareToPlay() failed")
                        continuation.resume(returning: false)
                        return
                    }
                    
                    // Ensure session is active for playback right before play() (avoids "failed to start" after recording/interruptions)
                    do {
                        let session = AVAudioSession.sharedInstance()
                        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: self.playAndRecordSessionOptions())
                        try session.setActive(true)
                    } catch {
                        print("⚠️ Audio session activate before play failed: \(error)")
                    }
                    self.prepareForPlayback()
                    
                    if self.audioPlayer?.play() == true {
                        self.playbackContinuation = continuation
                        self.scheduleAnamPassthroughIfNeeded(audioData: audioData)
                    } else {
                        // One retry after forcing session active (common when switching from record to play)
                        do {
                            try AVAudioSession.sharedInstance().setActive(true)
                            if self.audioPlayer?.play() == true {
                                self.playbackContinuation = continuation
                                self.scheduleAnamPassthroughIfNeeded(audioData: audioData)
                                return
                            }
                        } catch { }
                        print("❌ Audio player failed to start (session category: \(AVAudioSession.sharedInstance().category.rawValue))")
                        continuation.resume(returning: false)
                    }
                } catch {
                    print("❌ Failed to create audio player: \(error)")
                    continuation.resume(returning: false)
                }
            }
        }
    }
    
    // MARK: - AVAudioPlayerDelegate
    
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.cancelAnamPassthroughStream()
            self.notifyAnamPassthroughPlaybackEnded(interrupted: false)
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
            self.cancelAnamPassthroughStream()
            self.notifyAnamPassthroughPlaybackEnded(interrupted: false)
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
        cancelAnamPassthroughStream()
        notifyAnamPassthroughPlaybackEnded(interrupted: true)
        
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
    }
    
    func resetFailureCounter() {
        consecutiveFailures = 0
        print("🔄 ElevenLabs failure counter reset")
    }
    
    func setElevenLabsEnabled(_ enabled: Bool) {
        useElevenLabs = enabled && !apiKey.isEmpty
        if enabled {
            consecutiveFailures = 0
        }
        print("🔊 ElevenLabs \(useElevenLabs ? "enabled" : "disabled")")
    }
    
    var isElevenLabsAvailable: Bool {
        return useElevenLabs && consecutiveFailures < maxConsecutiveFailures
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
