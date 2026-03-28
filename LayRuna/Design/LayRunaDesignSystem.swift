import SwiftUI

// MARK: - LayRuna Design System
// A premium, distinctive design language for an AI-powered language learning app
// Aesthetic: Soft futurism meets warm approachability - like a friendly AI from 2030

struct LayRunaDesignSystem {
    
    // MARK: - Brand Colors (LayRuna Logo Guide)
    /// Brand olive/gold - warmth, rewards, accent (Logo Guide #87702c)
    static let brandOlive = Color(hex: "87702c")
    
    /// Brand blue - primary, depth, intelligence (Logo Guide #044d68)
    static let brandBlue = Color(hex: "044d68")
    
    /// Primary brand color (blue)
    static let primaryIndigo = Color(hex: "044d68")
    
    /// Warm olive accent - energy, achievements, streaks
    static let accentCoral = Color(hex: "87702c")
    
    /// Soft mint - success states, correct answers
    static let successMint = Color(hex: "10B981")
    
    /// Gentle rose - errors, needs attention
    static let errorRose = Color(hex: "F43F5E")
    
    /// Rich olive - XP, rewards, premium (brand olive)
    static let rewardAmber = Color(hex: "87702c")
    
    /// Deep navy - text, dark mode base
    static let textNavy = Color(hex: "044d68")
    
    /// Soft tint - backgrounds, cards (blue tint)
    static let backgroundLavender = Color(hex: "E8F4F8")
    
    /// Pure cream - light backgrounds
    static let backgroundCream = Color(hex: "FAFAF9")
    
    // MARK: - Gradients
    
    /// Hero gradient - brand blue to olive
    static let heroGradient = LinearGradient(
        colors: [Color(hex: "044d68"), Color(hex: "066888"), Color(hex: "87702c")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    /// Subtle card gradient
    static let cardGradient = LinearGradient(
        colors: [Color.white, Color(hex: "E8F4F8")],
        startPoint: .top,
        endPoint: .bottom
    )
    
    /// Success gradient - for celebrations
    static let successGradient = LinearGradient(
        colors: [Color(hex: "34D399"), Color(hex: "10B981")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    /// Fire gradient - for streaks (olive warmth)
    static let streakGradient = LinearGradient(
        colors: [Color(hex: "a68b4a"), Color(hex: "87702c"), Color(hex: "6b5a23")],
        startPoint: .top,
        endPoint: .bottom
    )
    
    /// XP gradient - olive/gold shimmer
    static let xpGradient = LinearGradient(
        colors: [Color(hex: "b89850"), Color(hex: "87702c"), Color(hex: "6b5a23")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    /// Background mesh gradient (blue + cream)
    static let meshGradient = LinearGradient(
        colors: [
            Color(hex: "E8F4F8"),
            Color(hex: "044d68").opacity(0.06),
            Color(hex: "87702c").opacity(0.04),
            Color(hex: "FAFAF9")
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    // MARK: - Typography
    
    /// Display font for heroes and big numbers
    static func displayFont(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }
    
    /// Title font
    static func titleFont(_ size: CGFloat = 24) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }
    
    /// Body font
    static func bodyFont(_ size: CGFloat = 16) -> Font {
        .system(size: size, weight: .medium, design: .default)
    }
    
    /// Caption font (min 12pt for readability / ADA)
    static func captionFont(_ size: CGFloat = 13) -> Font {
        .system(size: max(size, 12), weight: .medium, design: .default)
    }
    
    // MARK: - Spacing
    
    static let spacingXS: CGFloat = 4
    static let spacingSM: CGFloat = 8
    static let spacingMD: CGFloat = 16
    static let spacingLG: CGFloat = 24
    static let spacingXL: CGFloat = 32
    static let spacingXXL: CGFloat = 48
    
    // MARK: - Corner Radius
    
    static let radiusSM: CGFloat = 8
    static let radiusMD: CGFloat = 12
    static let radiusLG: CGFloat = 16
    static let radiusXL: CGFloat = 24
    static let radiusFull: CGFloat = 100
    
    // MARK: - Shadows
    
    static let shadowSoft = Color.black.opacity(0.04)
    static let shadowMedium = Color.black.opacity(0.08)
    static let shadowStrong = Color.black.opacity(0.12)
    
    static let shadowColoredPrimary = Color(hex: "044d68").opacity(0.25)
    static let shadowColoredSuccess = Color(hex: "10B981").opacity(0.25)
    static let shadowColoredWarning = Color(hex: "87702c").opacity(0.25)
}

// MARK: - Color Extension

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - LayRuna Card Style

struct LayRunaCardStyle: ViewModifier {
    var padding: CGFloat = LayRunaDesignSystem.spacingMD
    var cornerRadius: CGFloat = LayRunaDesignSystem.radiusLG
    
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color.white)
                    .shadow(color: LayRunaDesignSystem.shadowSoft, radius: 1, x: 0, y: 1)
                    .shadow(color: LayRunaDesignSystem.shadowMedium, radius: 8, x: 0, y: 4)
            )
    }
}

extension View {
    func LayRunaCard(padding: CGFloat = LayRunaDesignSystem.spacingMD, cornerRadius: CGFloat = LayRunaDesignSystem.radiusLG) -> some View {
        modifier(LayRunaCardStyle(padding: padding, cornerRadius: cornerRadius))
    }
}

// MARK: - LayRuna Primary Button

struct LayRunaPrimaryButton: View {
    let title: String
    let icon: String?
    let action: () -> Void
    var isLoading: Bool = false
    var isDisabled: Bool = false
    
    init(_ title: String, icon: String? = nil, isLoading: Bool = false, isDisabled: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isLoading = isLoading
        self.isDisabled = isDisabled
        self.action = action
    }
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: LayRunaDesignSystem.spacingSM) {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.8)
                } else {
                    if let icon = icon {
                        Image(systemName: icon)
                            .font(LayRunaDesignSystem.bodyFont(16))
                    .fontWeight(.semibold)
                    }
                    Text(title)
                        .font(LayRunaDesignSystem.bodyFont(16))
                        .fontWeight(.semibold)
                }
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: LayRunaDesignSystem.radiusMD)
                    .fill(LayRunaDesignSystem.heroGradient)
                    .shadow(color: LayRunaDesignSystem.shadowColoredPrimary, radius: 8, x: 0, y: 4)
            )
            .opacity(isDisabled ? 0.5 : 1)
        }
        .disabled(isDisabled || isLoading)
    }
}

