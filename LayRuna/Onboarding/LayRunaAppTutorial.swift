//
//  LayRunaAppTutorial.swift
//  LayRuna
//
//  Scalable localized tutorial - all strings come from LocalizationService/Supabase
//  To add a new language: just add translations to Supabase, no code changes needed
//

import SwiftUI

// MARK: - Main Tutorial View

struct LayRunaAppTutorial: View {
    // Parameters matching LayRunaOnboardingFlow usage
    let targetLanguage: String
    let onComplete: () -> Void
    let onSkip: () -> Void
    
    @ObservedObject private var localization = LocalizationService.shared
    @State private var currentPage: Int = 0
    
    private let totalPages = 6
    
    // Helper to localize with {language} placeholder replacement
    private func localized(_ key: String) -> String {
        key.localized.replacingOccurrences(of: "{language}", with: targetLanguage)
    }
    
    var body: some View {
        ZStack {
            AmbientBackgroundView(theme: .purple)
            
            VStack(spacing: 0) {
                // Progress bar and skip button
                HStack {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color.gray.opacity(0.3))
                                .frame(height: 4)
                            
                            RoundedRectangle(cornerRadius: 2)
                                .fill(LayRunaTheme.Purple.primary)
                                .frame(width: geometry.size.width * CGFloat(currentPage + 1) / CGFloat(totalPages), height: 4)
                        }
                    }
                    .frame(height: 4)
                    
                    Spacer()
                    
                    Button(action: { onSkip() }) {
                        Text(localized("tutorial.button.skip"))
                            .font(.subheadline)
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
                
                // Main content
                TabView(selection: $currentPage) {
                    // Page 0: Welcome
                    TutorialWelcomePage(
                        targetLanguage: targetLanguage,
                        localized: localized
                    )
                    .tag(0)
                    
                    // Page 1: Classroom lesson (each layer starts with the lesson: Lesson → Deck → Café)
                    TutorialStepPage(
                        stepNumber: 1,
                        stepLabel: localized("tutorial.classroom.step"),
                        title: localized("tutor.lesson.title"),
                        description: localized("tutorial.classroom.instruction"),
                        hint: localized("tutorial.classroom.hint"),
                        content: { TutorialDemoClassroom() }
                    )
                    .tag(1)
                    
                    // Page 2: Flashcards (deck) — interactive simulation (flip card, then rate)
                    TutorialFlashcardSimulationPage(
                        stepNumber: 2,
                        stepLabel: localized("tutorial.flashcards.step"),
                        title: localized("tutorial.flashcards.title"),
                        instruction: localized("tutorial.flashcards.instruction"),
                        localized: localized
                    )
                    .tag(2)
                    
                    // Page 3: Conversation (after lesson + flashcards)
                    TutorialStepPage(
                        stepNumber: 3,
                        stepLabel: localized("tutorial.cafe.step"),
                        title: localized("tutorial.cafe.title"),
                        description: localized("tutorial.cafe.instruction"),
                        hint: localized("tutorial.cafe.hint"),
                        content: { TutorialDemoTutors() }
                    )
                    .tag(3)
                    
                    // Page 4: Games
                    TutorialStepPage(
                        stepNumber: 4,
                        stepLabel: localized("tutorial.games.step"),
                        title: localized("tutorial.games.title"),
                        description: localized("tutorial.games.instruction"),
                        hint: localized("tutorial.games.hint"),
                        content: { TutorialDemoGames() }
                    )
                    .tag(4)
                    
                    // Page 5: Progress
                    TutorialStepPage(
                        stepNumber: 5,
                        stepLabel: localized("tutorial.progress.step"),
                        title: localized("tutorial.progress.title"),
                        description: localized("tutorial.progress.instruction"),
                        hint: localized("tutorial.progress.hint"),
                        content: { TutorialDemoProgress() }
                    )
                    .tag(5)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                
                // Navigation buttons
                HStack(spacing: 12) {
                    if currentPage > 0 {
                        Button(action: { 
                            withAnimation { currentPage -= 1 }
                        }) {
                            Image(systemName: "chevron.left")
                                .font(.title2)
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                .frame(width: 50, height: 50)
                                .background(LayRunaTheme.Purple.surface)
                                .clipShape(Circle())
                        }
                    }
                    
                    Button(action: {
                        if currentPage < totalPages - 1 {
                            withAnimation { currentPage += 1 }
                        } else {
                            onComplete()
                        }
                    }) {
                        HStack {
                            Text(currentPage == totalPages - 1 
                                 ? localized("tutorial.button.get_started") 
                                 : localized("tutorial.button.continue"))
                                .fontWeight(.semibold)
                            Image(systemName: "arrow.right")
                        }
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Color.yellow)
                        .cornerRadius(16)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
            }
        }
        .id(localization.languageChangeID) // Force re-render when language changes
    }
}

// MARK: - Welcome Page

private struct TutorialWelcomePage: View {
    let targetLanguage: String
    let localized: (String) -> String
    
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            
            ZStack {
                Circle()
                    .fill(Color.yellow.opacity(0.2))
                    .frame(width: 160, height: 160)
                    .blur(radius: 30)
                Circle()
                    .fill(Color.yellow.opacity(0.3))
                    .frame(width: 120, height: 120)
                Image(systemName: "brain.head.profile")
                    .font(LayRunaTheme.Typography.display(32))
                    .foregroundColor(.black)
            }
            
