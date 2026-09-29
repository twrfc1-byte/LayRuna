// LayerCompleteView.swift
// LayRuna - Layer Method Completion Screen
// UPDATED: Passes layer to Café for proper vocabulary loading
// FIXED JAN 5: Removed duplicate ViewModel in LayRunaCafeViewWithLayer to fix triple voice bug

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI

struct LayerCompleteView: View {
    let layer: Layer
    let totalReviewed: Int
    let totalCorrect: Int
    let score: Int
    let sessionXP: Int
    let onContinue: () -> Void
    let onRetry: () -> Void
    /// Parent handles café presentation so we can gate it behind lesson flow.
    var onPracticeCafe: (() -> Void)? = nil
    /// Optional manual replay of post-layer tutor lesson.
    var onRepeatLesson: (() -> Void)? = nil
    /// When true, show "Continue to next deck" button; call when user taps it.
    var hasNextUnlocked: Bool = false
    var onNextDeck: (() -> Void)? = nil
    /// Called once when the passed celebration UI appears (e.g. to prefetch tutor lesson audio).
    var onCelebrationAppear: (() -> Void)? = nil
    
    @State private var showConfetti = false
    @State private var animateIn = false
    
    private var passed: Bool { score >= 90 }
    
    private var performanceMessage: String {
        switch score {
        case 95...100: return "¡Perfecto! 🌟"
        case 90..<95: return "¡Excelente! 🎯"
        case 80..<90: return "¡Muy bien! 💪"
        case 70..<80: return "Good effort! 👍"
        default: return "Keep practicing! 📚"
        }
    }
    
