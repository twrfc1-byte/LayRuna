// LayRunaOnboardingFlow.swift
// LayRuna - Complete Onboarding Flow
// Splash → Welcome → Language Selection → App Tutorial → Pre-Assessment
// Uses LayRunaDesignSystemV2 dark theme (Gold primary)
// UPDATED: Comprehensive interactive tutorial replaces basic carousel

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI

// MARK: - Onboarding Container

struct LayRunaOnboardingContainer: View {
    @Binding var didCompletePlacement: Bool
    
    @State private var currentScreen: OnboardingScreen = .splash
    @State private var selectedNativeLanguage: AppLanguage?
    @State private var selectedTargetBase: String? = nil   // dbCode e.g. "es" — which base language
    @State private var selectedTargetLanguage: AppLanguage? // final choice (for single-region languages)
    @State private var selectedTargetRegion: AppLanguage?  // chosen region when base has multiple
    
    // Persisted values (same keys as existing app)
    @AppStorage("baseLanguageName") private var baseLanguageName: String = "English"
    @AppStorage("baseLanguageCode") private var baseLanguageCode: String = "en-US"
    @AppStorage("targetLanguageName") private var targetLanguageName: String = "Spanish"
    @AppStorage("targetLanguageCode") private var targetLanguageCode: String = "es-ES"
    
    // NEW: Database language codes (ISO 639-1 format for Supabase queries)
    @AppStorage("targetLanguageDbCode") private var targetLanguageDbCode: String = "es"
    @AppStorage("baseLanguageDbCode") private var baseLanguageDbCode: String = "en"
    
    // ✅ LOCALIZATION FIX: Observe localization changes to trigger UI refresh
    @ObservedObject private var localization = LocalizationService.shared
    
    enum OnboardingScreen {
        case splash
        case welcome
        case nativeLanguage
        case targetLanguage   // Pick base language (e.g. Spanish, English)
        case targetRegion     // If multiple regions: pick region (e.g. Spain, Mexico)
        case journeyOverview  // What to expect: roadmap before tutorial
        case tutorial         // Full app tutorial + flashcard simulation
        case preAssessment
        case comfortLevel
        case assessment
    }
    
    var body: some View {
        ZStack {
            // Background
            AmbientBackgroundView(theme: .gold)
            
            // Screen content
            Group {
                switch currentScreen {
                case .splash:
                    SplashScreen(onComplete: {
                        withAnimation(.easeInOut(duration: 0.5)) {
                            currentScreen = .welcome
                        }
                    })
                    
                case .welcome:
                    WelcomeScreen(onGetStarted: {
                        withAnimation(.easeInOut(duration: 0.4)) {
                            currentScreen = .nativeLanguage
                        }
                    })
                    
                case .nativeLanguage:
                    LanguageSelectionScreen(
                        step: 1,
                        title: "onboarding.initialize_profile".localized,
                        subtitle: "onboarding.which_language_fluent".localized,
                        selectedLanguage: $selectedNativeLanguage,
                        excludeLanguage: nil,
                        onContinue: {
                            if let native = selectedNativeLanguage {
                                // Save to @AppStorage
                                baseLanguageName = native.name
                                baseLanguageCode = native.ttsCode
                                baseLanguageDbCode = native.dbCode
                                
                                // ALSO save directly to UserDefaults as backup
                                UserDefaults.standard.set(native.name, forKey: "baseLanguageName")
                                UserDefaults.standard.set(native.ttsCode, forKey: "baseLanguageCode")
                                UserDefaults.standard.set(native.dbCode, forKey: "baseLanguageDbCode")
                                UserDefaults.standard.synchronize()
                                
                                // Update UserSession immediately
                                if let lang = LayRunaLanguage.find(byCode: native.ttsCode) {
                                    UserSession.shared.baseLanguage = lang
                                }
                                
                                // ✅ LOCALIZATION FIX: Update UI language SYNCHRONOUSLY before navigation
                                LocalizationService.shared.setLanguage(native.dbCode)
                                
                                // DEBUG: Verify save
                                print("🌍 ONBOARDING: Saved base language:")
                                print("   Name: \(native.name)")
                                print("   TTS Code: \(native.ttsCode)")
                                print("   DB Code: \(native.dbCode)")
                                print("   UI Language: \(native.dbCode)")  // ✅ Added
                                print("   @AppStorage value: \(baseLanguageCode)")
                                print("   UserDefaults value: \(UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "nil")")
                            }
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .targetLanguage
                            }
                        },
                        onBack: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .welcome
                            }
                        }
                    )
                    
                case .targetLanguage:
                    TargetLanguageBaseSelectionScreen(
                        step: 2,
                        selectedBaseDbCode: $selectedTargetBase,
                        excludeNativeDbCode: selectedNativeLanguage?.dbCode,
                        onContinue: {
                            guard let base = selectedTargetBase else { return }
                            if AppLanguages.hasMultipleRegions(base: base) {
                                withAnimation(.easeInOut(duration: 0.4)) {
                                    currentScreen = .targetRegion
                                }
                            } else {
                                saveTargetFromBase(base)
                                withAnimation(.easeInOut(duration: 0.4)) {
                                    currentScreen = .journeyOverview
                                }
                            }
                        },
                        onBack: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .nativeLanguage
                            }
                        }
                    )
                    
                case .targetRegion:
                    TargetRegionSelectionScreen(
                        selectedBaseDbCode: selectedTargetBase ?? "",
                        selectedRegion: $selectedTargetRegion,
                        onContinue: {
                            if let target = selectedTargetRegion {
                                saveTargetLanguage(target)
                            }
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .journeyOverview
                            }
                        },
                        onBack: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .targetLanguage
                            }
                        }
                    )
                    
                case .journeyOverview:
                    OnboardingJourneyOverview(
                        targetLanguage: targetLanguageName,
                        onContinue: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .tutorial
                            }
                        },
                        onBack: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                if let base = selectedTargetBase, AppLanguages.hasMultipleRegions(base: base) {
                                    currentScreen = .targetRegion
                                } else {
                                    currentScreen = .targetLanguage
                                }
                            }
                        }
                    )
                    
                case .tutorial:
                    // UPDATED: Use comprehensive app tutorial
                    LayRunaAppTutorial(
                        targetLanguage: targetLanguageName,
                        onComplete: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .preAssessment
                            }
                        },
                        onSkip: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .preAssessment
                            }
                        }
                    )
                    
                case .preAssessment:
                    PreAssessmentScreen(
                        targetLanguage: targetLanguageName,
                        onStartAssessment: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .comfortLevel
                            }
                        },
                        onSkipAsBeginner: {
                            // Set to absolute beginner and complete
                            UserDefaults.standard.set("L0", forKey: "placementLevelCode")
                            didCompletePlacement = true
                        }
                    )
                
                case .comfortLevel:
                    ComfortLevelScreen(
                        targetLanguage: targetLanguageName,
                        onContinue: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .assessment
                            }
                        },
                        onBack: {
                            withAnimation(.easeInOut(duration: 0.4)) {
                                currentScreen = .preAssessment
                            }
                        }
                    )
                    
                case .assessment:
                    // Use new assessment view that integrates with existing ViewModel
                    LayRunaAssessmentContainer(didCompletePlacement: $didCompletePlacement)
                }
            }
            .transition(.opacity.combined(with: .move(edge: .trailing)))
        }
        // ✅ LOCALIZATION FIX: Force complete re-render when language changes
        .id(localization.languageChangeID)
        // SYNC PLACEMENT AND LANGUAGE TO CLOUD when completed
        .onChange(of: didCompletePlacement) { _, completed in
            if completed {
                Task {
                    // Get placement level from UserDefaults
                    let placementLevel = UserDefaults.standard.string(forKey: "placementLevelCode") ?? "1a"
                    
                    // Sync placement to Supabase
                    await LayRunaAuthService.shared.savePlacementStatus(
                        completed: true,
                        level: placementLevel,
                        language: targetLanguageDbCode
                    )
                    
                    // Sync language preferences to Supabase (full locale so region is preserved)
                    await LayRunaAuthService.shared.saveLanguagePreferences(
                        targetLanguageCode: targetLanguageCode,
                        targetLanguageName: targetLanguageName,
                        baseLanguageCode: baseLanguageDbCode,
                        baseLanguageName: baseLanguageName
                    )
                    
                    print("☁️ Placement & language synced: level=\(placementLevel), \(baseLanguageName) → \(targetLanguageName)")
                }
            }
        }
        .onChange(of: currentScreen) { _, newScreen in
            if case .targetRegion = newScreen {
                selectedTargetRegion = nil
            }
        }
    }
    
    private func saveTargetLanguage(_ target: AppLanguage) {
        targetLanguageName = target.name
        targetLanguageCode = target.ttsCode
        targetLanguageDbCode = target.dbCode
        UserDefaults.standard.set(target.name, forKey: "targetLanguageName")
        UserDefaults.standard.set(target.ttsCode, forKey: "targetLanguageCode")
        UserDefaults.standard.set(target.dbCode, forKey: "targetLanguageDbCode")
        UserDefaults.standard.synchronize()
        if let lang = LayRunaLanguage.find(byCode: target.ttsCode) {
            UserSession.shared.targetLanguage = lang
        }
        print("🌍 ONBOARDING: Saved target language: \(target.name) (\(target.ttsCode))")
    }
    
    private func saveTargetFromBase(_ base: String) {
        guard let target = AppLanguages.regions(forBase: base).first else { return }
        saveTargetLanguage(target)
    }
}

