import SwiftUI

/// Stable, non-bouncy avatar view for the AI tutor.
/// - Uses SF Symbols + colors from `TutorAvatarStyle`.
/// - Supports BOTH initializer orders:
///     TutorAvatarView(name: "LayRuna Tutor", style: .classic, mood: .listening)
///     TutorAvatarView(style: .classic, mood: .listening, name: "LayRuna Tutor")
struct TutorAvatarView: View {
    let name: String
    let style: TutorAvatarStyle
    let mood: TutorAvatarMood

    // Primary initializer (name first)
    init(name: String, style: TutorAvatarStyle, mood: TutorAvatarMood) {
        self.name = name
        self.style = style
        self.mood = mood
    }

    // Convenience initializer so existing call sites with style/mood first still compile.
    init(style: TutorAvatarStyle, mood: TutorAvatarMood, name: String) {
        self.init(name: name, style: style, mood: mood)
    }

    var body: some View {
        ZStack {
            // Soft circular background
            Circle()
                .fill(style.baseColor.opacity(0.14))

            // Border ring showing current mood
            Circle()
                .stroke(moodColor.opacity(0.8), lineWidth: 2)

            // Main avatar symbol
            Image(systemName: style.systemImageName)
                .resizable()
                .scaledToFit()
                .padding(18)
                .foregroundColor(style.baseColor)

            // Tiny mood badge in the bottom-right
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Circle()
                        .fill(moodColor)
                        .frame(width: 18, height: 18)
                        .overlay(
                            Image(systemName: moodIconName)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.white)
                        )
                        .shadow(radius: 1)
                }
            }
            .padding(4)
        }
        .frame(width: 90, height: 90)
        .clipped()
        .transaction { txn in
            txn.animation = nil
        }
        .accessibilityLabel(Text("accessibility.tutor_avatar".localized(with: ["name": name])))
    }

    // MARK: - Mood styling

    private var moodColor: Color {
        switch mood {
        case .neutral:      return .gray
        case .listening:    return .blue
        case .happy:        return .green
        case .encouraging:  return .purple
        case .thinking:     return .orange
        case .concerned:    return .red
        }
    }

    private var moodIconName: String {
        switch mood {
        case .neutral:      return "face.smiling"
        case .listening:    return "ear"
        case .happy:        return "face.smiling.fill"
        case .encouraging:  return "sparkles"
        case .thinking:     return "bubble.left.and.bubble.right"
        case .concerned:    return "exclamationmark.triangle.fill"
        }
    }
}