// MARK: - LayRuna Secondary Button

struct LayRunaSecondaryButton: View {
    let title: String
    let icon: String?
    let action: () -> Void
    
    init(_ title: String, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: LayRunaDesignSystem.spacingSM) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(LayRunaDesignSystem.bodyFont(16))
                }
                Text(title)
                    .font(LayRunaDesignSystem.bodyFont(16))
                    .fontWeight(.medium)
            }
            .foregroundColor(LayRunaDesignSystem.primaryIndigo)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: LayRunaDesignSystem.radiusMD)
                    .fill(LayRunaDesignSystem.primaryIndigo.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaDesignSystem.radiusMD)
                            .stroke(LayRunaDesignSystem.primaryIndigo.opacity(0.2), lineWidth: 1)
                    )
            )
        }
    }
}

// MARK: - LayRuna Stat Badge

struct LayRunaStatBadge: View {
    let icon: String
    let value: String
    let label: String
    let gradient: LinearGradient
    
    var body: some View {
        VStack(spacing: LayRunaDesignSystem.spacingXS) {
            ZStack {
                Circle()
                    .fill(gradient.opacity(0.15))
                    .frame(width: 40, height: 40)
                
                Image(systemName: icon)
                    .font(LayRunaDesignSystem.titleFont(18))
                    .foregroundStyle(gradient)
            }
            
            Text(value)
                .font(LayRunaDesignSystem.displayFont(20))
                .foregroundColor(LayRunaDesignSystem.textNavy)
            
            Text(label)
                .font(LayRunaDesignSystem.captionFont(12))
                .foregroundColor(.secondary)
                .textCase(.uppercase)
                .tracking(0.5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LayRunaDesignSystem.spacingMD)
        .background(
            RoundedRectangle(cornerRadius: LayRunaDesignSystem.radiusMD)
                .fill(Color.white)
                .shadow(color: LayRunaDesignSystem.shadowSoft, radius: 4, x: 0, y: 2)
        )
    }
}

// MARK: - LayRuna Progress Ring

struct LayRunaProgressRing: View {
    let progress: Double
    let size: CGFloat
    let lineWidth: CGFloat
    let gradient: LinearGradient
    