    var body: some View {
        ZStack {
            AmbientBackgroundView(theme: passed ? .gold : .purple)
            
            if showConfetti && passed {
                ConfettiView()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            
            VStack(spacing: LayRunaTheme.Spacing.xl) {
                Spacer()
                badgeView
                completionText
                scoreDisplay
                statsRow
                unlockMessage
                Spacer()
                actionButtons
                Spacer().frame(height: 40)
            }
            .padding(.horizontal, LayRunaTheme.Spacing.md)
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                animateIn = true
            }
            if passed {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { showConfetti = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { showConfetti = false }
                
                // Save last completed layer for café
                UserDefaults.standard.set(layer.code, forKey: "LayRuna_last_completed_layer")
                
                onCelebrationAppear?()
            }
        }
    }
    
    private var badgeView: some View {
        ZStack {
            Circle()
                .fill(passed
                    ? LinearGradient(colors: [LayRunaTheme.Gold.primary, LayRunaTheme.Gold.primaryLight], startPoint: .topLeading, endPoint: .bottomTrailing)
                    : LinearGradient(colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 120, height: 120)
                .shadow(color: (passed ? LayRunaTheme.Gold.primary : LayRunaTheme.Purple.primary).opacity(0.4), radius: 20)
            Text(passed ? "🏆" : "📚").font(LayRunaTheme.Typography.display(32))
        }
        .scaleEffect(animateIn ? 1 : 0.5)
        .opacity(animateIn ? 1 : 0)
    }
    
    private var completionText: some View {
        VStack(spacing: LayRunaTheme.Spacing.sm) {
            Text(performanceMessage)
                .font(LayRunaTheme.Typography.display(32))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            Text("layer.title_format".localized(with: ["code": layer.code.uppercased(), "name": LayerMethodCurriculum.localizedLayerName(for: layer.code)]))
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .opacity(animateIn ? 1 : 0)
        .offset(y: animateIn ? 0 : 20)
    }
    
    private var scoreDisplay: some View {
        VStack(spacing: LayRunaTheme.Spacing.sm) {
            Text("\(score)%")
                .font(LayRunaTheme.Typography.display(48))
                .fontWeight(.bold)
                .foregroundStyle(passed
                    ? LinearGradient(colors: [LayRunaTheme.Gold.primary, LayRunaTheme.Gold.primaryLight], startPoint: .leading, endPoint: .trailing)
                    : LinearGradient(colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight], startPoint: .leading, endPoint: .trailing))
            Text("complete.x_of_y_correct".localized(with: ["correct": "\(totalCorrect)", "reviewed": "\(totalReviewed)"]))
                .font(LayRunaTheme.Typography.caption(14))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .opacity(animateIn ? 1 : 0)
    }
    
    private var statsRow: some View {
        HStack(spacing: LayRunaTheme.Spacing.lg) {
            LayerStatBox(icon: "checkmark.circle.fill", value: "\(totalCorrect)", label: "complete.correct".localized, color: LayRunaTheme.Purple.success)
            LayerStatBox(icon: "bolt.fill", value: "+\(sessionXP)", label: "complete.xp_earned".localized, color: LayRunaTheme.Gold.primary)
            LayerStatBox(icon: "rectangle.stack.fill", value: "\(layer.cardCount)", label: "complete.cards".localized, color: LayRunaTheme.Purple.primary)
        }
        .opacity(animateIn ? 1 : 0)
    }
    
    private var unlockMessage: some View {
        Group {
            if passed {
                HStack(spacing: LayRunaTheme.Spacing.sm) {
                    Image(systemName: "cup.and.saucer.fill").foregroundColor(LayRunaTheme.Purple.success)
                    Text("complete.cafe_unlocked".localized)
                        .font(LayRunaTheme.Typography.body(14))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.success)
                }
                .padding(LayRunaTheme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .fill(LayRunaTheme.Purple.success.opacity(0.1))
                        .overlay(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg).stroke(LayRunaTheme.Purple.success.opacity(0.2), lineWidth: 1))
                )
            } else {
                Text("complete.cafe_requirement".localized)
                    .font(LayRunaTheme.Typography.caption(14))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
        }
        .opacity(animateIn ? 1 : 0)
    }
    
    private var actionButtons: some View {
        VStack(spacing: LayRunaTheme.Spacing.sm) {
            if passed {
                // Primary: Go to Café (REQUIRED to unlock next layer)
                Button(action: { onPracticeCafe?() }) {
                    HStack {
                        Image(systemName: "cup.and.saucer.fill")
                        Text("complete.practice_cafe".localized)
                    }
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(LinearGradient(colors: [LayRunaTheme.Purple.success, LayRunaTheme.Purple.success.opacity(0.8)], startPoint: .leading, endPoint: .trailing))
                    .cornerRadius(LayRunaTheme.Radius.lg)
                    .shadow(color: LayRunaTheme.Purple.success.opacity(0.4), radius: 12)
                }
                
                // Hint that café is required
                Text("complete.cafe_unlock_hint".localized)
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .padding(.bottom, LayRunaTheme.Spacing.xs)

                if let replay = onRepeatLesson {
                    Button(action: replay) {
                        HStack {
                            Image(systemName: "arrow.clockwise.circle")
                            Text("complete.repeat_lesson".localized)
                        }
                        .font(LayRunaTheme.Typography.body(14))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg).fill(LayRunaTheme.Purple.surface))
                    }
                }
                
            } else {
                Button(action: onRetry) {
                    HStack {
                        Image(systemName: "arrow.counterclockwise")
                        Text("complete.review_deck_again".localized)
                    }
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(LinearGradient(colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight], startPoint: .leading, endPoint: .trailing))
                    .cornerRadius(LayRunaTheme.Radius.lg)
                    .shadow(color: LayRunaTheme.Purple.primary.opacity(0.4), radius: 12)
                }
            }
            
            // When passed and not 100%: offer "Review deck again"; at 100% we emphasize Café only
            if passed && score < 100 {
                Button(action: onRetry) {
                    HStack {
                        Image(systemName: "arrow.counterclockwise")
                        Text("complete.review_deck_again".localized)
                    }
                    .font(LayRunaTheme.Typography.body(15))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg).fill(LayRunaTheme.Purple.surface))
                }
            }
            
            // Continue to next deck (only when passed 90% and next is unlocked)
            if passed, hasNextUnlocked, let onNext = onNextDeck {
                Button(action: onNext) {
                    HStack {
                        Image(systemName: "forward.fill")
                        Text("complete.continue_to_next_deck".localized)
                    }
                    .font(LayRunaTheme.Typography.body(15))
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg).fill(LayRunaTheme.Purple.primary))
                }
            }
            
            Button(action: onContinue) {
                Text("complete.back_to_decks".localized)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
        }
        .padding(.horizontal, LayRunaTheme.Spacing.lg)
        .opacity(animateIn ? 1 : 0)
    }
}