// MARK: - Splash Screen

struct SplashScreen: View {
    let onComplete: () -> Void
    
    @State private var logoOpacity: Double = 0
    @State private var logoScale: Double = 0.8
    
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            
            // Full brand logo (mark + LAYRUNA + tagline)
            LayRunaFullLogo(maxWidth: 240)
                .opacity(logoOpacity)
                .scaleEffect(logoScale)
            
            Spacer()
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) {
                logoOpacity = 1
                logoScale = 1
            }
            
            // Auto-advance after 2 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                onComplete()
            }
        }
    }
}


// MARK: - Welcome Screen

struct WelcomeScreen: View {
    let onGetStarted: () -> Void
    
    @State private var animateIn = false
    
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            
            // Hero section
            VStack(spacing: 16) {
                // Full brand logo
                LayRunaFullLogo(maxWidth: 200)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 20)
                
                Text("brand.tagline_full".localized)
                    .font(LayRunaTheme.Typography.title(24))
                    .fontWeight(.medium)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    .multilineTextAlignment(.center)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 20)
            }
            .animation(.easeOut(duration: 0.6).delay(0.1), value: animateIn)
            
            Spacer()
            
            // Feature pills
            VStack(spacing: 12) {
                FeaturePill(icon: "person.fill", text: "onboarding.feature_ai_tutor".localized, color: LayRunaTheme.Gold.primary)
                FeaturePill(icon: "bubble.left.and.bubble.right.fill", text: "onboarding.feature_conversations".localized, color: Color(hex: "8b5cf6"))
                FeaturePill(icon: "lightbulb.fill", text: "onboarding.feature_tips".localized, color: Color(hex: "10b981"))
            }
            .padding(.horizontal, 40)
            .opacity(animateIn ? 1 : 0)
            .offset(y: animateIn ? 0 : 30)
            .animation(.easeOut(duration: 0.6).delay(0.3), value: animateIn)
            
            Spacer()
            
            // CTA Button
            VStack(spacing: 16) {
                Button(action: onGetStarted) {
                    HStack {
                        Text("onboarding.get_started".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                        
                        Image(systemName: "arrow.right")
                            .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.bold)
                    }
                    .foregroundColor(LayRunaTheme.Gold.backgroundDeep)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .fill(LayRunaTheme.Gold.primary)
                            .shadow(color: LayRunaTheme.Gold.primary.opacity(0.4), radius: 16, x: 0, y: 8)
                    )
                }
                .padding(.horizontal, 24)
                .opacity(animateIn ? 1 : 0)
                .offset(y: animateIn ? 0 : 20)
                .animation(.easeOut(duration: 0.6).delay(0.5), value: animateIn)
            }
            .padding(.bottom, 48)
        }
        .onAppear {
            animateIn = true
        }
    }
}

// MARK: - Journey Overview (What to Expect)

struct OnboardingJourneyOverview: View {
    let targetLanguage: String
    let onContinue: () -> Void
    let onBack: () -> Void
    
