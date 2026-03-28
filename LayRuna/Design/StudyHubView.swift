// StudyHubView.swift
// LayRuna - Study Hub
// Central hub for review, games, tips, and progress insights
// FIXED: "Words to Review" now loads ACTUAL struggling words and launches practice deck
// LOCALIZED: All user-facing strings now use .localized

import SwiftUI

struct StudyHubView: View {
    @State private var practiceLayer: Layer?
    @ObservedObject private var drillWordStore = DrillWordStore.shared
    @ObservedObject private var minimalPairService = MinimalPairService.shared
    
    /// All words the user marked hard (Again) — single source of truth from DrillWordStore so all cards show up.
    private var strugglingWords: [LayerFlashcard] {
        drillWordStore.pairs.map { pair in
            LayerFlashcard(
                id: UUID(uuidString: pair.id) ?? UUID(),
                baseText: pair.front,
                targetText: pair.back,
                sortOrder: 0
            )
        }
    }
    
    // 🔧 FIX: Consolidate all presentations into enums to avoid
    // "Attempt to present while a presentation is in progress" errors.
    // SwiftUI can only present ONE sheet and ONE fullScreenCover at a time per view.
    @State private var activeSheet: StudyHubSheet?
    @State private var activeFullScreen: StudyHubFullScreen?
    /// Present Custom Phrases study only after the sheet is fully dismissed (avoids white fullScreenCover).
    @State private var pendingCustomPhrasesStudy = false
    
    enum StudyHubSheet: Identifiable {
        case tips
        case customPhrase
        case aiDeck
        case minimalPairDrills
        
        var id: String { String(describing: self) }
    }
    
    enum StudyHubFullScreen: Identifiable {
        case quickReview
        case practiceSession
        case game(StudyGame)
        
        var id: String { String(describing: self) }
    }
    