    init(progress: Double, size: CGFloat = 80, lineWidth: CGFloat = 8, gradient: LinearGradient = LayRunaDesignSystem.heroGradient) {
        self.progress = progress
        self.size = size
        self.lineWidth = lineWidth
        self.gradient = gradient
    }
    
    var body: some View {
        ZStack {
            // Background ring
            Circle()
                .stroke(Color.gray.opacity(0.1), lineWidth: lineWidth)
            
            // Progress ring
            Circle()
                .trim(from: 0, to: CGFloat(min(progress, 1.0)))
                .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - LayRuna Avatar Frame

struct LayRunaAvatarFrame: View {
    let imageURL: String
    let size: CGFloat
    let mood: TutorAvatarMood
    var showPulse: Bool = false
    
    var body: some View {
        ZStack {
            // Pulse animation for speaking
            if showPulse {
                Circle()
                    .fill(moodColor.opacity(0.2))
                    .frame(width: size + 16, height: size + 16)
                    .scaleEffect(showPulse ? 1.2 : 1.0)
                    .opacity(showPulse ? 0 : 0.5)
                    .animation(.easeOut(duration: 1.0).repeatForever(autoreverses: false), value: showPulse)
            }
            
            // Gradient ring
            Circle()
                .stroke(moodGradient, lineWidth: 3)
                .frame(width: size + 6, height: size + 6)
            
            // Avatar image
            AsyncImage(url: URL(string: imageURL)) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                case .failure(_):
                    Circle()
                        .fill(LayRunaDesignSystem.heroGradient)
                        .overlay(
                            Image(systemName: "person.fill")
                                .font(.system(size: size * 0.4))
                                .foregroundColor(.white)
                        )
                case .empty:
                    Circle()
                        .fill(Color.gray.opacity(0.1))
                        .overlay(ProgressView())
                @unknown default:
                    EmptyView()
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            
            // Mood indicator
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Text(moodEmoji)
                        .font(.system(size: size * 0.25))
                        .padding(4)
                        .background(
                            Circle()
                                .fill(Color.white)
                                .shadow(color: LayRunaDesignSystem.shadowMedium, radius: 4, x: 0, y: 2)
                        )
                }
            }
            .frame(width: size + 6, height: size + 6)
        }
    }
    
    private var moodColor: Color {
        switch mood {
        case .neutral: return LayRunaDesignSystem.primaryIndigo
        case .listening: return Color(hex: "3B82F6")
        case .happy: return LayRunaDesignSystem.successMint
        case .encouraging: return LayRunaDesignSystem.accentCoral
        case .thinking: return Color(hex: "8B5CF6")
        case .concerned: return LayRunaDesignSystem.errorRose
        }
    }
    
    private var moodGradient: LinearGradient {
        LinearGradient(colors: [moodColor, moodColor.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    
    private var moodEmoji: String {
        switch mood {
        case .neutral: return "😊"
        case .listening: return "👂"
        case .happy: return "😄"
        case .encouraging: return "💪"
        case .thinking: return "🤔"
        case .concerned: return "🤗"
        }
    }
}

// MARK: - LayRuna Background

struct LayRunaBackground: View {
    var style: BackgroundStyle = .mesh
    
    enum BackgroundStyle {
        case mesh
        case solid
        case gradient
    }
    
    var body: some View {
        switch style {
        case .mesh:
            ZStack {
                LayRunaDesignSystem.backgroundCream
                
                // Floating orbs
                GeometryReader { geo in
                    Circle()
                        .fill(LayRunaDesignSystem.primaryIndigo.opacity(0.05))
                        .frame(width: 300, height: 300)
                        .blur(radius: 60)
                        .offset(x: -50, y: -100)
                    
                    Circle()
                        .fill(Color(hex: "EC4899").opacity(0.05))
                        .frame(width: 250, height: 250)
                        .blur(radius: 50)
                        .offset(x: geo.size.width - 100, y: geo.size.height * 0.3)
                    
                    Circle()
                        .fill(LayRunaDesignSystem.successMint.opacity(0.05))
                        .frame(width: 200, height: 200)
                        .blur(radius: 40)
                        .offset(x: 50, y: geo.size.height - 200)
                }
            }
            .ignoresSafeArea()
            
        case .solid:
            LayRunaDesignSystem.backgroundCream
                .ignoresSafeArea()
            
        case .gradient:
            LayRunaDesignSystem.meshGradient
                .ignoresSafeArea()
        }
    }
}

// MARK: - LayRuna Floating Mic Button

struct LayRunaFloatingMicButton: View {
    @Binding var isRecording: Bool
    let onTap: () -> Void
    
    @State private var pulseAnimation = false
    
    var body: some View {
        Button(action: onTap) {
            ZStack {
                // Outer pulse when recording
                if isRecording {
                    Circle()
                        .fill(LayRunaDesignSystem.errorRose.opacity(0.2))
                        .frame(width: 88, height: 88)
                        .scaleEffect(pulseAnimation ? 1.3 : 1.0)
                        .opacity(pulseAnimation ? 0 : 0.5)
                }
                
                // Main button
                Circle()
                    .fill(isRecording ? AnyShapeStyle(LayRunaDesignSystem.errorRose) : AnyShapeStyle(LayRunaDesignSystem.heroGradient))
                    .frame(width: 72, height: 72)
                    .shadow(
                        color: isRecording ? LayRunaDesignSystem.errorRose.opacity(0.4) : LayRunaDesignSystem.shadowColoredPrimary,
                        radius: 12,
                        x: 0,
                        y: 6
                    )
                
                // Icon
                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.white)
                    .scaleEffect(isRecording ? 0.9 : 1.0)
            }
        }
        .onChange(of: isRecording) { newValue in
            if newValue {
                withAnimation(.easeOut(duration: 1.0).repeatForever(autoreverses: false)) {
                    pulseAnimation = true
                }
            } else {
                pulseAnimation = false
            }
        }
    }
}

// MARK: - LayRuna Streak Flame

struct LayRunaStreakFlame: View {
    let streak: Int
    var size: CGFloat = 48
    
    var body: some View {
        ZStack {
            // Glow
            Image(systemName: "flame.fill")
                .font(.system(size: size))
                .foregroundStyle(LayRunaDesignSystem.streakGradient)
                .blur(radius: 8)
                .opacity(0.5)
            
            // Flame
            Image(systemName: "flame.fill")
                .font(.system(size: size))
                .foregroundStyle(LayRunaDesignSystem.streakGradient)
            
            // Streak number
            if streak > 0 {
                Text("\(streak)")
                    .font(LayRunaDesignSystem.displayFont(size * 0.35))
                    .foregroundColor(.white)
                    .offset(y: size * 0.1)
            }
        }
    }
}

// MARK: - LayRuna XP Badge

struct LayRunaXPBadge: View {
    let xp: Int
    var showPlus: Bool = false
    
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .font(LayRunaDesignSystem.bodyFont(14))
                    .fontWeight(.semibold)
            
            Text(showPlus ? "+\(xp)" : "\(xp)")
                .font(LayRunaDesignSystem.bodyFont(14))
                .fontWeight(.bold)
        }
        .foregroundStyle(LayRunaDesignSystem.xpGradient)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(LayRunaDesignSystem.rewardAmber.opacity(0.12))
                .overlay(
                    Capsule()
                        .stroke(LayRunaDesignSystem.rewardAmber.opacity(0.3), lineWidth: 1)
                )
        )
    }
}

// MARK: - Preview

#Preview("Design System") {
    ScrollView {
        VStack(spacing: 32) {
            // Stat badges
            HStack(spacing: 12) {
                LayRunaStatBadge(
                    icon: "flame.fill",
                    value: "7",
                    label: "Streak",
                    gradient: LayRunaDesignSystem.streakGradient
                )
                
                LayRunaStatBadge(
                    icon: "star.fill",
                    value: "1,250",
                    label: "XP",
                    gradient: LayRunaDesignSystem.xpGradient
                )
                
                LayRunaStatBadge(
                    icon: "trophy.fill",
                    value: "13",
                    label: "Level",
                    gradient: LayRunaDesignSystem.heroGradient
                )
            }
            .padding(.horizontal)
            
            // Buttons
            VStack(spacing: 12) {
                LayRunaPrimaryButton("button.start_learning".localized, icon: "play.fill") {}
                LayRunaSecondaryButton("button.practice_speaking".localized, icon: "mic.fill") {}
            }
            .padding(.horizontal)
            
            // Badges
            HStack {
                LayRunaXPBadge(xp: 150, showPlus: true)
                LayRunaStreakFlame(streak: 7)
            }
            
            // Progress ring
            LayRunaProgressRing(progress: 0.75)
        }
        .padding(.vertical, 32)
    }
    .background(LayRunaBackground())
}