    @State private var animateIn = false
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        .frame(width: 44, height: 44)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    Text("onboarding.journey.title".localized)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Gold.textMuted)
                        .textCase(.uppercase)
                        .tracking(2)
                    
                    Text("onboarding.journey.subtitle".localized(with: ["language": targetLanguage]))
                        .font(LayRunaTheme.Typography.title(24))
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        .multilineTextAlignment(.leading)
                    
                    VStack(spacing: 16) {
                        JourneyStepRow(step: 1, icon: "checkmark.circle.fill", title: "onboarding.journey.step1".localized, subtitle: "onboarding.journey.step1_detail".localized, isDone: true)
                        JourneyStepRow(step: 2, icon: "book.closed.fill", title: "onboarding.journey.step2".localized, subtitle: "onboarding.journey.step2_detail".localized, isDone: false)
                        JourneyStepRow(step: 3, icon: "waveform", title: "onboarding.journey.step3".localized, subtitle: "onboarding.journey.step3_detail".localized, isDone: false)
                        JourneyStepRow(step: 4, icon: "sparkles", title: "onboarding.journey.step4".localized, subtitle: "onboarding.journey.step4_detail".localized, isDone: false)
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 120)
            }
            
            VStack(spacing: 0) {
                LinearGradient(colors: [LayRunaTheme.Gold.backgroundDeep.opacity(0), LayRunaTheme.Gold.backgroundDeep], startPoint: .top, endPoint: .bottom)
                    .frame(height: 32)
                Button(action: onContinue) {
                    HStack {
                        Text("onboarding.continue".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                        Image(systemName: "arrow.right")
                            .font(LayRunaTheme.Typography.body(14))
                            .fontWeight(.bold)
                    }
                    .foregroundColor(LayRunaTheme.Gold.backgroundDeep)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).fill(LayRunaTheme.Gold.primary))
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
                .background(LayRunaTheme.Gold.backgroundDeep)
            }
        }
        .opacity(animateIn ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.4)) { animateIn = true } }
    }
}

struct JourneyStepRow: View {
    let step: Int
    let icon: String
    let title: String
    let subtitle: String
    let isDone: Bool
    
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                Circle()
                    .fill(isDone ? LayRunaTheme.Gold.primary : LayRunaTheme.Gold.surface)
                    .frame(width: 40, height: 40)
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(LayRunaTheme.Gold.backgroundDeep)
                } else {
                    Text("\(step)")
                        .font(LayRunaTheme.Typography.headline(14))
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(LayRunaTheme.Typography.headline(15))
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                Text(subtitle)
                    .font(LayRunaTheme.Typography.caption(13))
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
            Spacer()
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).fill(LayRunaTheme.Gold.surface.opacity(0.5)))
    }
}

struct FeaturePill: View {
    let icon: String
    let text: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                .foregroundColor(color)
            
            Text(text)
                .font(LayRunaTheme.Typography.body(14))
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.05))
                .overlay(
                    Capsule()
                        .stroke(color.opacity(0.2), lineWidth: 1)
                )
        )
    }
}

// MARK: - Language Selection Screen

struct LanguageSelectionScreen: View {
    let step: Int
    let title: String
    let subtitle: String
    @Binding var selectedLanguage: AppLanguage?
    let excludeLanguage: AppLanguage?
    let onContinue: () -> Void
    let onBack: () -> Void
    
    @State private var searchText = ""
    
    private var filteredLanguages: [AppLanguage] {
        var languages = AppLanguages.all
        
        // Exclude the already selected language (for target selection)
        if let exclude = excludeLanguage {
            languages = languages.filter { $0.ttsCode != exclude.ttsCode }
        }
        
        // Filter by search
        if !searchText.isEmpty {
            languages = languages.filter {
                $0.name.lowercased().contains(searchText.lowercased())
            }
        }
        
        return languages
    }
    
    private var popularLanguages: [AppLanguage] {
        let popular = ["en-US", "es-ES", "zh-CN"]
        return AppLanguages.all.filter { popular.contains($0.ttsCode) && $0.ttsCode != excludeLanguage?.ttsCode }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 8) {
                // Back button and step indicator
                HStack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(LayRunaTheme.Typography.headline(18))
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    }
                    
                    Spacer()
                    
                    // Step dots
                    HStack(spacing: 8) {
                        Circle()
                            .fill(step >= 1 ? LayRunaTheme.Gold.primary : Color.white.opacity(0.2))
                            .frame(width: 8, height: 8)
                        Circle()
                            .fill(step >= 2 ? LayRunaTheme.Gold.primary : Color.white.opacity(0.2))
                            .frame(width: 8, height: 8)
                    }
                    
                    Spacer()
                    
                    // Placeholder for symmetry
                    Color.clear.frame(width: 20, height: 20)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                
                // Title
                VStack(spacing: 4) {
                    Text(title)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Gold.textMuted)
                        .textCase(.uppercase)
                        .tracking(2)
                    