    var body: some View {
        ZStack {
            AmbientBackgroundView(theme: .purple)
            
            ScrollView {
                VStack(spacing: LayRunaTheme.Spacing.lg) {
                    // Header
                    headerSection
                    
                    // Quick Stats
                    quickStatsSection
                    
                    // Goal Station
                    GoalStationView()
                    
                    // Drills for you: minimal pairs + words to review (Practice these words)
                    minimalPairDrillsSection
                    
                    // Study Games
                    gamesSection
                    
                    // Create My Own Deck
                    createDeckSection
                    
                    // Tips & Resources
                    tipsSection
                    
                    // Bottom spacing
                    Spacer().frame(height: 100)
                }
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                .padding(.top, LayRunaTheme.Spacing.lg)
            }
        }
        .onAppear {
            // Drill list comes from drillWordStore.pairs (observed) so all hard cards show
        }
        .onChange(of: activeSheet) { _, newValue in
            if newValue == nil && pendingCustomPhrasesStudy {
                pendingCustomPhrasesStudy = false
                let cards = CustomPhraseStore.shared.asLayerFlashcards()
                guard !cards.isEmpty else { return }
                let layer = Layer(
                    code: "custom",
                    name: "decks.custom_phrases".localized,
                    description: "study_hub.custom_phrases_subtitle".localized,
                    cards: cards,
                    sortOrder: 9999
                )
                practiceLayer = layer
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    activeFullScreen = .practiceSession
                }
            }
        }
        // 🔧 FIX: Single .sheet and single .fullScreenCover using item-based enums
        // Previously had 6 stacked modifiers causing "Attempt to present while a presentation is in progress"
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .tips:
                AIStudyTipsView()
            case .customPhrase:
                CustomPhraseSheet(onStudyTapped: {
                    guard CustomPhraseStore.shared.hasPhrases else { return }
                    pendingCustomPhrasesStudy = true
                    activeSheet = nil
                })
            case .aiDeck:
                AIDeckGeneratorSheet()
            case .minimalPairDrills:
                MinimalPairDrillView()
            }
        }
        .fullScreenCover(item: $activeFullScreen) { screen in
            switch screen {
            case .quickReview:
                if !strugglingWords.isEmpty {
                    QuickReviewView(words: strugglingWords) {
                        activeFullScreen = nil
                    }
                }
            case .practiceSession:
                if let layer = practiceLayer {
                    LayerStudyView(layer: layer, isPracticeMode: true) {
                        activeFullScreen = nil
                        practiceLayer = nil
                    }
                } else {
                    customPhrasesFallbackView
                }
            case .game(let game):
                StudyGameView(game: game) {
                    activeFullScreen = nil
                }
            }
        }
    }
    
    private var customPhrasesFallbackView: some View {
        ZStack {
            LayRunaTheme.Purple.backgroundDeep.ignoresSafeArea()
            VStack(spacing: LayRunaTheme.Spacing.lg) {
                Text("custom_phrases.load_error".localized)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                Button(action: {
                    activeFullScreen = nil
                    practiceLayer = nil
                }) {
                    Text("common.done".localized)
                        .font(LayRunaTheme.Typography.body(15))
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(LayRunaTheme.Purple.primary))
                }
                .padding(.horizontal, 40)
            }
        }
    }
    
    // MARK: - Header
    
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text("study_hub.title".localized)
                .font(LayRunaTheme.Typography.display(28))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text("study_hub.subtitle".localized)
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    // MARK: - Quick Stats
    
    private var quickStatsSection: some View {
        HStack(spacing: LayRunaTheme.Spacing.md) {
            StudyStatCard(
                icon: "flame.fill",
                value: "\(currentStreak)",
                label: "profile.day_streak".localized,
                color: LayRunaTheme.Gold.primary
            )
            
            StudyStatCard(
                icon: "star.fill",
                value: "\(masteredCount)",
                label: "study_hub.mastered".localized,
                color: .yellow
            )
            
            StudyStatCard(
                icon: "arrow.counterclockwise",
                value: "\(strugglingWords.count)",
                label: "study_hub.to_review".localized,
                color: .red
            )
        }
    }
    
    // MARK: - Start Practice Session (used by Drills section)
    
    private func startPracticeSession(with specificWords: [LayerFlashcard]? = nil) {
        let wordsToUse = specificWords ?? strugglingWords
        guard !wordsToUse.isEmpty else { return }
        
        // Create a practice Layer from the struggling words
        practiceLayer = Layer(
            code: "practice",
            name: "study_hub.words_to_review".localized,
            description: "study_hub.practice_session_desc".localized,
            cards: wordsToUse,
            sortOrder: 9999
        )
        
        activeFullScreen = .practiceSession
    }
    
    // MARK: - Games Section
    
    private var minimalPairDrillsSection: some View {
        Group {
            if !minimalPairService.drills.isEmpty || !strugglingWords.isEmpty {
                VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
                    HStack {
                        Image(systemName: "waveform.circle.fill")
                            .foregroundColor(LayRunaTheme.Gold.primary)
                        Text("drills.title".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    }
                    // Words to review (from DrillWordStore — user marked Again/Hard) → "Practice these words"
                    if !strugglingWords.isEmpty {
                        Button {
                            startPracticeSession()
                        } label: {
                            HStack {
                                Text("study_hub.words_to_review".localized(with: ["count": "\(strugglingWords.count)"]))
                                    .font(LayRunaTheme.Typography.body(14))
                                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                            }
                            .padding(LayRunaTheme.Spacing.md)
                            .background(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                    .fill(LayRunaTheme.Purple.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                            .stroke(LayRunaTheme.Gold.primary.opacity(0.4), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    // Minimal pair drills (from study errors) → "Practice these words"
                    if !minimalPairService.drills.isEmpty {
                        Button {
                            activeSheet = .minimalPairDrills
                        } label: {
                            HStack {
                                Text("drills.open".localized)
                                    .font(LayRunaTheme.Typography.body(14))
                                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                Spacer()
                                Text("\(minimalPairService.drills.count)")
                                    .font(.caption.bold())
                                    .foregroundColor(LayRunaTheme.Gold.primary)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                            }
                            .padding(LayRunaTheme.Spacing.md)
                            .background(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                    .fill(LayRunaTheme.Purple.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                            .stroke(LayRunaTheme.Gold.primary.opacity(0.4), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
    
    private var gamesSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            HStack {
                Image(systemName: "gamecontroller.fill")
                    .foregroundColor(LayRunaTheme.Purple.primary)
                Text("study_hub.study_games".localized)
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }
            
            LazyVGrid(columns: [
                GridItem(.flexible()),
                GridItem(.flexible())
            ], spacing: LayRunaTheme.Spacing.md) {
                GameCard(
                    game: .flashMatch,
                    icon: "rectangle.on.rectangle.angled",
                    title: "games.flash_match".localized,
                    description: "games.flash_match_desc".localized,
                    color: .blue
                ) {
                    activeFullScreen = .game(.flashMatch)
                }
                
                GameCard(
                    game: .speedRound,
                    icon: "bolt.fill",
                    title: "games.speed_round".localized,
                    description: "games.speed_round_desc".localized,
                    color: LayRunaTheme.Gold.primary
                ) {
                    activeFullScreen = .game(.speedRound)
                }
                
                GameCard(
                    game: .listening,
                    icon: "ear.fill",
                    title: "games.listening".localized,
                    description: "games.listening_desc".localized,
                    color: .green
                ) {
                    activeFullScreen = .game(.listening)
                }
                
                GameCard(
                    game: .scenario,
                    icon: "bubble.left.and.bubble.right.fill",
                    title: "games.scenario".localized,
                    description: "games.scenario_desc".localized,
                    color: LayRunaTheme.Purple.primary
                ) {
                    activeFullScreen = .game(.scenario)
                }
                
                GameCard(
                    game: .storytelling,
                    icon: "book.closed.fill",
                    title: "games.storytelling".localized,
                    description: "games.storytelling_subtitle".localized,
                    color: .indigo
                ) {
                    activeFullScreen = .game(.storytelling)
                }
                
                GameCard(
                    game: .alphabet,
                    icon: "character.bubble.fill",
                    title: "games.alphabet".localized,
                    description: "games.alphabet_subtitle".localized,
                    color: .teal
                ) {
                    activeFullScreen = .game(.alphabet)
                }
                
                GameCard(
                    game: .numbers,
                    icon: "number.circle.fill",
                    title: "games.numbers".localized,
                    description: "games.numbers_subtitle".localized,
                    color: .orange
                ) {
                    activeFullScreen = .game(.numbers)
                }
            }
        }
        .padding(LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Purple.surface)
        )
    }
    
    // MARK: - Create Deck Section
    
    private var createDeckSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            HStack {
                Image(systemName: "plus.rectangle.on.folder.fill")
                    .foregroundColor(LayRunaTheme.Purple.primaryLight)
                Text("study_hub.create_own_deck".localized)
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }
            
            VStack(spacing: LayRunaTheme.Spacing.sm) {
                // Custom Phrases
                CreateDeckOptionCard(
                    icon: "pencil.line",
                    title: "study_hub.add_custom_phrases".localized,
                    subtitle: "study_hub.custom_phrases_subtitle".localized,
                    color: .blue
                ) {
                    activeSheet = .customPhrase
                }
                
                // AI Generated Deck
                CreateDeckOptionCard(
                    icon: "sparkles",
                    title: "study_hub.generate_ai_deck".localized,
                    subtitle: "study_hub.ai_deck_subtitle".localized,
                    color: LayRunaTheme.Purple.primary
                ) {
                    activeSheet = .aiDeck
                }
            }
        }
        .padding(LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Purple.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .stroke(LayRunaTheme.Purple.primary.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Tips Section
    
    private var tipsSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            HStack {
                Image(systemName: "lightbulb.fill")
                    .foregroundColor(.yellow)
                Text("study_hub.tips_resources".localized)
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }
            
            VStack(spacing: LayRunaTheme.Spacing.sm) {
                TipCard(
                    icon: "clock.fill",
                    title: "tips.best_time".localized,
                    subtitle: "tips.best_time_desc".localized,
                    color: .blue
                )
                
                TipCard(
                    icon: "repeat",
                    title: "tips.spaced_repetition".localized,
                    subtitle: "tips.spaced_repetition_desc".localized,
                    color: .green
                )
                
                TipCard(
                    icon: "mic.fill",
                    title: "tips.speak_out_loud".localized,
                    subtitle: "tips.speak_out_loud_desc".localized,
                    color: LayRunaTheme.Gold.primary
                )
                
                Button(action: { activeSheet = .tips }) {
                    HStack {
                        Text("tips.view_all".localized)
                            .font(LayRunaTheme.Typography.body(14))
                            .fontWeight(.semibold)
                        Image(systemName: "arrow.right")
                    }
                    .foregroundColor(LayRunaTheme.Purple.primary)
                    .frame(maxWidth: .infinity)
                    .padding(LayRunaTheme.Spacing.md)
                    .background(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .fill(LayRunaTheme.Purple.primary.opacity(0.1))
                    )
                }
            }
        }
        .padding(LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Purple.surface)
        )
    }
    
    // MARK: - Computed Stats
    
    private var currentStreak: Int {
        UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
    }
    
    private var masteredCount: Int {
        var count = 0
        for layer in LayerMethodCurriculum.allLayersSorted {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            if progress >= 0.9 {
                count += layer.cardCount
            }
        }
        return count
    }
}

// MARK: - Supporting Components

struct StudyStatCard: View {
    let icon: String
    let value: String
    let label: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.title(24))
                .foregroundColor(color)
            
            Text(value)
                .font(LayRunaTheme.Typography.display(20))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text(label)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                .fill(LayRunaTheme.Purple.surface)
        )
    }
}

struct StrugglingWordCard: View {
    let word: LayerFlashcard
    let onTap: () -> Void
    var onClear: (() -> Void)? = nil
    
    var body: some View {
        HStack(spacing: 8) {
            Button(action: onTap) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(word.baseText)
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        Text(word.targetText)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.right.circle.fill")
                        .foregroundColor(LayRunaTheme.Purple.primary)
                }
            }
            .buttonStyle(.plain)
            
            if let onClear = onClear {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(LayRunaTheme.Typography.title(22))
                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                        .accessibilityLabel("study_hub.clear_from_drills".localized)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                .fill(LayRunaTheme.Purple.surface)
        )
    }
}

struct GameCard: View {
    let game: StudyGame
    let icon: String
    let title: String
    let description: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.2))
                        .frame(width: 48, height: 48)
                    
                    Image(systemName: icon)
                        .font(LayRunaTheme.Typography.title(20))
                        .foregroundColor(color)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(LayRunaTheme.Typography.headline(14))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    
                    Text(description)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(LayRunaTheme.Purple.surface)
            )
        }
        .buttonStyle(.plain)
    }
}

