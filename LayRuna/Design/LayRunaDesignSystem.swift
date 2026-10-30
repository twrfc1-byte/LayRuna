import SwiftUI

// MARK: - LayRuna Design System
// A premium, distinctive design language for an AI-powered language learning app
// Aesthetic: Soft futurism meets warm approachability - like a friendly AI from 2030

struct LayRunaDesignSystem {
    
    // MARK: - Brand Colors (LayRuna Logo Guide)
    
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
    
    /// Pure cream - light backgrounds
    static let backgroundCream = Color(hex: "FAFAF9")
    
    // MARK: - Gradients
    
    /// Hero gradient - brand blue to olive
    static let heroGradient = LinearGradient(
        colors: [Color(hex: "044d68"), Color(hex: "066888"), Color(hex: "87702c")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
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
    
    /// Title font
    static func titleFont(_ size: CGFloat = 24) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }
    
    /// Caption font (min 12pt for readability / ADA)
    static func captionFont(_ size: CGFloat = 13) -> Font {
        .system(size: max(size, 12), weight: .medium, design: .default)
    }
    
    // MARK: - Spacing
    
    static let spacingMD: CGFloat = 16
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