                    Text(subtitle)
                        .font(LayRunaTheme.Typography.title(22))
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 16)
            }
            
            // Search bar
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
                
                TextField("onboarding.search_languages".localized, text: $searchText)
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    .autocorrectionDisabled()
                
                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(LayRunaTheme.Typography.body(16))
                            .foregroundColor(LayRunaTheme.Gold.textMuted)
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(LayRunaTheme.Gold.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .stroke(Color.white.opacity(0.05), lineWidth: 1)
                    )
            )
            .padding(.horizontal, 20)
            .padding(.top, 24)
            
            // Language grid
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Popular section (only if not searching)
                    if searchText.isEmpty && !popularLanguages.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("onboarding.popular".localized)
                                .font(LayRunaTheme.Typography.mono(12))
                                .foregroundColor(LayRunaTheme.Gold.textMuted)
                                .tracking(2)
                            
                            LazyVGrid(columns: [
                                GridItem(.flexible()),
                                GridItem(.flexible()),
                                GridItem(.flexible())
                            ], spacing: 12) {
                                ForEach(popularLanguages) { language in
                                    LanguageCard(
                                        language: language,
                                        isSelected: selectedLanguage?.ttsCode == language.ttsCode,
                                        onSelect: { selectedLanguage = language }
                                    )
                                }
                            }
                        }
                    }
                    
                    // All languages
                    VStack(alignment: .leading, spacing: 12) {
                        Text(searchText.isEmpty ? "onboarding.all_languages".localized : "onboarding.results".localized)
                            .font(LayRunaTheme.Typography.mono(12))
                            .foregroundColor(LayRunaTheme.Gold.textMuted)
                            .tracking(2)
                        
                        LazyVGrid(columns: [
                            GridItem(.flexible()),
                            GridItem(.flexible()),
                            GridItem(.flexible())
                        ], spacing: 12) {
                            ForEach(filteredLanguages) { language in
                                LanguageCard(
                                    language: language,
                                    isSelected: selectedLanguage?.ttsCode == language.ttsCode,
                                    onSelect: { selectedLanguage = language }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 120)
            }
            
            Spacer()
            
            // Continue button
            VStack(spacing: 0) {
                // Gradient fade
                LinearGradient(
                    colors: [LayRunaTheme.Gold.backgroundDeep.opacity(0), LayRunaTheme.Gold.backgroundDeep],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 40)
                
                Button(action: onContinue) {
                    HStack {
                        Text("onboarding.continue".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                        
                        Image(systemName: "arrow.right")
                            .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.bold)
                    }
                    .foregroundColor(selectedLanguage != nil ? LayRunaTheme.Gold.backgroundDeep : LayRunaTheme.Gold.textMuted)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .fill(selectedLanguage != nil ? LayRunaTheme.Gold.primary : LayRunaTheme.Gold.surface)
                    )
                }
                .disabled(selectedLanguage == nil)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .background(LayRunaTheme.Gold.backgroundDeep)
            }
        }
    }
}

struct LanguageCard: View {
    let language: AppLanguage
    let isSelected: Bool
    let onSelect: () -> Void
    
    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 8) {
                // Flag
                Text(language.flag)
                    .font(LayRunaTheme.Typography.title(28))
                    .grayscale(isSelected ? 0 : 0.8)
                    .saturation(isSelected ? 1 : 0.3)
                
                // Name
                Text(language.name)
                    .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(isSelected ? .bold : .medium)
                    .foregroundColor(isSelected ? .white : LayRunaTheme.Gold.textSecondary)
                    .lineLimit(1)
                
                // Selected indicator
                if isSelected {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(LayRunaTheme.Typography.caption(12))
                        Text("onboarding.native".localized)
                            .font(LayRunaTheme.Typography.mono(12))
                    }
                    .foregroundColor(LayRunaTheme.Gold.primary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(isSelected ? LayRunaTheme.Gold.surface : Color.white.opacity(0.02))
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .stroke(
                                isSelected ? LayRunaTheme.Gold.primary : Color.white.opacity(0.05),
                                lineWidth: isSelected ? 2 : 1
                            )
                    )
                    .shadow(
                        color: isSelected ? LayRunaTheme.Gold.primary.opacity(0.2) : Color.clear,
                        radius: 12,
                        x: 0,
                        y: 4
                    )
            )
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: isSelected)
    }
}

// MARK: - Target Language Base Selection (step 2a: which language?)

struct TargetLanguageBaseSelectionScreen: View {
    let step: Int
    @Binding var selectedBaseDbCode: String?
    let excludeNativeDbCode: String?
    let onContinue: () -> Void
    let onBack: () -> Void
    
    private var bases: [(name: String, dbCode: String)] {
        AppLanguages.targetBases.filter { excludeNativeDbCode == nil || $0.dbCode != excludeNativeDbCode }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Circle().fill(step >= 1 ? LayRunaTheme.Gold.primary : Color.white.opacity(0.2)).frame(width: 8, height: 8)
                    Circle().fill(step >= 2 ? LayRunaTheme.Gold.primary : Color.white.opacity(0.2)).frame(width: 8, height: 8)
                }
                Spacer()
                Color.clear.frame(width: 20, height: 20)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            
            VStack(spacing: 4) {
                Text("onboarding.choose_goal".localized)
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
                    .textCase(.uppercase)
                    .tracking(2)
                Text("onboarding.what_language_learn".localized)
                    .font(LayRunaTheme.Typography.title(22))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 16)
            
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(bases, id: \.dbCode) { base in
                        Button {
                            selectedBaseDbCode = base.dbCode
                        } label: {
                            VStack(spacing: 8) {
                                Text(baseLanguageFlag(dbCode: base.dbCode))
                                    .font(LayRunaTheme.Typography.title(28))
                                    .grayscale(selectedBaseDbCode == base.dbCode ? 0 : 0.8)
                                    .saturation(selectedBaseDbCode == base.dbCode ? 1 : 0.3)
                                Text(base.name)
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .fontWeight(selectedBaseDbCode == base.dbCode ? .bold : .medium)
                                    .foregroundColor(selectedBaseDbCode == base.dbCode ? .white : LayRunaTheme.Gold.textSecondary)
                                    .lineLimit(1)
                                if selectedBaseDbCode == base.dbCode {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(LayRunaTheme.Typography.caption(12))
                                        .foregroundColor(LayRunaTheme.Gold.primary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                    .fill(selectedBaseDbCode == base.dbCode ? LayRunaTheme.Gold.surface : Color.white.opacity(0.02))
                                    .overlay(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).stroke(selectedBaseDbCode == base.dbCode ? LayRunaTheme.Gold.primary : Color.white.opacity(0.05), lineWidth: selectedBaseDbCode == base.dbCode ? 2 : 1))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 120)
            }
            
            VStack(spacing: 0) {
                LinearGradient(colors: [LayRunaTheme.Gold.backgroundDeep.opacity(0), LayRunaTheme.Gold.backgroundDeep], startPoint: .top, endPoint: .bottom)
                    .frame(height: 40)
                Button(action: onContinue) {
                    HStack {
                        Text("onboarding.continue".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                        Image(systemName: "arrow.right")
                            .font(LayRunaTheme.Typography.body(14))
                            .fontWeight(.bold)
                    }
                    .foregroundColor(selectedBaseDbCode != nil ? LayRunaTheme.Gold.backgroundDeep : LayRunaTheme.Gold.textMuted)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).fill(selectedBaseDbCode != nil ? LayRunaTheme.Gold.primary : LayRunaTheme.Gold.surface))
                }
                .disabled(selectedBaseDbCode == nil)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .background(LayRunaTheme.Gold.backgroundDeep)
            }
        }
    }
    
    private func baseLanguageFlag(dbCode: String) -> String {
        AppLanguages.byDbCode(dbCode)?.flag ?? "🌍"
    }
}

