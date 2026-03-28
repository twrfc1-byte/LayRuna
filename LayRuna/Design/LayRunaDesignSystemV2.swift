// LayRunaDesignSystemV2.swift
// LayRuna - Premium Design System
// Supports both Gold (warm) and Purple (cool) themes
//
// ACCESSIBILITY (ADA / WCAG 2.1 AA):
// - Text contrast: Normal text ≥ 4.5:1, large text (18pt+ or 14pt bold) ≥ 3:1.
// - Minimum sizes: Body 15pt+, caption 12pt+ (avoid smaller for readability).
// - Use Typography.* for all text so Dynamic Type scales; avoid raw .font(.system(size:)).
// - Interactive elements: provide accessibilityLabel; add accessibilityHint for non-obvious actions.
// - Touch targets: minimum 44×44 pt.

import SwiftUI

// MARK: - Design System V2

struct LayRunaTheme {
    
    // MARK: - Theme Selection
    enum ThemeMode {
        case gold    // Warm premium (Home, Onboarding, Coach Selection)
        case purple  // Cool gaming (Decks, Mini Games, Café)
    }
    
    // MARK: - Colors - Olive Theme (Logo Guide #87702c) — Light mode (contrast ≥4.5:1)
    struct Gold {
        static let primary = Color(hex: "87702c")
        static let primaryLight = Color(hex: "a68b4a")
        static let primaryGlow = Color(hex: "b89850")
        
        static let background = Color(hex: "f8f6f2")
        static let backgroundDeep = Color(hex: "f2efe8")
        static let surface = Color(hex: "ffffff")
        static let surfaceLight = Color(hex: "faf9f7")
        
        static let textPrimary = Color(hex: "1e1c16")
        static let textSecondary = Color(hex: "5c584d")
        static let textMuted = Color(hex: "6a6558")  // Darkened for ≥4.5:1 on surface
    }
    
    // MARK: - Colors - Blue Theme (Logo Guide #044d68) — Light mode
    // Contrast (on white): textPrimary ~14:1, textSecondary ~5.7:1, textMuted ≥4.5:1 (WCAG AA).
    struct Purple {
        static let primary = Color(hex: "044d68")
        static let primaryLight = Color(hex: "066888")
        static let primaryBlue = Color(hex: "066888")
        
        static let background = Color(hex: "f0f6f8")
        static let backgroundDeep = Color(hex: "e8f4f8")
        static let surface = Color(hex: "ffffff")
        static let surfaceLight = Color(hex: "f7fafb")
        
        static let textPrimary = Color(hex: "0a1419")   // Primary content
        static let textSecondary = Color(hex: "4a5c64") // Secondary; ≥4.5:1 on surface
        static let textMuted = Color(hex: "5a6570")      // Tertiary; darkened for ≥4.5:1 contrast
        
        // Accent colors for different states
        static let success = Color(hex: "10b981")
        static let warning = Color(hex: "87702c")
        static let error = Color(hex: "ef4444")
        static let cyan = Color(hex: "06b6d4")
    }
    
    // MARK: - Typography (Dynamic Type–friendly; minimum sizes for ADA readability)
    struct Typography {
        static func display(_ size: CGFloat = 32) -> Font {
            .custom("SpaceGrotesk-Bold", size: max(size, 28), relativeTo: .largeTitle)
        }
        
        static func title(_ size: CGFloat = 24) -> Font {
            .custom("SpaceGrotesk-Bold", size: max(size, 22), relativeTo: .title)
        }
        
        static func headline(_ size: CGFloat = 18) -> Font {
            .custom("SpaceGrotesk-SemiBold", size: max(size, 17), relativeTo: .headline)
        }
        
        static func body(_ size: CGFloat = 16) -> Font {
            .custom("SpaceGrotesk-Regular", size: max(size, 15), relativeTo: .body)
        }
        
        /// Caption / secondary text; minimum 12pt for readability.
        static func caption(_ size: CGFloat = 12) -> Font {
            .custom("SpaceGrotesk-Medium", size: max(size, 12), relativeTo: .caption)
        }
        
