import Foundation

/// Static library of LayRuna tutor personalities.
/// `voiceProfile` is informational only: the voice itself is picked server-side by the
/// `elevenlabs-tts` edge function from the personality id (see Core/VoiceService.swift).
struct TutorPersonalityLibrary {

    static let all: [TutorPersonality] = [

        // High-energy, supportive, great for beginners
        TutorPersonality(
            id: "friendly",
            displayNameKey: "tutor.friendly.name",
            descriptionKey: "tutor.friendly.description",
            toneStyle: "warm",
            teachingStyle: "encourager",
            energyLevel: "high",
            avatarMoodProfile: ["happy", "encouraging"],
            voiceProfile: "EXAVITQu4vr4xnSDxMaL"  // Bella - warm, friendly female
        ),

        // Direct, structured, no fluff
        TutorPersonality(
            id: "direct",
            displayNameKey: "tutor.direct.name",
            descriptionKey: "tutor.direct.description",
            toneStyle: "strict",
            teachingStyle: "corrective",
            energyLevel: "medium",
            avatarMoodProfile: ["neutral", "thinking"],
            voiceProfile: "onwK4e9ZLuTAKqWW03F9"  // Daniel - clear, authoritative male
        ),

        // Playful, game-like tutor
        TutorPersonality(
            id: "playful",
            displayNameKey: "tutor.playful.name",
            descriptionKey: "tutor.playful.description",
            toneStyle: "playful",
            teachingStyle: "immersive",
            energyLevel: "high",
            avatarMoodProfile: ["happy", "encouraging"],
            voiceProfile: "jBpfuIE2acCO8z3wKNLl"  // Gigi - playful, energetic female
        ),

        // Calm, slow-paced, for anxious learners
        TutorPersonality(
            id: "calm",
            displayNameKey: "tutor.calm.name",
            descriptionKey: "tutor.calm.description",
            toneStyle: "calm",
            teachingStyle: "encourager",
            energyLevel: "low",
            avatarMoodProfile: ["neutral", "thinking"],
            voiceProfile: "pFZP5JQG7iQjIQuC4Bku"  // Lily - calm, soothing female
        ),

        // Business / professional tone
        TutorPersonality(
            id: "business",
            displayNameKey: "tutor.business.name",
            descriptionKey: "tutor.business.description",
            toneStyle: "professional",
            teachingStyle: "analytical",
            energyLevel: "medium",
            avatarMoodProfile: ["thinking", "neutral"],
            voiceProfile: "nPczCjzI2devNBz1zQrb"  // Brian - professional male
        )
    ]

    /// Get personality by ID
    static func get(by id: String) -> TutorPersonality? {
        return all.first { $0.id == id }
    }
    
    /// Get the default personality
    static var defaultPersonality: TutorPersonality {
        all.first { $0.id == "friendly" } ?? all[0]
    }
}