// MARK: - Target Region Selection (step 2b: which variety?)

struct TargetRegionSelectionScreen: View {
    let selectedBaseDbCode: String
    @Binding var selectedRegion: AppLanguage?
    let onContinue: () -> Void
    let onBack: () -> Void
    
    private var regions: [AppLanguage] {
        AppLanguages.regions(forBase: selectedBaseDbCode)
    }
    
    private var baseName: String {
        LayRunaLanguage.baseName(for: regions.first?.ttsCode ?? "")
    }
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                }
                Spacer()
                Color.clear.frame(width: 20, height: 20)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            
            VStack(spacing: 4) {
                Text("onboarding.which_region".localized)
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
                    .textCase(.uppercase)
                    .tracking(2)
                Text("onboarding.which_region_subtitle".localized.replacingOccurrences(of: "{language}", with: baseName))
                    .font(LayRunaTheme.Typography.title(22))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 16)
            
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(regions, id: \.ttsCode) { lang in
                        Button {
                            selectedRegion = lang
                        } label: {
                            VStack(spacing: 8) {
                                Text(lang.flag)
                                    .font(LayRunaTheme.Typography.title(28))
                                    .grayscale(selectedRegion?.ttsCode == lang.ttsCode ? 0 : 0.8)
                                    .saturation(selectedRegion?.ttsCode == lang.ttsCode ? 1 : 0.3)
                                Text(lang.name)
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .fontWeight(selectedRegion?.ttsCode == lang.ttsCode ? .bold : .medium)
                                    .foregroundColor(selectedRegion?.ttsCode == lang.ttsCode ? .white : LayRunaTheme.Gold.textSecondary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                if selectedRegion?.ttsCode == lang.ttsCode {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(LayRunaTheme.Typography.caption(12))
                                        .foregroundColor(LayRunaTheme.Gold.primary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                    .fill(selectedRegion?.ttsCode == lang.ttsCode ? LayRunaTheme.Gold.surface : Color.white.opacity(0.02))
                                    .overlay(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).stroke(selectedRegion?.ttsCode == lang.ttsCode ? LayRunaTheme.Gold.primary : Color.white.opacity(0.05), lineWidth: selectedRegion?.ttsCode == lang.ttsCode ? 2 : 1))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 120)
            }
            
            VStack(spacing: 0) {
                LinearGradient(colors: [LayRunaTheme.Gold.backgroundDeep.opacity(0), LayRunaTheme.Gold.backgroundDeep], startPoint: .top, endPoint: .bottom)
                    .frame(height: 40)
                Button(action: onContinue) {
                    HStack {
                        Text("onboarding.continue".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                        Image(systemName: "arrow.right")
                            .font(LayRunaTheme.Typography.body(14))
                            .fontWeight(.bold)
                    }
                    .foregroundColor(selectedRegion != nil ? LayRunaTheme.Gold.backgroundDeep : LayRunaTheme.Gold.textMuted)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).fill(selectedRegion != nil ? LayRunaTheme.Gold.primary : LayRunaTheme.Gold.surface))
                }
                .disabled(selectedRegion == nil)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .background(LayRunaTheme.Gold.backgroundDeep)
            }
        }
    }
}

// MARK: - Onboarding Carousel

struct OnboardingCarouselScreen: View {
    let targetLanguage: String
    let onComplete: () -> Void
    let onSkip: () -> Void
    
    @State private var currentPage = 0
    
    private var slides: [(icon: String, title: String, description: String, accentColor: Color)] { [
        ("chart.bar.fill", "onboarding.slide_level_title".localized, "onboarding.slide_level_desc".localized, Color(hex: "8b5cf6")),
        ("person.wave.2.fill", "onboarding.slide_ai_title".localized, "onboarding.feature_ai_desc".localized, Color(hex: "d4af35")),
        ("cup.and.saucer.fill", "tutorial.recap_cafe".localized, "onboarding.feature_cafe_desc".localized, Color(hex: "8b5cf6"))
    ] }
    
    var body: some View {
        VStack(spacing: 0) {
            // Skip button
            HStack {
                Spacer()
                Button(action: onSkip) {
                    Text("onboarding.skip".localized)
                        .font(LayRunaTheme.Typography.body(14))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Gold.textMuted)
                }
                .padding(.trailing, 24)
                .padding(.top, 16)
            }
            
            Spacer()
            
            // Carousel content
            TabView(selection: $currentPage) {
                ForEach(0..<slides.count, id: \.self) { index in
                    CarouselSlide(
                        icon: slides[index].icon,
                        title: slides[index].title,
                        description: slides[index].description.replacingOccurrences(of: "{language}", with: targetLanguage),
                        accentColor: slides[index].accentColor
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            
            // Custom page indicator
            HStack(spacing: 8) {
                ForEach(0..<slides.count, id: \.self) { index in
                    Capsule()
                        .fill(index == currentPage ? LayRunaTheme.Gold.primary : Color.white.opacity(0.2))
                        .frame(width: index == currentPage ? 24 : 8, height: 8)
                        .animation(.easeInOut(duration: 0.3), value: currentPage)
                }
            }
            .padding(.bottom, 40)
            
            Spacer()
            
            // Continue button
            Button(action: {
                if currentPage < slides.count - 1 {
                    withAnimation {
                        currentPage += 1
                    }
                } else {
                    onComplete()
                }
            }) {
                HStack {
                    Text(currentPage < slides.count - 1 ? "common.next".localized : "onboarding.lets_begin".localized)
                        .font(LayRunaTheme.Typography.headline(16))
                        .fontWeight(.bold)
                    
                    Image(systemName: "arrow.right")
                        .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.bold)
                }
                .foregroundColor(LayRunaTheme.Gold.backgroundDeep)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                        .fill(LayRunaTheme.Gold.primary)
                        .shadow(color: LayRunaTheme.Gold.primary.opacity(0.4), radius: 16, x: 0, y: 8)
                )
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 48)
        }
    }
}