struct CreateDeckOptionCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.2))
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: icon)
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(color)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(LayRunaTheme.Typography.body(14))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    
                    Text(subtitle)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textMuted)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(LayRunaTheme.Purple.surface)
            )
        }
        .buttonStyle(.plain)
    }
}

struct TipCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.2))
                    .frame(width: 40, height: 40)
                
                Image(systemName: icon)
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(color)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                
                Text(subtitle)
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
            
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                .fill(LayRunaTheme.Purple.surface)
        )
    }
}

// MARK: - Game Types

enum StudyGame: String, Identifiable {
    case flashMatch
    case speedRound
    case listening
    case scenario
    case storytelling
    case alphabet
    case numbers
    
    var id: String { rawValue }
}

// MARK: - Placeholder Views

// MARK: - Quick Review View

struct QuickReviewView: View {
    let words: [LayerFlashcard]
    let onDismiss: () -> Void
    
    var body: some View {
        ZStack {
            LayRunaTheme.Purple.backgroundDeep.ignoresSafeArea()
            VStack {
                Text("quick_review.title".localized)
                    .font(.title)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                Text("quick_review.words_count".localized.replacingOccurrences(of: "{count}", with: "\(words.count)"))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                Button("common.close".localized) { onDismiss() }
                    .padding()
                    .foregroundColor(LayRunaTheme.Purple.primary)
            }
        }
    }
}

