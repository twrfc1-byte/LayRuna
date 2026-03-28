// ReadyPlayerMeAvatarView.swift
// LayRuna - Ready Player Me Avatar Component
// Displays a 2D avatar image with mood-based expressions

import SwiftUI
import UIKit

struct ReadyPlayerMeAvatarView: View {
    let mood: TutorAvatarMood
    var size: CGFloat = 70
    
    // Ready Player Me avatar ID from the GLB URL
    private let avatarId = "694bc065df527aeb8411a5a0"
    
    // Generate avatar URL with expression based on mood
    private var avatarURL: URL? {
        // Base render URL for 2D portrait
        // https://docs.readyplayer.me/ready-player-me/api-reference/avatar-render-api
        var urlString = "https://models.readyplayer.me/\(avatarId).png"
        urlString += "?scene=fullbody-portrait-v1-transparent"
        // Higher-res server render (RPM caps apply); min 512 for clarity on retina lists / profile chips.
        let px = Int(max(ceil(size * UIScreen.main.scale * 1.5), 512))
        urlString += "&size=\(min(px, 1024))"
        
        // Add expression based on mood
        switch mood {
        case .happy:
            urlString += "&blendShapes[Wolf3D_Head][mouthSmile]=0.8"
        case .encouraging:
            urlString += "&blendShapes[Wolf3D_Head][mouthSmile]=0.5"
        case .thinking:
            urlString += "&blendShapes[Wolf3D_Head][browInnerUp]=0.5"
        case .listening:
            urlString += "&blendShapes[Wolf3D_Head][browOuterUpLeft]=0.3"
            urlString += "&blendShapes[Wolf3D_Head][browOuterUpRight]=0.3"
        case .concerned:
            urlString += "&blendShapes[Wolf3D_Head][browInnerUp]=0.4"
            urlString += "&blendShapes[Wolf3D_Head][mouthFrownLeft]=0.3"
        case .neutral:
            break // Default expression
        }
        
        return URL(string: urlString)
    }
    
    var body: some View {
        ZStack {
            // Background circle
            Circle()
                .fill(moodGradient)
                .frame(width: size, height: size)
            
            // Avatar image
            AsyncImage(url: avatarURL) { phase in
                switch phase {
                case .empty:
                    // Loading placeholder
                    ProgressView()
                        .frame(width: size * 0.8, height: size * 0.8)
                    
                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size * 0.9, height: size * 0.9)
                        .clipShape(Circle())
                    
                case .failure(_):
                    // Fallback to icon
                    fallbackAvatar
                    
                @unknown default:
                    fallbackAvatar
                }
            }
        }
        .overlay(
            // Mood indicator ring
            Circle()
                .stroke(moodColor.opacity(0.5), lineWidth: 2)
                .frame(width: size + 4, height: size + 4)
        )
    }
    
    // Fallback avatar when image fails to load
    private var fallbackAvatar: some View {
        ZStack {
            Circle()
                .fill(moodGradient)
                .frame(width: size, height: size)
            
            Image(systemName: moodIcon)
                .font(.system(size: size * 0.4))
                .foregroundColor(.white)
        }
    }
    
    // Color based on mood
    private var moodColor: Color {
        switch mood {
        case .happy: return .green
        case .encouraging: return .yellow
        case .thinking: return LayRunaTheme.Purple.primary
        case .listening: return .blue
        case .concerned: return .orange
        case .neutral: return .gray
        }
    }
    
    // Gradient based on mood
    private var moodGradient: LinearGradient {
        LinearGradient(
            colors: [
                moodColor.opacity(0.3),
                moodColor.opacity(0.1)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    
    // Icon for fallback
    private var moodIcon: String {
        switch mood {
        case .happy: return "face.smiling.fill"
        case .encouraging: return "hand.thumbsup.fill"
        case .thinking: return "brain.head.profile"
        case .listening: return "ear.fill"
        case .concerned: return "exclamationmark.bubble.fill"
        case .neutral: return "person.fill"
        }
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 20) {
        HStack(spacing: 20) {
            VStack {
                ReadyPlayerMeAvatarView(mood: .neutral, size: 70)
                Text("avatar.expression.neutral".localized).font(.caption)
            }
            VStack {
                ReadyPlayerMeAvatarView(mood: .happy, size: 70)
                Text("avatar.expression.happy".localized).font(.caption)
            }
            VStack {
                ReadyPlayerMeAvatarView(mood: .thinking, size: 70)
                Text("avatar.expression.thinking".localized).font(.caption)
            }
        }
        
        HStack(spacing: 20) {
            VStack {
                ReadyPlayerMeAvatarView(mood: .listening, size: 70)
                Text("avatar.expression.listening".localized).font(.caption)
            }
            VStack {
                ReadyPlayerMeAvatarView(mood: .encouraging, size: 70)
                Text("avatar.expression.encouraging".localized).font(.caption)
            }
            VStack {
                ReadyPlayerMeAvatarView(mood: .concerned, size: 70)
                Text("avatar.expression.concerned".localized).font(.caption)
            }
        }
        
        // Large preview
        ReadyPlayerMeAvatarView(mood: .happy, size: 150)
    }
    .padding()
}