struct CarouselSlide: View {
    let icon: String
    let title: String
    let description: String
    let accentColor: Color
    
    var body: some View {
        VStack(spacing: 32) {
            // Icon with glow
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accentColor.opacity(0.3), Color.clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 80
                        )
                    )
                    .frame(width: 160, height: 160)
                    .blur(radius: 20)
                
                Circle()
                    .fill(accentColor.opacity(0.1))
                    .frame(width: 120, height: 120)
                    .overlay(
                        Circle()
                            .stroke(accentColor.opacity(0.2), lineWidth: 2)
                    )
                
                Image(systemName: icon)
                    .font(.system(size: 48, weight: .medium))
                    .foregroundColor(accentColor)
            }
            
            VStack(spacing: 12) {
                Text(title)
                    .font(LayRunaTheme.Typography.title(28))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                
                Text(description)
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
        }
    }
}

// MARK: - Pre-Assessment Screen

struct PreAssessmentScreen: View {
    let targetLanguage: String
    let onStartAssessment: () -> Void
    let onSkipAsBeginner: () -> Void
    
    @State private var animateIn = false
    @State private var meterProgress: Double = 0
    
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            
            // Animated level meter
            ZStack {
                // Glow
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [LayRunaTheme.Gold.primary.opacity(0.2), Color.clear],
                            center: .center,
                            startRadius: 40,
                            endRadius: 120
                        )
                    )
                    .frame(width: 240, height: 240)
                    .blur(radius: 30)
                
                // Arc background
                Circle()
                    .trim(from: 0.15, to: 0.85)
                    .stroke(Color.white.opacity(0.1), lineWidth: 12)
                    .frame(width: 180, height: 180)
                    .rotationEffect(.degrees(90))
                
                // Animated arc
                Circle()
                    .trim(from: 0.15, to: 0.15 + (meterProgress * 0.7))
                    .stroke(
                        LinearGradient(
                            colors: [Color(hex: "8b5cf6"), LayRunaTheme.Gold.primary],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    )
                    .frame(width: 180, height: 180)
                    .rotationEffect(.degrees(90))
                
                // Center icon
                VStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.system(size: 36, weight: .medium))
                        .foregroundColor(LayRunaTheme.Gold.primary)
                    
                    Text("?")
                        .font(LayRunaTheme.Typography.display(32))
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                }
            }
            .opacity(animateIn ? 1 : 0)
            .scaleEffect(animateIn ? 1 : 0.8)
            
            // Title
            VStack(spacing: 8) {
                Text("placement.find_your_level".localized)
                    .font(LayRunaTheme.Typography.title(24))
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                
                Text("placement.level".localized(with: ["language": targetLanguage]))
                    .font(LayRunaTheme.Typography.display(32))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Gold.primary)
            }
            .padding(.top, 32)
            .opacity(animateIn ? 1 : 0)
            .offset(y: animateIn ? 0 : 20)
            
            Spacer()
            
            // What to expect card
            VStack(alignment: .leading, spacing: 16) {
                Text("placement.what_to_expect".localized)
                    .font(LayRunaTheme.Typography.mono(12))
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
                    .tracking(2)
                
                HStack(spacing: 24) {
                    ExpectationItem(icon: "clock.fill", text: "placement.duration".localized)
                    ExpectationItem(icon: "headphones", text: "placement.listen_speak".localized)
                    ExpectationItem(icon: "list.bullet", text: "placement.question_count".localized)
                }
                Text("placement.after_assessment".localized)
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
                    .padding(.top, 8)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                    .fill(LayRunaTheme.Gold.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                            .stroke(Color.white.opacity(0.05), lineWidth: 1)
                    )
            )
            .padding(.horizontal, 24)
            .opacity(animateIn ? 1 : 0)
            .offset(y: animateIn ? 0 : 30)
            
            Spacer()
            
            // Buttons
            VStack(spacing: 16) {
                Button(action: onStartAssessment) {
                    HStack {
                        Text("placement.start_assessment".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                        
                        Image(systemName: "arrow.right")
                            .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.bold)
                    }
                    .foregroundColor(LayRunaTheme.Gold.backgroundDeep)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .fill(LayRunaTheme.Gold.primary)
                            .shadow(color: LayRunaTheme.Gold.primary.opacity(0.4), radius: 16, x: 0, y: 8)
                    )
                }
                
                Button(action: onSkipAsBeginner) {
                    Text("placement.complete_beginner".localized)
                        .font(LayRunaTheme.Typography.body(14))
                        .foregroundColor(LayRunaTheme.Gold.textMuted)
                        .underline()
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 48)
            .opacity(animateIn ? 1 : 0)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.6)) {
                animateIn = true
            }
            
            // Animate the meter
            withAnimation(.easeInOut(duration: 1.5).delay(0.3)) {
                meterProgress = 0.6
            }
            
            // Loop the meter animation
            Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
                withAnimation(.easeInOut(duration: 1.5)) {
                    meterProgress = meterProgress > 0.5 ? 0.3 : 0.7
                }
            }
        }
    }
}

struct ExpectationItem: View {
    let icon: String
    let text: String
    
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Gold.primary)
            
            Text(text)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Gold.textSecondary)
        }
    }
}

// MARK: - Comfort Level Screen

struct ComfortLevelScreen: View {
    let targetLanguage: String
    let onContinue: () -> Void
    let onBack: () -> Void
    
    @State private var experienceLevel: ExperienceLevel? = nil
    @State private var speakingComfort: SpeakingComfort? = nil
    @State private var learningMethods: Set<LearningMethod> = []
    @State private var animateIn = false
    
    enum ExperienceLevel: String, CaseIterable {
        case never = "never"
        case basics = "basics"
        case conversational = "conversational"
        case advanced = "advanced"
        
        var icon: String {
            switch self {
            case .never: return "leaf"
            case .basics: return "book"
            case .conversational: return "bubble.left.and.bubble.right"
            case .advanced: return "star"
            }
        }
        
        var localizedText: String {
            switch self {
            case .never: return "onboarding.experience_never".localized
            case .basics: return "onboarding.experience_basics".localized
            case .conversational: return "onboarding.experience_conversational".localized
            case .advanced: return "onboarding.experience_advanced".localized
            }
        }
    }
    