struct StudyGameView: View {
    let game: StudyGame
    let onDismiss: () -> Void
    
    var body: some View {
        NavigationStack {
            Group {
                switch game {
                case .flashMatch:
                    FlashMatchGameView()
                case .speedRound:
                    SpeedRoundGameView()
                case .listening:
                    ListeningGameView()
                case .scenario:
                    ScenarioGameView()
                case .storytelling:
                    StorytellingGameView()
                case .alphabet:
                    AlphabetGameView()
                case .numbers:
                    NumbersGameView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.gray)
                    }
                }
            }
        }
    }
}

struct CustomPhraseSheet: View {
    @Environment(\.dismiss) var dismiss
    var onStudyTapped: (() -> Void)?
    
    @StateObject private var store = CustomPhraseStore.shared
    @State private var phraseInput: String = ""
    @State private var isTranslating: Bool = false
    @State private var errorMessage: String?
    
    private var baseLanguageName: String {
        UserDefaults.standard.string(forKey: "baseLanguageName") ?? "English"
    }
    private var targetLanguageName: String {
        UserDefaults.standard.string(forKey: "targetLanguageName") ?? "Spanish"
    }
    
    var body: some View {
        NavigationView {
            ZStack {
                LayRunaTheme.Purple.backgroundDeep.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.lg) {
                        Text("custom_phrases.enter_phrase".localized)
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                        HStack(spacing: LayRunaTheme.Spacing.sm) {
                            TextField("custom_phrases.phrase_placeholder".localized, text: $phraseInput)
                                .textFieldStyle(.plain)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).fill(LayRunaTheme.Purple.surface))
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                .autocapitalization(.sentences)
                                .disabled(isTranslating)
                            Button(action: addPhrase) {
                                if isTranslating {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                        .frame(width: 44, height: 36)
                                } else {
                                    Text("custom_phrases.add".localized)
                                        .font(LayRunaTheme.Typography.caption(12))
                                        .fontWeight(.semibold)
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                }
                            }
                            .background(Capsule().fill(LayRunaTheme.Purple.primary))
                            .disabled(phraseInput.trimmingCharacters(in: .whitespaces).isEmpty || isTranslating)
                        }
                        if let err = errorMessage {
                            Text(err)
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(.red)
                        }
                        Text("custom_phrases.all_in_one_deck".localized)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.textMuted)
                        