        /// Monospaced (stats, numbers); scales with caption.
        static func mono(_ size: CGFloat = 12) -> Font {
            .system(size: max(size, 12), design: .monospaced).weight(.bold)
        }
    }
    
    // MARK: - Spacing
    struct Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
        static let xxl: CGFloat = 48
    }
    
    // MARK: - Corner Radius
    struct Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let full: CGFloat = 9999
    }
}

// MARK: - Glass Panel Modifier

struct GlassPanelModifier: ViewModifier {
    var cornerRadius: CGFloat = LayRunaTheme.Radius.lg
    var borderOpacity: Double = 0.1
    
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .stroke(Color.white.opacity(borderOpacity), lineWidth: 1)
                    )
            )
    }
}

// MARK: - Holographic Card Modifier

struct HolographicCardModifier: ViewModifier {
    var theme: LayRunaTheme.ThemeMode = .purple
    var cornerRadius: CGFloat = LayRunaTheme.Radius.xl
    
    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    // Base gradient
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(
                            LinearGradient(
                                colors: [
                                    theme == .purple ? LayRunaTheme.Purple.surfaceLight : LayRunaTheme.Gold.surface,
                                    theme == .purple ? LayRunaTheme.Purple.surface.opacity(0.6) : LayRunaTheme.Gold.surface.opacity(0.6)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    
                    // Border
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                }
            )
            .shadow(color: Color.black.opacity(0.3), radius: 20, x: 0, y: 10)
    }
}

// MARK: - Glow Button Style

struct GlowButtonStyle: ButtonStyle {
    var theme: LayRunaTheme.ThemeMode = .purple
    var isSecondary: Bool = false
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(LayRunaTheme.Typography.headline(14))
            .fontWeight(.bold)
            .padding(.horizontal, LayRunaTheme.Spacing.lg)
            .padding(.vertical, LayRunaTheme.Spacing.md)
            .background(
                Group {
                    if isSecondary {
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .fill(Color.white.opacity(0.1))
                            .overlay(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                    .stroke(Color.white.opacity(0.1), lineWidth: 1)
                            )
                    } else {
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .fill(theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary)
                            .shadow(
                                color: (theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary).opacity(0.5),
                                radius: 15,
                                x: 0,
                                y: 5
                            )
                    }
                }
            )
            .foregroundColor(isSecondary ? (theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary) : .white)
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Ambient Background View

struct AmbientBackgroundView: View {
    var theme: LayRunaTheme.ThemeMode = .purple
    
    var body: some View {
        ZStack {
            // Base background
            (theme == .purple ? LayRunaTheme.Purple.backgroundDeep : LayRunaTheme.Gold.backgroundDeep)
                .ignoresSafeArea()
            
            // Top right soft glow (subtle on light background)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            (theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary).opacity(0.06),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 200
                    )
                )
                .frame(width: 400, height: 400)
                .offset(x: 150, y: -100)
                .blur(radius: 60)
            
            // Bottom left soft glow
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            (theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary).opacity(0.04),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 150
                    )
                )
                .frame(width: 300, height: 300)
                .offset(x: -100, y: 300)
                .blur(radius: 40)
        }
    }
}

// MARK: - Circular Progress View

struct CircularProgressView: View {
    var progress: Double // 0.0 to 1.0
    var size: CGFloat = 48
    var lineWidth: CGFloat = 3
    var color: Color = LayRunaTheme.Purple.primary
    var showLabel: Bool = true
    
    var body: some View {
        ZStack {
            // Background circle
            Circle()
                .stroke(Color.white.opacity(0.1), lineWidth: lineWidth)
            
            // Progress circle
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.5), radius: 4, x: 0, y: 0)
            