    enum SpeakingComfort: String, CaseIterable {
        case notComfortable = "notComfortable"
        case somewhat = "somewhat"
        case veryComfortable = "veryComfortable"
        
        var localizedText: String {
            switch self {
            case .notComfortable: return "onboarding.speaking_not_comfortable".localized
            case .somewhat: return "onboarding.speaking_somewhat".localized
            case .veryComfortable: return "onboarding.speaking_very".localized
            }
        }
        
        var icon: String {
            switch self {
            case .notComfortable: return "mic.slash"
            case .somewhat: return "mic"
            case .veryComfortable: return "mic.badge.plus"
            }
        }
    }
    
    enum LearningMethod: String, CaseIterable {
        case apps = "Apps"
        case classes = "Classes"
        case selfStudy = "Self-study"
        case immersion = "Immersion"
        case none = "None yet"
        
        var icon: String {
            switch self {
            case .apps: return "iphone"
            case .classes: return "person.3"
            case .selfStudy: return "book.closed"
            case .immersion: return "globe"
            case .none: return "questionmark.circle"
            }
        }
        
        var localizedText: String {
            switch self {
            case .apps: return "onboarding.method_apps".localized
            case .classes: return "onboarding.method_classes".localized
            case .selfStudy: return "onboarding.method_self_study".localized
            case .immersion: return "onboarding.method_immersion".localized
            case .none: return "onboarding.method_none".localized
            }
        }
    }
    
    var canContinue: Bool {
        experienceLevel != nil && speakingComfort != nil
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header with back button
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(LayRunaTheme.Gold.surface.opacity(0.8)))
                }
                
                Spacer()
                
                Text("placement.about_you".localized)
                    .font(LayRunaTheme.Typography.headline(16))
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                
                Spacer()
                
                // Invisible spacer for centering
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            
            ScrollView(showsIndicators: false) {
                VStack(spacing: 32) {
                    // Title
                    VStack(spacing: 8) {
                        Text("placement.tell_us".localized)
                            .font(LayRunaTheme.Typography.title(22))
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        
                        Text("placement.journey".localized(with: ["language": targetLanguage]))
                            .font(LayRunaTheme.Typography.title(22))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Gold.primary)
                    }
                    .padding(.top, 16)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 20)
                    
                    // Question 1: Experience Level
                    VStack(alignment: .leading, spacing: 12) {
                        Text("placement.studied_before".localized(with: ["language": targetLanguage]))
                            .font(LayRunaTheme.Typography.headline(15))
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        
                        VStack(spacing: 10) {
                            ForEach(ExperienceLevel.allCases, id: \.self) { level in
                                ComfortOptionButton(
                                    icon: level.icon,
                                    text: level.localizedText,
                                    isSelected: experienceLevel == level,
                                    onSelect: { experienceLevel = level }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 30)
                    
                    // Question 2: Speaking Comfort
                    VStack(alignment: .leading, spacing: 12) {
                        Text("placement.speaking_comfort".localized)
                            .font(LayRunaTheme.Typography.headline(15))
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        
                        VStack(spacing: 10) {
                            ForEach(SpeakingComfort.allCases, id: \.self) { comfort in
                                ComfortOptionButton(
                                    icon: comfort.icon,
                                    text: comfort.localizedText,
                                    isSelected: speakingComfort == comfort,
                                    onSelect: { speakingComfort = comfort }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 40)
                    
                    // Question 3: Learning Methods (optional, multi-select)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("placement.learned_before".localized)
                                .font(LayRunaTheme.Typography.headline(15))
                                .foregroundColor(LayRunaTheme.Gold.textPrimary)
                            
                            Text("placement.optional".localized)
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(LayRunaTheme.Gold.textMuted)
                        }
                        
                        // Pills in a flow layout
                        FlowLayout(spacing: 10) {
                            ForEach(LearningMethod.allCases, id: \.self) { method in
                                LearningMethodPill(
                                    icon: method.icon,
                                    text: method.localizedText,
                                    isSelected: learningMethods.contains(method),
                                    onToggle: {
                                        if learningMethods.contains(method) {
                                            learningMethods.remove(method)
                                        } else {
                                            learningMethods.insert(method)
                                        }
                                    }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 50)
                    
                    Spacer(minLength: 100)
                }
                .padding(.bottom, 100)
            }
            
            // Continue button
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [LayRunaTheme.Gold.backgroundDeep.opacity(0), LayRunaTheme.Gold.backgroundDeep],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 40)
                
                Button(action: onContinue) {
                    HStack {
                        Text("placement.continue_to_assessment".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                        
                        Image(systemName: "arrow.right")
                            .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.bold)
                    }
                    .foregroundColor(canContinue ? LayRunaTheme.Gold.backgroundDeep : LayRunaTheme.Gold.textMuted)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .fill(canContinue ? LayRunaTheme.Gold.primary : LayRunaTheme.Gold.surface)
                    )
                }
                .disabled(!canContinue)
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
                .background(LayRunaTheme.Gold.backgroundDeep)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.5)) {
                animateIn = true
            }
        }
    }
}

// MARK: - Comfort Option Button

struct ComfortOptionButton: View {
    let icon: String
    let text: String
    let isSelected: Bool
    let onSelect: () -> Void
    
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(isSelected ? LayRunaTheme.Gold.backgroundDeep : LayRunaTheme.Gold.primary)
                    .frame(width: 24)
                
                Text(text)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(isSelected ? LayRunaTheme.Gold.backgroundDeep : LayRunaTheme.Gold.textPrimary)
                