                        if store.items.isEmpty {
                            Text("custom_phrases.no_phrases_yet".localized)
                                .font(LayRunaTheme.Typography.body(14))
                                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("custom_phrases.your_phrases".localized)
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .foregroundColor(LayRunaTheme.Purple.textMuted)
                                ForEach(store.items.prefix(20)) { item in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.front)
                                                .font(LayRunaTheme.Typography.body(13))
                                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                            Text(item.back)
                                                .font(LayRunaTheme.Typography.caption(12))
                                                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                        }
                                        Spacer()
                                        Button(action: { store.remove(id: item.id) }) {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(LayRunaTheme.Typography.title(20))
                                                .foregroundColor(LayRunaTheme.Purple.textMuted)
                                        }
                                    }
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.sm).fill(LayRunaTheme.Purple.surface))
                                }
                                if store.items.count > 20 {
                                    Text("custom_phrases.more_count".localized.replacingOccurrences(of: "{count}", with: "\(store.items.count - 20)"))
                                        .font(LayRunaTheme.Typography.caption(12))
                                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                                }
                            }
                        }
                        
                        if store.hasPhrases {
                            Button(action: {
                                onStudyTapped?()
                            }) {
                                HStack {
                                    Image(systemName: "book.fill")
                                    Text("custom_phrases.study_deck".localized)
                                }
                                .font(LayRunaTheme.Typography.body(14))
                                .fontWeight(.semibold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Capsule().fill(LayRunaTheme.Gold.primary))
                            }
                            .padding(.top, 8)
                        }
                    }
                    .padding(LayRunaTheme.Spacing.md)
                }
            }
            .navigationTitle("decks.custom_phrases".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("common.done".localized) { dismiss() }
                        .foregroundColor(LayRunaTheme.Purple.primary)
                }
            }
        }
    }
    
    private func addPhrase() {
        let text = phraseInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        errorMessage = nil
        isTranslating = true
        Task {
            do {
                let translation = try await LayRunaAIService.shared.translate(
                    text: text,
                    from: baseLanguageName,
                    to: targetLanguageName
                )
                await MainActor.run {
                    CustomPhraseStore.shared.add(front: text, back: translation)
                    phraseInput = ""
                    isTranslating = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    isTranslating = false
                }
            }
        }
    }
}

#Preview {
    StudyHubView()
}
