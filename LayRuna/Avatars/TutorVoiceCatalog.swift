import Foundation

/// Curated ElevenLabs `voice_id` per tutor and target language.
///
/// TTS uses **`eleven_multilingual_v2`**, so each tutor’s default `voiceProfile` already works across languages.
/// Add entries to `overrides` only when you want a *different* voice for a specific language (e.g. a native Korean voice for Claudia).
///
/// Example:
/// ```
/// "calm": ["ko": "YOUR_ELEVENLABS_VOICE_ID", "ja": "..."],
/// "direct": ["ko": "..."],
/// ```
enum TutorVoiceCatalog {
    
    /// personality id → ISO 639-1 (2-letter) → ElevenLabs voice_id.
    /// Add entries as you assign them in the ElevenLabs dashboard, e.g. `"calm": ["ko": "voiceId"]`.
    private static let overrides: [String: [String: String]] = [:]
    
    /// Normalizes `ko-KR`, `ko_KR`, `korean` prefix handling — prefers a 2-letter code when present.
    static func normalizedLanguageCode(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return "en" }
        if let idx = t.firstIndex(of: "-") {
            return String(t[..<idx].prefix(2))
        }
        if let idx = t.firstIndex(of: "_") {
            return String(t[..<idx].prefix(2))
        }
        if t.count >= 2 {
            return String(t.prefix(2))
        }
        return t
    }
    
    /// Resolved ElevenLabs voice for this tutor + learner target language (no network).
    static func resolvedVoiceId(personalityId: String, languageCode: String) -> String {
        let lang = normalizedLanguageCode(languageCode)
        if let map = overrides[personalityId], let id = map[lang], !id.isEmpty {
            return id
        }
        // Match the 3D tutor’s ElevenLabs voice (e.g. calm → Claudia → `pFZP5JQG7iQjIQuC4Bku`).
        if let avatarVoice = LayRunaTutorAvatarLibrary.avatar(forPersonality: personalityId)?.voiceId,
           !avatarVoice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return avatarVoice
        }
        return TutorPersonalityLibrary.voiceId(for: personalityId)
    }
}