                Spacer()
                
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(LayRunaTheme.Gold.backgroundDeep)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(isSelected ? LayRunaTheme.Gold.primary : LayRunaTheme.Gold.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .stroke(isSelected ? Color.clear : Color.white.opacity(0.05), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Learning Method Pill

struct LearningMethodPill: View {
    let icon: String
    let text: String
    let isSelected: Bool
    let onToggle: () -> Void
    
    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(LayRunaTheme.Typography.caption(12))
                
                Text(text)
                    .font(LayRunaTheme.Typography.caption(13))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .foregroundColor(isSelected ? LayRunaTheme.Gold.backgroundDeep : LayRunaTheme.Gold.textPrimary)
            .background(
                Capsule()
                    .fill(isSelected ? LayRunaTheme.Gold.primary : LayRunaTheme.Gold.surface)
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : Color.white.opacity(0.1), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Flow Layout for Pills

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)
        return result.size
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)
        
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x,
                                      y: bounds.minY + result.positions[index].y),
                         proposal: .unspecified)
        }
    }
    
    private func arrangeSubviews(proposal: ProposedViewSize, subviews: Subviews) -> (positions: [CGPoint], size: CGSize) {
        var positions: [CGPoint] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxWidth: CGFloat = 0
        
        let maxContainerWidth = proposal.width ?? .infinity
        
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            
            if currentX + size.width > maxContainerWidth && currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            
            positions.append(CGPoint(x: currentX, y: currentY))
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
            maxWidth = max(maxWidth, currentX - spacing)
        }
        
        return (positions, CGSize(width: maxWidth, height: currentY + lineHeight))
    }
}

// MARK: - Language Data Model (UPDATED FOR MULTILINGUAL)

/// Language model with both TTS code (BCP-47) and database code (ISO 639-1)
struct AppLanguage: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let ttsCode: String   // BCP-47 format for TTS/speech (e.g., "es-ES", "fr-FR")
    let dbCode: String    // ISO 639-1 format for database (e.g., "es", "fr")
    let flag: String
    
    // Backwards compatibility alias
    var code: String { ttsCode }
    
    // Hashable conformance using ttsCode as unique identifier
    func hash(into hasher: inout Hasher) {
        hasher.combine(ttsCode)
    }
    
    static func == (lhs: AppLanguage, rhs: AppLanguage) -> Bool {
        lhs.ttsCode == rhs.ttsCode
    }
}

enum AppLanguages {
    static let all: [AppLanguage] = [
        AppLanguage(name: "English (US)", ttsCode: "en-US", dbCode: "en", flag: "🇺🇸"),
        AppLanguage(name: "English (UK)", ttsCode: "en-GB", dbCode: "en", flag: "🇬🇧"),
        AppLanguage(name: "Spanish (Spain)", ttsCode: "es-ES", dbCode: "es", flag: "🇪🇸"),
        AppLanguage(name: "Spanish (Mexico)", ttsCode: "es-MX", dbCode: "es", flag: "🇲🇽"),
        AppLanguage(name: "French", ttsCode: "fr-FR", dbCode: "fr", flag: "🇫🇷"),
        AppLanguage(name: "German", ttsCode: "de-DE", dbCode: "de", flag: "🇩🇪"),
        AppLanguage(name: "Italian", ttsCode: "it-IT", dbCode: "it", flag: "🇮🇹"),
        AppLanguage(name: "Portuguese", ttsCode: "pt-PT", dbCode: "pt", flag: "🇵🇹"),
        AppLanguage(name: "Catalan", ttsCode: "ca-ES", dbCode: "ca", flag: "🏳️"),
        AppLanguage(name: "Japanese", ttsCode: "ja-JP", dbCode: "ja", flag: "🇯🇵"),
        AppLanguage(name: "Korean", ttsCode: "ko-KR", dbCode: "ko", flag: "🇰🇷"),
        AppLanguage(name: "Mandarin", ttsCode: "zh-CN", dbCode: "zh", flag: "🇨🇳"),
        AppLanguage(name: "Russian", ttsCode: "ru-RU", dbCode: "ru", flag: "🇷🇺"),
        AppLanguage(name: "Arabic", ttsCode: "ar-SA", dbCode: "ar", flag: "🇸🇦"),
        AppLanguage(name: "Dutch", ttsCode: "nl-NL", dbCode: "nl", flag: "🇳🇱"),
        AppLanguage(name: "Hindi", ttsCode: "hi-IN", dbCode: "hi", flag: "🇮🇳"),
    ]
    
    /// Base languages for "which language do you want to learn?" — one per language, then user picks region if multiple.
    static var targetBases: [(name: String, dbCode: String)] {
        var seen = Set<String>()
        var result: [(name: String, dbCode: String)] = []
        for lang in all {
            guard !seen.contains(lang.dbCode) else { continue }
            seen.insert(lang.dbCode)
            let baseName = LayRunaLanguage.baseName(for: lang.ttsCode)
            result.append((name: baseName, dbCode: lang.dbCode))
        }
        return result
    }
    
    /// Region variants for a base (e.g. Spain, Mexico for "es"). Used after user picks "Spanish".
    static func regions(forBase dbCode: String) -> [AppLanguage] {
        all.filter { $0.dbCode == dbCode }
    }
    
    /// Whether to show the "Which region?" step after language choice.
    static func hasMultipleRegions(base dbCode: String) -> Bool {
        regions(forBase: dbCode).count > 1
    }
    
    /// Get language by database code (returns first match, e.g. en-US for "en").
    static func byDbCode(_ code: String) -> AppLanguage? {
        all.first { $0.dbCode == code }
    }
    
    /// Get language by TTS code
    static func byTtsCode(_ code: String) -> AppLanguage? {
        all.first { $0.ttsCode == code }
    }
}

// MARK: - Preview

#Preview("Onboarding Flow") {
    LayRunaOnboardingContainer(didCompletePlacement: .constant(false))
}

#Preview("Splash") {
    ZStack {
        AmbientBackgroundView(theme: .gold)
        SplashScreen(onComplete: {})
    }
}

#Preview("Welcome") {
    ZStack {
        AmbientBackgroundView(theme: .gold)
        WelcomeScreen(onGetStarted: {})
    }
}

#Preview("Language Selection") {
    ZStack {
        AmbientBackgroundView(theme: .gold)
        LanguageSelectionScreen(
            step: 1,
            title: "onboarding.initialize_profile".localized,
            subtitle: "onboarding.which_language_fluent".localized,
            selectedLanguage: .constant(AppLanguages.all.first),
            excludeLanguage: nil,
            onContinue: {},
            onBack: {}
        )
    }
}

#Preview("Pre-Assessment") {
    ZStack {
        AmbientBackgroundView(theme: .gold)
        PreAssessmentScreen(
            targetLanguage: "Spanish",
            onStartAssessment: {},
            onSkipAsBeginner: {}
        )
    }
}