            Text(localized("tutorial.welcome.title"))
                .font(.largeTitle)
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            Text(localized("tutorial.welcome.subtitle"))
                .font(.body)
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            
            Text(localized("tutorial.expect.intro"))
                .font(.subheadline)
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
            
            HStack(spacing: 12) {
                TutorialPill(icon: "rectangle.stack.fill", text: localized("tutorial.feature.flashcards"))
                TutorialPill(icon: "bubble.left.and.bubble.right.fill", text: localized("tutorial.feature.conversation"))
                TutorialPill(icon: "chart.line.uptrend.xyaxis", text: localized("tutorial.feature.progress"))
            }
            
            Spacer()
            Spacer()
        }
    }
}

// MARK: - Tutorial Step Page

private struct TutorialStepPage<Content: View>: View {
    let stepNumber: Int
    let stepLabel: String
    let title: String
    let description: String
    let hint: String
    @ViewBuilder let content: () -> Content
    
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            
            HStack(spacing: 8) {
                Text("\(stepNumber)")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(.black)
                    .frame(width: 24, height: 24)
                    .background(Color.yellow)
                    .clipShape(Circle())
                
                Text(stepLabel)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .tracking(2)
            }
            
            Text(title)
                .font(.title)
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            content()
            
            HStack(spacing: 6) {
                Text("👆")
                Text(hint)
                    .font(.subheadline)
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
            
            Text(description)
                .font(.body)
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            
            Spacer()
            Spacer()
        }
    }
}

// MARK: - Demo Components

private struct TutorialPill: View {
    let icon: String
    let text: String
    
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
            Text(text)
                .font(.caption)
        }
        .foregroundColor(LayRunaTheme.Purple.textPrimary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(LayRunaTheme.Purple.primary.opacity(0.15))
        .cornerRadius(20)
    }
}

// MARK: - Flashcard simulation page (user tries flip + rate like real study)

private enum TutorialFlashcardPhase {
    case needFlip   // Show front, prompt to tap to flip
    case needRate   // Show back, show Hard/Good/Easy
    case rated     // Show "That's what you'll do", done
}

private struct TutorialFlashcardSimulationPage: View {
    /// Demo card front in the learner's target language.
    private var targetPhrases: TutorPhrases {
        let defaults = UserDefaults.standard
        let code = defaults.string(forKey: "targetLanguageDbCode").flatMap { $0.isEmpty ? nil : $0 }
            ?? defaults.string(forKey: "targetLanguageCode") ?? "es"
        return TutorPhrases.forLanguage(code)
    }

    let stepNumber: Int
    let stepLabel: String
    let title: String
    let instruction: String
    let localized: (String) -> String
    
