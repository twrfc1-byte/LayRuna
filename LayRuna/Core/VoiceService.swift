//
//  VoiceService.swift
//  LayRuna — end-game core (docs/END_GAME_SPEC.md §1 #6, #12)
//
//  The tutor's voice. Text → `elevenlabs-tts` edge function (the same call the web app makes: the
//  tutor's native voice for the dialect being learned) → played through AudioEngine, or through the
//  live video tutor when she's on screen. Audio is cached on device so repeated phrases are instant.
//
//  No fallback voice: if the server can't be reached it throws `VoiceError.unavailable` once a quick
//  retry fails, and the screen shows "Connection lost — reconnecting…" (spec #6).
//

import CryptoKit
import Foundation
import Supabase

enum VoiceError: LocalizedError {
    case notSignedIn
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Not signed in"
        case .unavailable(let d): return "Voice unavailable: \(d)"
        }
    }
}

@MainActor
final class VoiceService {
    static let shared = VoiceService()

    /// What's being said — picks the right ElevenLabs model. Phrases are short single-language
    /// lines (fast model); explanations mix the learner's language with target phrases and need the
    /// quality multilingual model to switch languages naturally.
    enum Kind { case phrase, explanation }

    private let cacheDir: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("tutor-voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private let maxCachedFiles = 300
    /// Bump when tutor voices change (e.g. native dialect voices) so cached audio isn't replayed.
    private static let voiceVersion = "v2-dialect"
    private var speakingTask: Int = 0

    private init() {}

    /// Speaks `text` in the active tutor's voice and returns when she has finished (or was stopped).
    /// `personalityId` speaks as a specific tutor instead (e.g. the tutor picker's voice preview).
    func speak(_ text: String, kind: Kind? = nil, personalityId: String? = nil) async throws {
        let clean = text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        speakingTask += 1
        let mine = speakingTask
        let k = kind ?? (clean.count <= 80 ? .phrase : .explanation)
        let live = LiveTutorController.shared.wantsPCM
        let audio = try await audioData(for: clean, kind: k, pcm: live, tutor: personalityId)
        guard mine == speakingTask else { return }   // superseded by a newer line / stop()
        if live, LiveTutorController.shared.state == .live || LiveTutorController.shared.state == .connecting {
            if await LiveTutorController.shared.speak(pcm16k: audio) { return }
        }
        try await AudioEngine.shared.play(audio)
    }

    /// Starts fetching a line in the background so it plays instantly later.
    func prefetch(_ text: String, kind: Kind? = nil, personalityId: String? = nil) {
        let clean = text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let k = kind ?? (clean.count <= 80 ? .phrase : .explanation)
        let live = LiveTutorController.shared.wantsPCM
        Task { _ = try? await audioData(for: clean, kind: k, pcm: live, tutor: personalityId) }
    }

    /// Stops the tutor mid-sentence (barge-in, screen closed).
    func stop() {
        speakingTask += 1
        AudioEngine.shared.stopPlayback()
        LiveTutorController.shared.interrupt()
    }

    // MARK: Fetch + cache

    /// Settings → speech speed slider (`@AppStorage("speechRate")`, 0.3…0.7).
    private static let speechRateKey = "speechRate"

    private var speed: Double {
        // Settings slider 0.3…0.7 → ElevenLabs speed 0.8…1.1 (same mapping as the web app).
        let raw = UserDefaults.standard.double(forKey: Self.speechRateKey)
        let rate = raw == 0 ? 0.5 : min(max(raw, 0.3), 0.7)
        return ((0.8 + (rate - 0.3) / 0.4 * 0.3) * 100).rounded() / 100
    }

    private func cacheKey(_ text: String, kind: Kind, pcm: Bool, tutor: String) -> String {
        let session = UserSession.shared
        let raw = [Self.voiceVersion, tutor, session.targetLanguage.code, String(speed), kind == .phrase ? "f" : "q", pcm ? "pcm" : "mp3", text].joined(separator: "|")
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func audioData(for text: String, kind: Kind, pcm: Bool, tutor: String? = nil) async throws -> Data {
        let tutor = tutor ?? UserSession.shared.activeTutor.id
        let file = cacheDir.appendingPathComponent(cacheKey(text, kind: kind, pcm: pcm, tutor: tutor))
        if let cached = try? Data(contentsOf: file), cached.count > 256 {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return cached
        }
        var lastError: Error = VoiceError.unavailable("no response")
        for attempt in 0..<2 {
            do {
                let data = try await request(text, kind: kind, pcm: pcm, tutor: tutor)
                try? data.write(to: file, options: .atomic)
                trimCache()
                return data
            } catch VoiceError.notSignedIn {
                throw VoiceError.notSignedIn
            } catch {
                lastError = error
                if attempt == 0 { try? await Task.sleep(nanoseconds: 600_000_000) }
            }
        }
        throw lastError
    }

    private func request(_ text: String, kind: Kind, pcm: Bool, tutor: String) async throws -> Data {
        guard let access = try? await LayRunaSupabaseService.shared.client.auth.session.accessToken else { throw VoiceError.notSignedIn }
        var request = URLRequest(url: LayRunaConfig.supabaseURL.appendingPathComponent("functions/v1/elevenlabs-tts"),
                                 timeoutInterval: kind == .phrase ? 12 : 25)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        request.setValue(LayRunaConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        var body: [String: Any] = [
            "text": text,
            "personalityId": tutor,
            "targetLocale": UserSession.shared.targetLanguage.code,
            "speed": speed,
        ]
        if kind == .phrase { body["model"] = "fast" }
        if pcm { body["format"] = "pcm16" }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request) } catch { throw VoiceError.unavailable(error.localizedDescription) }
        let http = response as? HTTPURLResponse
        let type = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
        guard let http, (200..<300).contains(http.statusCode), type.hasPrefix("audio/"), data.count > 256 else {
            throw VoiceError.unavailable("tts \(http?.statusCode ?? 0)")
        }
        return data
    }

    private func trimCache() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.contentModificationDateKey]),
              files.count > maxCachedFiles else { return }
        let sorted = files.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a < b
        }
        for f in sorted.prefix(files.count - maxCachedFiles) { try? fm.removeItem(at: f) }
    }
}
