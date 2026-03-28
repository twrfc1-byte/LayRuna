import Foundation

/// Static library of LayRuna tutor personalities.
/// UPDATED: Each personality now has an assigned ElevenLabs voice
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
    
    /// Get the ElevenLabs voice ID for a personality
    static func voiceId(for personalityId: String) -> String {
        get(by: personalityId)?.voiceProfile ?? "EXAVITQu4vr4xnSDxMaL"
    }
    
    /// Get the preferred gender for a personality's voice
    /// Based on the voice profiles assigned to each personality
    static func preferredGender(for personalityId: String) -> String {
        switch personalityId {
        case "friendly":    // Bella - female
            return "female"
        case "direct":      // Daniel - male
            return "male"
        case "playful":     // Gigi - female
            return "female"
        case "calm":        // Lily - female
            return "female"
        case "business":    // Brian - male
            return "male"
        default:
            return "female" // Default to female
        }
    }
}

// MARK: - ElevenLabs Voice Reference
/*
 Available ElevenLabs voices (for reference):
 
 FEMALE VOICES:
 - EXAVITQu4vr4xnSDxMaL : Bella - warm, friendly
 - jBpfuIE2acCO8z3wKNLl : Gigi - playful, energetic
 - pFZP5JQG7iQjIQuC4Bku : Lily - calm, soothing
 - 21m00Tcm4TlvDq8ikWAM : Rachel - neutral, professional female
 - AZnzlk1XvdvUeBnXmlld : Domi - strong, confident female
 
 MALE VOICES:
 - onwK4e9ZLuTAKqWW03F9 : Daniel - clear, authoritative
 - nPczCjzI2devNBz1zQrb : Brian - professional, neutral
 - ErXwobaYiN019PkySvjV : Antoni - warm, friendly male
 - VR6AewLTigWG4xSOukaG : Arnold - deep, commanding
 - yoZ06aMxZJJ28mfd3POQ : Sam - casual, conversational male
 
 To change a tutor's voice, update the voiceProfile field with the desired voice ID.
*/
