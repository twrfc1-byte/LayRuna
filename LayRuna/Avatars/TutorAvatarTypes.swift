import SwiftUI
import Foundation

/// Visual style options for the AI tutor avatar.
enum TutorAvatarStyle: String, CaseIterable, Identifiable, Codable {
    case classic
    case cartoon
    case realistic
    case pixel
    case minimalist

    var id: String { rawValue }

    /// Human-readable name for UI pickers.
    var displayName: String {
        switch self {
        case .classic:     return "Classic"
        case .cartoon:     return "Cartoon"
        case .realistic:   return "Realistic"
        case .pixel:       return "Pixel"
        case .minimalist:  return "Minimalist"
        }
    }

    /// Short description for settings / picker screens.
    var description: String {
        switch self {
        case .classic:
            return "Clean, neutral avatar suitable for most learners."
        case .cartoon:
            return "Playful, high-energy avatar style."
        case .realistic:
            return "Professional, business-focused avatar."
        case .pixel:
            return "Retro, game-inspired pixel avatar."
        case .minimalist:
            return "Ultra-simple, low-distraction avatar."
        }
    }

    /// SF Symbol used for the 2D avatar.
    var systemImageName: String {
        switch self {
        case .classic:
            return "person.crop.circle"
        case .cartoon:
            return "face.smiling"
        case .realistic:
            return "person.crop.circle.badge.checkmark"
        case .pixel:
            return "gamecontroller"
        case .minimalist:
            return "circle.grid.2x2"
        }
    }

    /// Base color for the avatar.
    var baseColor: Color {
        switch self {
        case .classic:
            return .blue
        case .cartoon:
            return .orange
        case .realistic:
            return .purple
        case .pixel:
            return .green
        case .minimalist:
            return .gray
        }
    }
}

/// Emotional state for the avatar so the UI can react.
enum TutorAvatarMood: String, Codable {
    case neutral
    case listening
    case happy
    case encouraging
    case thinking
    case concerned
}

