import SwiftUI
import Foundation

/// Emotional state for the avatar so the UI can react.
enum TutorAvatarMood: String, Codable {
    case neutral
    case listening
    case happy
    case encouraging
    case thinking
    case concerned
}

