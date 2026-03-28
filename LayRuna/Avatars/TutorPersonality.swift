import Foundation
import SwiftUI

/// Defines the personality style of a LayRuna AI Tutor.
/// Drives tone, teaching style, energy, corrections, and avatar behavior.
struct TutorPersonality: Identifiable, Codable, Equatable {
    let id: String               // e.g. "friendly", "direct"
    let displayNameKey: String   // Localization key for name
    let descriptionKey: String   // Localization key for description
    let toneStyle: String        // warm | strict | playful | calm | professional
    let teachingStyle: String    // encourager | corrective | immersive | analytical
    let energyLevel: String      // high | medium | low
    let avatarMoodProfile: [String] // moods this personality tends toward
    let voiceProfile: String     // controls voice tone (future TTS upgrade)
    
    // Computed properties that dynamically localize
    var displayName: String {
        displayNameKey.localized
    }
    
    var description: String {
        descriptionKey.localized
    }
}

/// Helper mapping from personality → avatar style.
/// Centralized so Study + Café always show the same look for a given tutor.
extension TutorPersonality {
    var defaultAvatarStyle: TutorAvatarStyle {
        switch id {
        case "friendly":
            return .cartoon
        case "direct":
            return .classic
        case "playful":
            return .pixel
        case "calm":
            return .minimalist
        case "business":
            return .realistic
        default:
            return .classic
        }
    }
}