            // Percentage label
            if showLabel {
                Text("\(Int(progress * 100))%")
                    .font(LayRunaTheme.Typography.mono(10))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Filter Chip

struct FilterChip: View {
    let label: String
    var icon: String? = nil
    var isSelected: Bool = false
    var theme: LayRunaTheme.ThemeMode = .purple
    var action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: LayRunaTheme.Spacing.xs) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(LayRunaTheme.Typography.body(14))
                        .foregroundColor(isSelected ? .white : (theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary))
                }
                Text(label)
                    .font(LayRunaTheme.Typography.caption(14))
                    .fontWeight(.medium)
            }
            .padding(.horizontal, LayRunaTheme.Spacing.md)
            .padding(.vertical, LayRunaTheme.Spacing.sm)
            .background(
                Capsule()
                    .fill(isSelected ? 
                          (theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary) :
                            (theme == .purple ? LayRunaTheme.Purple.surface : LayRunaTheme.Gold.surface))
                    .overlay(
                        Capsule()
                            .stroke(
                                isSelected ? Color.clear : (theme == .purple ? LayRunaTheme.Purple.textMuted.opacity(0.25) : LayRunaTheme.Gold.textMuted.opacity(0.25)),
                                lineWidth: 1
                            )
                    )
            )
            .foregroundColor(isSelected ? .white : LayRunaTheme.Purple.textSecondary)
            .shadow(
                color: isSelected ? (theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary).opacity(0.3) : Color.clear,
                radius: 8,
                x: 0,
                y: 4
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Level Badge

struct LevelBadge: View {
    let level: String
    var color: Color = LayRunaTheme.Purple.primary
    
    var body: some View {
        Text(level.uppercased())
            .font(LayRunaTheme.Typography.mono(10))
            .fontWeight(.bold)
            .tracking(1)
            .padding(.horizontal, LayRunaTheme.Spacing.sm)
            .padding(.vertical, LayRunaTheme.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.sm)
                    .fill(color.opacity(0.2))
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.sm)
                            .stroke(color.opacity(0.3), lineWidth: 1)
                    )
            )
            .foregroundColor(color)
    }
}

// MARK: - View Extensions

extension View {
    func glassPanel(cornerRadius: CGFloat = LayRunaTheme.Radius.lg) -> some View {
        modifier(GlassPanelModifier(cornerRadius: cornerRadius))
    }
    
    func holographicCard(theme: LayRunaTheme.ThemeMode = .purple) -> some View {
        modifier(HolographicCardModifier(theme: theme))
    }
    
    /// Use for buttons and tappable elements: ensures VoiceOver gets a clear label; hint and value optional.
    @ViewBuilder
    func layRunaAccessibility(label: String, hint: String? = nil, value: String? = nil) -> some View {
        self
            .accessibilityLabel(label)
            .modifier(LayRunaAccessibilityModifier(hint: hint, value: value))
    }
}

private struct LayRunaAccessibilityModifier: ViewModifier {
    let hint: String?
    let value: String?
    func body(content: Content) -> some View {
        content
            .modifier(OptionalHintModifier(hint: hint))
            .modifier(OptionalValueModifier(value: value))
    }
}

private struct OptionalHintModifier: ViewModifier {
    let hint: String?
    func body(content: Content) -> some View {
        if let h = hint, !h.isEmpty {
            content.accessibilityHint(h)
        } else {
            content
        }
    }
}

private struct OptionalValueModifier: ViewModifier {
    let value: String?
    func body(content: Content) -> some View {
        if let v = value, !v.isEmpty {
            content.accessibilityValue(v)
        } else {
            content
        }
    }
}

// MARK: - Minimum touch target (ADA: 44×44 pt)

extension View {
    /// Ensures tappable area is at least 44pt; use on icon-only or small buttons.
    func minTouchTarget() -> some View {
        self.contentShape(Rectangle())
            .frame(minWidth: 44, minHeight: 44)
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        AmbientBackgroundView(theme: .purple)
        
        VStack(spacing: 20) {
            // Filter chips
            HStack {
                FilterChip(label: "All", isSelected: true, action: {})
                FilterChip(label: "Beginner", action: {})
                FilterChip(label: "Business", action: {})
            }
            
            // Progress
            CircularProgressView(progress: 0.48)
            
            // Level badge
            LevelBadge(level: "Level C1")
            
            // Buttons
            Button("button.start_session".localized) {}
                .buttonStyle(GlowButtonStyle(theme: .purple))
            
            Button("button.continue".localized) {}
                .buttonStyle(GlowButtonStyle(theme: .purple, isSecondary: true))
        }
        .padding()
    }
}
