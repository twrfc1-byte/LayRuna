import SwiftUI

/// A Ready Player Me avatar view using 2D rendered images with mood indicator
struct TalkingAvatarView: View {
    
    let avatarId: String
    @Binding var mood: TutorAvatarMood
    
    @State private var isPulsing: Bool = false
    @State private var isBreathing: Bool = false
    
    // Ready Player Me 2D render URL
    private var avatarImageURL: URL? {
        let urlString = "https://models.readyplayer.me/\(avatarId).png"
        return URL(string: urlString)
    }
    
    var body: some View {
        ZStack {
            // Background with gradient based on mood
            RoundedRectangle(cornerRadius: 20)
                .fill(
                    LinearGradient(
                        colors: [moodColor.opacity(0.1), Color(.secondarySystemBackground)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            
            // Avatar Image
            AsyncImage(url: avatarImageURL) { phase in
                switch phase {
                case .empty:
                    VStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(1.2)
                        Text("common.loading".localized)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(isBreathing ? 1.02 : 1.0)
                        .scaleEffect(isPulsing ? 1.05 : 1.0)
                        .animation(
                            isBreathing ? 
                                .easeInOut(duration: 2.5).repeatForever(autoreverses: true) : 
                                .default,
                            value: isBreathing
                        )
                        .animation(.easeInOut(duration: 0.3), value: isPulsing)
                        .onAppear {
                            // Start breathing animation
                            isBreathing = true
                        }
                    
                case .failure(_):
                    fallbackAvatar
                    
                @unknown default:
                    fallbackAvatar
                }
            }
            .padding(4)
            
            // Mood indicator badge
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    moodBadge
                        .padding(12)
                }
            }
            
            // Speaking indicator
            if mood == .listening {
                VStack {
                    HStack {
                        listeningIndicator
                            .padding(12)
                        Spacer()
                    }
                    Spacer()
                }
            }
        }
        .onChange(of: mood) { newMood in
            // Pulse when mood changes
            withAnimation(.easeInOut(duration: 0.2)) {
                isPulsing = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                withAnimation {
                    isPulsing = false
                }
            }
        }
    }
    
    // MARK: - Listening Indicator
    
    private var listeningIndicator: some View {
        HStack(spacing: 3) {
            ForEach(0..<3) { i in
                Capsule()
                    .fill(Color.blue)
                    .frame(width: 4, height: 12)
                    .scaleEffect(y: isPulsing ? 1.5 : 0.5)
                    .animation(
                        .easeInOut(duration: 0.4)
                        .repeatForever()
                        .delay(Double(i) * 0.15),
                        value: isPulsing
                    )
            }
        }
        .padding(6)
        .background(Color.blue.opacity(0.2))
        .cornerRadius(8)
        .onAppear {
            isPulsing = true
        }
    }
    
    // MARK: - Fallback Avatar
    
    private var fallbackAvatar: some View {
        VStack(spacing: 4) {
            Image(systemName: moodSystemImage)
                .resizable()
                .scaledToFit()
                .foregroundColor(moodColor)
                .padding(24)
        }
    }
    
    private var moodSystemImage: String {
        switch mood {
        case .neutral: return "person.crop.circle.fill"
        case .listening: return "ear.fill"
        case .happy: return "face.smiling.fill"
        case .encouraging: return "hands.clap.fill"
        case .thinking: return "brain.head.profile"
        case .concerned: return "person.crop.circle.badge.exclamationmark.fill"
        }
    }
    
    // MARK: - Mood Badge
    
    private var moodBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: moodIcon)
                .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.bold)
            Text(moodText)
                .font(.caption2)
                .fontWeight(.medium)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(moodColor)
        .cornerRadius(12)
        .shadow(radius: 2)
    }
    
    private var moodText: String {
        switch mood {
        case .neutral: return "Ready"
        case .listening: return "Listening"
        case .happy: return "Great!"
        case .encouraging: return "Go!"
        case .thinking: return "Hmm..."
        case .concerned: return "common.try_again".localized
        }
    }
    
    private var moodColor: Color {
        switch mood {
        case .neutral: return .gray
        case .listening: return .blue
        case .happy: return .green
        case .encouraging: return .purple
        case .thinking: return .orange
        case .concerned: return .red
        }
    }
    
    private var moodIcon: String {
        switch mood {
        case .neutral: return "face.smiling"
        case .listening: return "ear"
        case .happy: return "star.fill"
        case .encouraging: return "sparkles"
        case .thinking: return "brain"
        case .concerned: return "arrow.counterclockwise"
        }
    }
}

// MARK: - Convenience Initializer

extension TalkingAvatarView {
    init(mood: Binding<TutorAvatarMood>) {
        self.avatarId = ReadyPlayerMeManager.TutorAvatars.primary
        self._mood = mood
    }
}

// MARK: - Preview

#Preview {
    TalkingAvatarView(
        avatarId: "69455dc7220569853fbc7d68",
        mood: .constant(.happy)
    )
    .frame(width: 180, height: 220)
    .padding()
}