// MARK: - Layer Stat Box

struct LayerStatBox: View {
    let icon: String
    let value: String
    let label: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(LayRunaTheme.Typography.body(16)).foregroundColor(color)
            Text(value).font(LayRunaTheme.Typography.headline(20)).fontWeight(.bold).foregroundColor(LayRunaTheme.Purple.textPrimary)
            Text(label).font(LayRunaTheme.Typography.caption(11)).foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .frame(width: 80)
    }
}

// MARK: - Confetti View

struct ConfettiView: View {
    @State private var particles: [ConfettiParticle] = []
    
    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(particles) { particle in
                    ConfettiPiece(particle: particle)
                }
            }
            .onAppear {
                createParticles(in: geo.size)
            }
        }
    }
    
    private func createParticles(in size: CGSize) {
        particles = (0..<80).map { _ in
            ConfettiParticle(
                x: CGFloat.random(in: 0...size.width),
                y: CGFloat.random(in: -100...0),
                color: [Color.red, .blue, .green, .yellow, .purple, .orange, .pink].randomElement()!,
                size: CGFloat.random(in: 8...16),
                rotation: Double.random(in: 0...360),
                delay: Double.random(in: 0...0.5)
            )
        }
    }
}

struct ConfettiParticle: Identifiable {
    let id = UUID()
    let x: CGFloat
    let y: CGFloat
    let color: Color
    let size: CGFloat
    let rotation: Double
    let delay: Double
}

struct ConfettiPiece: View {
    let particle: ConfettiParticle
    @State private var fallen = false
    @State private var rotated = false
    
    var body: some View {
        Rectangle()
            .fill(particle.color)
            .frame(width: particle.size, height: particle.size * 0.6)
            .rotationEffect(.degrees(rotated ? particle.rotation + 360 : particle.rotation))
            .position(
                x: particle.x + (fallen ? CGFloat.random(in: -50...50) : 0),
                y: fallen ? UIScreen.main.bounds.height + 100 : particle.y
            )
            .opacity(fallen ? 0 : 1)
            .onAppear {
                withAnimation(
                    .easeIn(duration: Double.random(in: 2.0...3.5))
                    .delay(particle.delay)
                ) {
                    fallen = true
                }
                withAnimation(
                    .linear(duration: Double.random(in: 1.5...3.0))
                    .repeatForever(autoreverses: false)
                    .delay(particle.delay)
                ) {
                    rotated = true
                }
            }
    }
}

// MARK: - Deck completion cover (computes next-unlock for LayerStudyView)

struct DeckCompletionCover: View {
    let layer: Layer
    let placementLevelCode: String
    let totalReviewed: Int
    let totalCorrect: Int
    let score: Int
    let sessionXP: Int
    let onContinue: () -> Void
    let onRetry: () -> Void
    var onPracticeCafe: (() -> Void)? = nil
    var onRepeatLesson: (() -> Void)? = nil
    var onStartNextLayer: ((Layer) -> Void)? = nil
    var onCelebrationAppear: (() -> Void)? = nil
    
    private var nextLayer: Layer? { layer.nextLayer }
    private var hasNextUnlocked: Bool { nextLayer.map { LayerUnlockHelper.isLayerUnlocked($0, placementLevelCode: placementLevelCode) } ?? false }
    
    var body: some View {
        LayerCompleteView(
            layer: layer,
            totalReviewed: totalReviewed,
            totalCorrect: totalCorrect,
            score: score,
            sessionXP: sessionXP,
            onContinue: onContinue,
            onRetry: onRetry,
            onPracticeCafe: onPracticeCafe,
            onRepeatLesson: onRepeatLesson,
            hasNextUnlocked: hasNextUnlocked,
            onNextDeck: (hasNextUnlocked && nextLayer != nil) ? {
                if let next = nextLayer { onStartNextLayer?(next) }
            } : nil,
            onCelebrationAppear: onCelebrationAppear
        )
    }
}

// MARK: - Preview

#Preview {
    if let layer = LayerMethodCurriculum.layers["1a"] {
        LayerCompleteView(layer: layer, totalReviewed: 15, totalCorrect: 14, score: 93, sessionXP: 185, onContinue: {}, onRetry: {})
    }
}