    @State private var phase: TutorialFlashcardPhase = .needFlip
    @State private var isFlipped = false
    
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            HStack(spacing: 8) {
                Text("\(stepNumber)")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(.black)
                    .frame(width: 24, height: 24)
                    .background(Color.yellow)
                    .clipShape(Circle())
                Text(stepLabel)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .tracking(2)
            }
            Text(title)
                .font(.title)
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            // Card + rating or done
            ZStack {
                if phase == .rated {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 48))
                            .foregroundColor(.green)
                        Text(localized("tutorial.flashcards.sim_done"))
                            .font(.subheadline)
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .frame(height: 200)
                } else {
                    VStack(spacing: 20) {
                        tutorialCard
                        if phase == .needRate {
                            HStack(spacing: 12) {
                                TutorialRateButton(label: "study.hard".localized) { advanceToRated() }
                                TutorialRateButton(label: "study.good".localized) { advanceToRated() }
                                TutorialRateButton(label: "study.easy".localized) { advanceToRated() }
                            }
                            .padding(.top, 8)
                        }
                    }
                }
            }
            
            HStack(spacing: 6) {
                Text("👆")
                Text(phaseHint)
                    .font(.subheadline)
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
            
            Text(instruction)
                .font(.body)
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            
            Spacer()
            Spacer()
        }
    }
    
    private var tutorialCard: some View {
        Button {
            if phase == .needFlip {
                withAnimation(.spring()) {
                    isFlipped = true
                    phase = .needRate
                }
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(LayRunaTheme.Purple.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24)
                            .stroke(LayRunaTheme.Purple.primary.opacity(0.4), lineWidth: 1)
                    )
                VStack(spacing: 8) {
                    Text(targetPhrases.flag)
                        .font(.title)
                    Text(isFlipped ? "tutorial.good_morning_en".localized : targetPhrases.goodMorning)
                        .font(.title2)
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(width: 280, height: 180)
        .disabled(phase != .needFlip)
    }
    
    private var phaseHint: String {
        switch phase {
        case .needFlip: return localized("tutorial.flashcards.sim_prompt_flip")
        case .needRate: return localized("tutorial.flashcards.sim_prompt_rate")
        case .rated: return localized("tutorial.flashcards.sim_done")
        }
    }
    
    private func advanceToRated() {
        withAnimation(.easeOut(duration: 0.3)) {
            phase = .rated
        }
    }
}

private struct TutorialRateButton: View {
    let label: String
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(LayRunaTheme.Gold.backgroundDeep)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(LayRunaTheme.Gold.primary))
        }
        .buttonStyle(.plain)
    }
}

private struct TutorialDemoMicrophone: View {
    @State private var isRecording = false
    
    var body: some View {
        ZStack {
            Circle()
                .fill(isRecording ? Color.red.opacity(0.3) : Color.yellow.opacity(0.2))
                .frame(width: 120, height: 120)
                .scaleEffect(isRecording ? 1.2 : 1.0)
                .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: isRecording)
            
            Circle()
                .fill(isRecording ? Color.red : Color.yellow)
                .frame(width: 80, height: 80)
            
            Image(systemName: "mic.fill")
                .font(LayRunaTheme.Typography.title(24))
                .foregroundColor(.black)
        }
        .onTapGesture {
            isRecording.toggle()
        }
    }
}

private struct TutorialDemoClassroom: View {
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: "books.vertical.fill")
                    .foregroundColor(.white)
                Text("tabs.classroom".localized)
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                Text("tutor.lesson.classroom.step_progress".localized(with: ["current": "1", "total": "7"]))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.9))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.purple.opacity(0.8)))

            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text("tutorial.classroom.flow".localized)
                    .font(.subheadline)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.85)))
        }
        .padding(.horizontal, 24)
    }
}

private struct TutorialDemoTutors: View {
    var body: some View {
        HStack(spacing: -20) {
            ForEach(["👩‍🏫", "👨‍🏫", "👩‍💼"], id: \.self) { emoji in
                ZStack {
                    Circle()
                        .fill(Color.yellow.opacity(0.3))
                        .frame(width: 70, height: 70)
                    
                    Text(emoji)
                        .font(LayRunaTheme.Typography.title(28))
                }
            }
        }
    }
}

private struct TutorialDemoGames: View {
    var body: some View {
        HStack(spacing: 16) {
            ForEach(["🎯", "⚡️", "🎮"], id: \.self) { emoji in
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.1))
                        .frame(width: 70, height: 70)
                    
                    Text(emoji)
                        .font(LayRunaTheme.Typography.title(24))
                }
            }
        }
    }
}

private struct TutorialDemoProgress: View {
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "flame.fill")
                    .foregroundColor(.orange)
                Text("7")
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.1))
            .cornerRadius(20)
            
            VStack(spacing: 8) {
                TutorialProgressBar(progress: 0.7, color: .yellow)
                TutorialProgressBar(progress: 0.5, color: .green)
                TutorialProgressBar(progress: 0.3, color: .blue)
            }
            .frame(width: 200)
        }
    }
}

private struct TutorialProgressBar: View {
    let progress: CGFloat
    let color: Color
    
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.1))
                
                RoundedRectangle(cornerRadius: 4)
                    .fill(color)
                    .frame(width: geometry.size.width * progress)
            }
        }
        .frame(height: 8)
    }
}

// MARK: - Preview

#Preview("Tutorial") {
    LayRunaAppTutorial(
        targetLanguage: "Spanish",
        onComplete: {},
        onSkip: {}
    )
}
