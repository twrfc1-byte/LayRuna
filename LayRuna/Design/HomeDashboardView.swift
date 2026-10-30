// HomeDashboardView.swift
// LayRuna - Premium Home Dashboard
// Purple theme with TODAY'S GOAL, stats, and continue learning
// UPDATED: GoalStation integration, Study Hub navigation
// 🔥 FIX: Now reads goal stats from LearningTracker.shared instead of wrong UserDefaults keys

// ✅ LOCALIZED: All user-facing strings now use .localized
// 📡 Navigation notifications defined in LayRunaTabBar.swift

import SwiftUI
import Combine
import Supabase

// MARK: - Daily Task Progress

struct DailyTaskProgress: Identifiable {
    let id = UUID()
    let task: DailyTask
    let progress: Int
    
    var progressPercentage: Double {
        guard task.target > 0 else { return 0 }
        return min(1.0, Double(progress) / Double(task.target))
    }
    
    var isComplete: Bool {
        progress >= task.target
    }
}

// MARK: - Home Dashboard View

struct HomeDashboardView: View {
    @StateObject private var viewModel = HomeDashboardViewModel()
    @ObservedObject private var learningProfile = LearningProfileService.shared
    @ObservedObject private var localization = LocalizationService.shared
    @ObservedObject private var tracker = LearningTracker.shared
    @AppStorage("streakReminders") private var streakReminders = true
    @State private var showAIDeckGenerator = false
    @State private var selectedLayer: Layer?
    @State private var isLoadingAIDeck = false
    @ObservedObject private var sessions = LearningSessionStore.shared
    /// "Pick up where you left off": an open Classroom lesson / Café scene.
    @State private var resumeLessonLayer: Layer?
    @State private var resumeCafeLayer: Layer?

    /// Open lessons / café scenes, newest first (at most 3).
    private var openSessions: [LearningSessionSummary] {
        let known = Set(LayerMethodCurriculum.allLayerCodes.map { $0.lowercased() })
        return sessions.summaries.values
            .filter { known.contains($0.layerCode) }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(3)
            .map { $0 }
    }
    
    private var showStreakReminder: Bool {
        streakReminders
            && tracker.todaysWordsStudied == 0
            && tracker.todaysGamesPlayed == 0
            && tracker.todaysCafeSessions == 0
            && tracker.todaysLessonsCompleted == 0
    }
    
    var body: some View {
        ZStack {
            // Background - PURPLE THEME
            AmbientBackgroundView(theme: .purple)
            
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: LayRunaTheme.Spacing.lg) {
                    // Streak reminder when no activity today
                    if showStreakReminder {
                        streakReminderBanner
                    }
                    
                    // Header with greeting
                    headerView

                    // Pick up where you left off (open lesson / café scene)
                    if !openSessions.isEmpty {
                        resumeSection
                    }
                    
                    // Stats triptych (Level, Streak, XP) at top
                    statsTriptych
                    
                    // TODAY'S GOAL CARD (replaces level progress)
                    todaysGoalCard
                    
                    // What's next (Learning Path recommendations)
                    learningPathSection
                    
                    // Fluency card (state-of-the-art tracking)
                    FluencyCardView(style: .full, theme: .purple)
                }
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                .padding(.bottom, 100)
            }
            
            // Loading overlay for AI deck loading
            if isLoadingAIDeck {
                LayRunaTheme.Purple.background.opacity(0.92)
                    .ignoresSafeArea()
                    .overlay(
                        VStack(spacing: LayRunaTheme.Spacing.md) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: LayRunaTheme.Purple.primary))
                                .scaleEffect(1.5)
                            Text("common.loading_deck".localized)
                                .font(LayRunaTheme.Typography.body(14))
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        }
                    )
            }
        }
        .onAppear {
            LearningProfileService.shared.refresh()
            Task {
                await viewModel.refresh()
            }
            Task { await sessions.refreshSummaries() }
        }
        .onChange(of: localization.currentLanguage) { _, _ in
            // Rebuild "What's next", next best action, and today's plan in the new language
            LearningProfileService.shared.refresh()
        }
        .refreshable {
            await viewModel.refresh()
        }
        .fullScreenCover(item: $selectedLayer) { layer in
            if LayerUnlockHelper.isDeckOpen(layer, placementLevelCode: UserDefaults.standard.string(forKey: "placementLevelCode") ?? "L0") {
                LayerStudyView(layer: layer) {
                    selectedLayer = nil
                    LearningProfileService.shared.refresh()
                    Task { await viewModel.refresh() }
                }
            } else {
                // Lesson → Deck → Café: the deck opens once this layer's lesson is complete.
                ClassroomLessonSheet(
                    layer: layer,
                    onContinue: {
                        selectedLayer = nil
                        LearningProfileService.shared.refresh()
                        Task { await viewModel.refresh() }
                    },
                    onPracticeVocabulary: {
                        selectedLayer = nil
                        NotificationCenter.default.post(name: .switchToDecksTab, object: nil)
                        NotificationCenter.default.post(
                            name: .openCurriculumLayerInDecks,
                            object: nil,
                            userInfo: ["layerCode": layer.code]
                        )
                    }
                )
            }
        }
        .fullScreenCover(isPresented: $viewModel.showCafe) {
            NavigationStack {
                LayRunaCafeView(deck: nil) {
                    viewModel.showCafe = false
                }
            }
        }
        .fullScreenCover(item: $resumeLessonLayer) { layer in
            ClassroomLessonSheet(
                layer: layer,
                onContinue: {
                    resumeLessonLayer = nil
                    LearningProfileService.shared.refresh()
                    Task { await viewModel.refresh() }
                },
                onPracticeVocabulary: {
                    resumeLessonLayer = nil
                    NotificationCenter.default.post(name: .switchToDecksTab, object: nil)
                    NotificationCenter.default.post(
                        name: .openCurriculumLayerInDecks,
                        object: nil,
                        userInfo: ["layerCode": layer.code]
                    )
                }
            )
        }
        .fullScreenCover(item: $resumeCafeLayer) { layer in
            NavigationStack {
                LayRunaCafeView(layer: layer, onClose: {
                    resumeCafeLayer = nil
                    LearningProfileService.shared.refresh()
                })
            }
        }
        .sheet(isPresented: $showAIDeckGenerator) {
            AIDeckGeneratorSheet()
        }
    }

    // MARK: - Pick up where you left off

    private var resumeSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text("resume.home_title".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(openSessions) { s in
                ResumeContinuePill(summary: s, action: { openResume(s) }, showsLayer: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func openResume(_ s: LearningSessionSummary) {
        let canonical = LayerMethodCurriculum.allLayerCodes.first { $0.lowercased() == s.layerCode } ?? s.layerCode
        let layer = LayerMethodCurriculum.layer(for: canonical)
        switch s.kind {
        case .cafe: resumeCafeLayer = layer
        case .lesson, .deck: resumeLessonLayer = layer
        }
    }
    
    // MARK: - Header
    
    private var headerView: some View {
        HStack(spacing: LayRunaTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.greeting)
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                
                Text(viewModel.userName)
                    .font(LayRunaTheme.Typography.title(22))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }
            
            Spacer()

            Button {
                NotificationCenter.default.post(name: .switchToProfileTab, object: nil)
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 44, height: 44)
                    Text(viewModel.userInitials)
                        .font(LayRunaTheme.Typography.headline(16))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                }
                .shadow(color: LayRunaTheme.Purple.primary.opacity(0.35), radius: 6, x: 0, y: 3)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, LayRunaTheme.Spacing.sm)
    }
    
    // MARK: - Today's Goal Card
    
    private var todaysGoalCard: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            // Header with pace
            HStack {
                Image(systemName: viewModel.currentPace.icon)
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(viewModel.currentPace.color)
                
                Text("home.todays_goal".localized.uppercased() + ": " + viewModel.currentPace.displayName.uppercased())
                    .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.bold)
                    .tracking(0.8)
                    .foregroundColor(viewModel.currentPace.color)
                
                Spacer()
            }
            
            // Daily tasks
            VStack(spacing: 12) {
                ForEach(viewModel.todayTasks) { taskProgress in
                    taskRowView(taskProgress: taskProgress)
                }
            }
            
            // CTA Button - Go to Study Hub
            // NOTE: The main tab bar (LayRunaTabBar or AppRootView) must listen for this notification!
            Button {
                print("🎓 Switching to Study tab via notification")
                // Navigate to Study tab
                NotificationCenter.default.post(name: Notification.Name.switchToStudyTab, object: nil)
            } label: {
                HStack {
                    Image(systemName: "graduationcap.fill")
                        .font(LayRunaTheme.Typography.headline(18))
                    Text("home.go_to_study_hub".localized)
                        .font(LayRunaTheme.Typography.headline(16))
                        .fontWeight(.bold)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(
                    LinearGradient(
                        colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .cornerRadius(LayRunaTheme.Radius.lg)
                .shadow(color: LayRunaTheme.Purple.primary.opacity(0.4), radius: 12)
            }
        }
        .padding(LayRunaTheme.Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl)
                .fill(
                    LinearGradient(
                        colors: [
                            LayRunaTheme.Purple.primary.opacity(0.2),
                            LayRunaTheme.Purple.primary.opacity(0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl)
                        .stroke(LayRunaTheme.Purple.primary.opacity(0.3), lineWidth: 1)
                )
        )
        .shadow(color: LayRunaTheme.Purple.primary.opacity(0.2), radius: 16, y: 8)
    }
    
    // MARK: - Task Row
    
    private func taskRowView(taskProgress: DailyTaskProgress) -> some View {
        HStack(spacing: 12) {
            // Icon
            ZStack {
                Circle()
                    .fill(taskProgress.task.type.color.opacity(0.2))
                    .frame(width: 40, height: 40)
                
                Image(systemName: taskProgress.task.type.icon)
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(taskProgress.task.type.color)
            }
            
            // Task info & progress
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(taskProgress.task.description)
                        .font(LayRunaTheme.Typography.body(14))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    
                    Spacer()
                    
                    Text("\(taskProgress.progress)/\(taskProgress.task.target)")
                        .font(LayRunaTheme.Typography.mono(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
                
                // Progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(LayRunaTheme.Purple.textMuted.opacity(0.2))
                        
                        RoundedRectangle(cornerRadius: 4)
                            .fill(taskProgress.isComplete ? LayRunaTheme.Purple.success : taskProgress.task.type.color)
                            .frame(width: geo.size.width * taskProgress.progressPercentage)
                    }
                }
                .frame(height: 6)
            }
            
            // Checkmark if complete
            if taskProgress.isComplete {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(LayRunaTheme.Purple.success)
                    .font(LayRunaTheme.Typography.title(20))
            }
        }
    }
    
    // MARK: - Stats Triptych
    
    private var statsTriptych: some View {
        HStack(spacing: LayRunaTheme.Spacing.md) {
            statCard(
                icon: "bolt.fill",
                value: "Lv \(viewModel.currentLevel)",
                label: "home.level".localized,
                color: LayRunaTheme.Gold.primary
            )
            
            statCard(
                icon: "flame.fill",
                value: "\(viewModel.streakDays)",
                label: "home.streak".localized,
                color: .orange
            )
            
            statCard(
                icon: "star.fill",
                value: viewModel.formattedTotalXP,
                label: "home.xp".localized,
                color: .yellow
            )
        }
    }
    
    private func statCard(icon: String, value: String, label: String, color: Color) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.2))
                    .frame(width: 48, height: 48)
                
                Image(systemName: icon)
                    .font(LayRunaTheme.Typography.title(20))
                    .foregroundColor(color)
            }
            
            Text(value)
                .font(LayRunaTheme.Typography.title(18))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text(label)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Purple.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .stroke(LayRunaTheme.Purple.textMuted.opacity(0.15), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Learning Path (What's Next)
    
    private var learningPathSection: some View {
        Group {
            if !learningProfile.recommendedNextActivities.isEmpty {
                VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
                    Text("home.whats_next".localized)
                        .font(LayRunaTheme.Typography.headline(16))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    
                    ForEach(learningProfile.recommendedNextActivities) { activity in
                        Button {
                            handleRecommendedActivity(activity)
                        } label: {
                            HStack(spacing: LayRunaTheme.Spacing.md) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                        .fill(LayRunaTheme.Purple.primary.opacity(0.2))
                                        .frame(width: 44, height: 44)
                                    Image(systemName: activity.iconName)
                                        .font(LayRunaTheme.Typography.headline(18))
                                        .foregroundColor(LayRunaTheme.Purple.primary)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(activity.title)
                                        .font(LayRunaTheme.Typography.body(14))
                                        .fontWeight(.medium)
                                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                    Text(activity.subtitle)
                                        .font(LayRunaTheme.Typography.caption(12))
                                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                    Text(activity.reason)
                                        .font(LayRunaTheme.Typography.caption(12))
                                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .foregroundColor(LayRunaTheme.Purple.textMuted)
                            }
                            .padding(LayRunaTheme.Spacing.sm)
                            .background(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                    .fill(LayRunaTheme.Purple.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                            .stroke(LayRunaTheme.Purple.textMuted.opacity(0.15), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(activity.title)
                        .accessibilityHint("home.recommendation_hint".localized)
                        .accessibilityValue(activity.subtitle + ". " + activity.reason)
                    }
                }
            }
        }
    }
    
    private var streakReminderBanner: some View {
        HStack(spacing: LayRunaTheme.Spacing.sm) {
            Image(systemName: "flame.fill")
                .foregroundColor(LayRunaTheme.Gold.primary)
            Text("home.no_practice_today".localized)
                .font(LayRunaTheme.Typography.body(14))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            Spacer()
        }
        .padding(LayRunaTheme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                .fill(LayRunaTheme.Gold.primary.opacity(0.2))
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                        .stroke(LayRunaTheme.Gold.primary.opacity(0.5), lineWidth: 1)
                )
        )
        .accessibilityLabel("home.no_practice_today".localized)
        .accessibilityHint("home.streak_reminder_hint".localized)
    }
    
    private func handleRecommendedActivity(_ activity: RecommendedActivity) {
        switch activity {
        case .studyLayer(let layerCode, _, _, _):
            openLayer(byCode: layerCode)
        case .playGame(_, _, _):
            NotificationCenter.default.post(name: .switchToStudyTab, object: nil)
        case .cafeSession(_, _, _):
            viewModel.showCafe = true
        }
    }
    
    private func openLayer(byCode layerCode: String) {
        isLoadingAIDeck = true
        Task { @MainActor in
            do {
                let cards = try await fetchCardsForLayer(layerCode: layerCode)
                guard !cards.isEmpty else {
                    isLoadingAIDeck = false
                    NotificationCenter.default.post(name: .switchToDecksTab, object: nil)
                    return
                }
                let layerName = LayerMethodCurriculum.localizedLayerName(for: layerCode)
                let layerFlashcards = cards.map { card in
                    LayerFlashcard(id: card.id, baseText: card.front, targetText: card.back)
                }
                let layer = Layer(
                    id: UUID(),
                    code: layerCode,
                    name: layerName,
                    description: "",
                    groupId: "",
                    prerequisiteCode: nil,
                    flashcards: layerFlashcards,
                    sortOrder: 0
                )
                isLoadingAIDeck = false
                LearningProfileService.shared.refresh()
                selectedLayer = layer
            } catch {
                isLoadingAIDeck = false
                NotificationCenter.default.post(name: .switchToDecksTab, object: nil)
            }
        }
    }
    
    private func fetchCardsForLayer(layerCode: String) async throws -> [HomeCardData] {
        let baseLanguageCode = String((UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "en-US").prefix(2))
        let targetLanguageCode = String((UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES").prefix(2))
        let cards = try await DeckRepository.shared.fetchCardsForLayer(
            layerCode: layerCode,
            targetLanguageCode: targetLanguageCode,
            baseLanguageCode: baseLanguageCode
        )
        return cards.map { HomeCardData(id: $0.id, front: $0.front, back: $0.back) }
    }
}

// MARK: - ViewModel

@MainActor
class HomeDashboardViewModel: ObservableObject {
    
    // User info (fallback localized in loadUserData)
    @Published var userName: String = "Learner"
    @Published var userInitials: String = "VX"
    
    // Level & XP
    @Published var currentLevel: Int = 1
    @Published var levelTitle: String = "Beginner"
    @Published var levelProgress: Double = 0.0
    @Published var currentXP: Int = 0
    @Published var xpToNextLevel: Int = 100
    
    // Stats
    @Published var streakDays: Int = 0
    @Published var totalXP: Int = 0
    @Published var fluencyScore: Int = 0
    
    // Goal Station
    @Published var currentPace: LearningPace = .casual
    @Published var todayTasks: [DailyTaskProgress] = []
    
    // Decks
    @Published var currentDeck: HomeDeckInfo?
    @Published var allDecks: [Deck] = []
    @Published var currentLayerCode: String?
    
    // Tutor Tips
    @Published var tutorTips: [TutorTip] = []
    
    // Navigation
    @Published var showProfile: Bool = false
    @Published var showCafe: Bool = false
    
    // Services
    private let deckService = DeckService.shared
    private let userSession = UserSession.shared
    
    var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "home.greeting_morning".localized
        case 12..<17: return "home.greeting_afternoon".localized
        case 17..<21: return "home.greeting_evening".localized
        default: return "home.greeting_night".localized
        }
    }
    
    var formattedTotalXP: String {
        if totalXP >= 1000 {
            return String(format: "%.1fK", Double(totalXP) / 1000.0)
        }
        return "\(totalXP)"
    }
    
    init() {
        loadUserData()
        loadGoalStationData()
        loadTutorTips()
        Task {
            await loadDecks()
        }
    }
    
    func loadUserData() {
        let defaults = UserDefaults.standard
        
        let dn = UserSession.shared.displayName.trimmingCharacters(in: .whitespaces)
        userName = (dn.isEmpty || dn == "Learner") ? "home.learner".localized : dn
        userInitials = UserSession.shared.userInitials
        
        totalXP = defaults.integer(forKey: "LayRuna_total_xp")
        
        // ✅ FIX: Calculate level based on layers completed, not XP
        let allLayers = LayerMethodCurriculum.allLayersSorted
        var completedLayers = 0
        for layer in allLayers {
            let progress = defaults.double(forKey: "layer_progress_\(layer.code)")
            if progress >= 0.9 {
                completedLayers += 1
            }
        }
        currentLevel = max(1, completedLayers)  // Level = layers completed (minimum 1)
        levelTitle = levelTitleForLevel(currentLevel)
        
        let xpForCurrentLevel = xpRequiredForLevel(currentLevel)
        let xpForNextLevel = xpRequiredForLevel(currentLevel + 1)
        let xpIntoLevel = totalXP - xpForCurrentLevel
        let xpNeededForLevel = max(1, xpForNextLevel - xpForCurrentLevel)
        levelProgress = min(1.0, Double(xpIntoLevel) / Double(xpNeededForLevel))
        xpToNextLevel = xpForNextLevel - totalXP
        currentXP = totalXP
        
        streakDays = defaults.integer(forKey: "LayRuna_streak_days")
        
        fluencyScore = FluencyService.shared.currentScore
    }
    
    // 🔥 FIX: Now reads from LearningTracker.shared instead of wrong UserDefaults keys
    func loadGoalStationData() {
        let defaults = UserDefaults.standard
        
        // Load current pace
        // Same key GoalStationView writes (was "LayRuna_learning_pace", which nothing wrote).
        let paceRaw = defaults.string(forKey: "goal_station_pace") ?? defaults.string(forKey: "LayRuna_learning_pace") ?? "explorer"
        currentPace = LearningPace(rawValue: paceRaw) ?? .casual
        
        // 🔥 FIX: Read from LearningTracker singleton (the source of truth)
        let tracker = LearningTracker.shared
        let wordsStudied = tracker.todaysWordsStudied
        let gamesPlayed = tracker.todaysGamesPlayed
        let cafeSessions = tracker.todaysCafeSessions
        let lessonsCompleted = tracker.todaysLessonsCompleted
        
        print("📊 Loading goal stats from LearningTracker:")
        print("   Words: \(wordsStudied), Games: \(gamesPlayed), Café: \(cafeSessions), Lessons: \(lessonsCompleted)")
        
        // Build task progress
        var tasks: [DailyTaskProgress] = []
        for task in currentPace.dailyTasks {
            let progress: Int
            switch task.type {
            case .vocabulary:
                progress = wordsStudied
            case .lesson:
                progress = lessonsCompleted
            case .game:
                progress = gamesPlayed
            case .cafe:
                progress = cafeSessions
            }
            tasks.append(DailyTaskProgress(task: task, progress: progress))
        }
        todayTasks = tasks
        
        print("✅ Goal tasks loaded: \(tasks.count) tasks")
    }
    
    private func todayDateKey() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
    
    func loadTutorTips() {
        var tips: [TutorTip] = []
        
        if streakDays == 0 {
            tips.append(TutorTip(
                icon: "flame.fill",
                title: "home.start_your_streak".localized,
                subtitle: "home.complete_a_lesson_today_to_begin_your_learning_str".localized,
                color: .orange
            ))
        } else if streakDays >= 7 {
            tips.append(TutorTip(
                icon: "star.fill",
                title: "home.amazing_streak".localized,
                subtitle: "home.streak_days_straight".localized(with: ["days": "\(streakDays)"]),
                color: .yellow
            ))
        }
        
        if currentLevel < 5 {
            tips.append(TutorTip(
                icon: "lightbulb.fill",
                title: "home.pro_tip".localized,
                subtitle: "home.focus_on_pronunciation_speaking_out_loud_helps_you".localized,
                color: .cyan
            ))
        }
        
        tips.append(TutorTip(
            icon: "cup.and.saucer.fill",
            title: "home.practice_makes_perfect".localized,
            subtitle: "home.try_the_LayRuna_café_for_real_conversation_practice".localized,
            color: .green
        ))
        
        tutorTips = Array(tips.prefix(3))
    }
    
    func addXP(_ amount: Int) {
        totalXP += amount
        UserDefaults.standard.set(totalXP, forKey: "LayRuna_total_xp")
        UserDefaults.standard.set(Date(), forKey: "LayRuna_last_activity")
        
        let defaults = UserDefaults.standard
        let lastDate = defaults.object(forKey: "LayRuna_last_streak_date") as? Date ?? Date.distantPast
        if !Calendar.current.isDate(lastDate, inSameDayAs: Date()) {
            streakDays += 1
            defaults.set(streakDays, forKey: "LayRuna_streak_days")
            defaults.set(Date(), forKey: "LayRuna_last_streak_date")
        }
        
        // ✅ FIX: Recalculate level based on layers completed, not XP
        let allLayers = LayerMethodCurriculum.allLayersSorted
        var completedLayers = 0
        for layer in allLayers {
            let progress = defaults.double(forKey: "layer_progress_\(layer.code)")
            if progress >= 0.9 {
                completedLayers += 1
            }
        }
        let newLevel = max(1, completedLayers)
        if newLevel > currentLevel {
            currentLevel = newLevel
            levelTitle = levelTitleForLevel(currentLevel)
        }
        
        let xpForCurrentLevel = xpRequiredForLevel(currentLevel)
        let xpForNextLevel = xpRequiredForLevel(currentLevel + 1)
        let xpIntoLevel = totalXP - xpForCurrentLevel
        let xpNeededForLevel = max(1, xpForNextLevel - xpForCurrentLevel)
        levelProgress = min(1.0, Double(xpIntoLevel) / Double(xpNeededForLevel))
        xpToNextLevel = xpForNextLevel - totalXP
        currentXP = totalXP
    }
    
    private func calculateLevel(from xp: Int) -> Int {
        var level = 1
        var xpRequired = 0
        while xpRequired <= xp {
            xpRequired += 100 + (level * 50)
            if xpRequired <= xp {
                level += 1
            }
        }
        return level
    }
    
    private func xpRequiredForLevel(_ level: Int) -> Int {
        var total = 0
        for l in 1..<level {
            total += 100 + (l * 50)
        }
        return total
    }
    
    private func levelTitleForLevel(_ level: Int) -> String {
        switch level {
        case 1...5: return "home.level_beginner".localized
        case 6...10: return "home.level_elementary".localized
        case 11...20: return "home.level_intermediate".localized
        case 21...35: return "home.level_advanced".localized
        case 36...50: return "home.level_fluent".localized
        default: return "home.level_master".localized
        }
    }
    
    func loadDecks() async {
        loadLayerMethodProgress()
        
        do {
            let fetchedDecks = try await deckService.getDecksWithProgress(userId: userSession.userIdForServices)
            allDecks = fetchedDecks
        } catch {
            print("Failed to load Supabase decks: \(error)")
        }
    }
    
    private func loadLayerMethodProgress() {
        let allLayers = LayerMethodCurriculum.allLayersSorted
        
        var bestInProgressLayer: Layer?
        var bestProgress: Double = 0
        
        for layer in allLayers {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            let cardIndex = UserDefaults.standard.integer(forKey: "layer_cardIndex_\(layer.code)")
            
            if progress > 0 && progress < 0.9 {
                if progress > bestProgress {
                    bestProgress = progress
                    bestInProgressLayer = layer
                }
            }
            else if cardIndex > 0 && progress < 0.9 {
                bestInProgressLayer = layer
                bestProgress = Double(cardIndex) / Double(layer.cardCount)
            }
        }
        
        if let layer = bestInProgressLayer {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            let completedCards = Int(progress * Double(layer.cardCount))
            
            currentLayerCode = layer.code
            let layerTitle = "layer.title_format".localized(with: ["code": layer.code.uppercased(), "name": LayerMethodCurriculum.localizedLayerName(for: layer.code)])
            currentDeck = HomeDeckInfo(
                id: UUID(),
                title: layerTitle,
                totalCards: layer.cardCount,
                completedCards: completedCards,
                icon: "book.fill",
                accentColor: LayRunaTheme.Gold.primary,
                isLayerMethod: true,
                layerCode: layer.code
            )
            return
        }
        
        let placementLevel = UserDefaults.standard.string(forKey: "placementLevelCode") ?? "L0"
        
        for layer in allLayers {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            
            if progress >= 0.9 {
                continue
            }
            
            if isLayerUnlocked(layer.code, placementLevel: placementLevel) {
                currentLayerCode = layer.code
                let layerTitle = "layer.title_format".localized(with: ["code": layer.code.uppercased(), "name": LayerMethodCurriculum.localizedLayerName(for: layer.code)])
                currentDeck = HomeDeckInfo(
                id: UUID(),
                title: layerTitle,
                    totalCards: layer.cardCount,
                    completedCards: 0,
                    icon: "book.fill",
                    accentColor: LayRunaTheme.Gold.primary,
                    isLayerMethod: true,
                    layerCode: layer.code
                )
                return
            }
        }
    }
    
    private func isLayerUnlocked(_ layerCode: String, placementLevel: String) -> Bool {
        if layerCode.lowercased() == "1a" {
            return true
        }

        // Already studied to 90%+ → always unlocked (can't be locked out of completed content).
        let ownProgress = max(
            UserDefaults.standard.double(forKey: "layer_progress_\(layerCode)"),
            UserDefaults.standard.double(forKey: "layer_progress_\(layerCode.lowercased())")
        )
        if ownProgress >= 0.9 { return true }

        let maxUnlocked = maxLayerFromPlacement(placementLevel)
        let allLayerOrder = ["1a", "1b", "1c", "2a", "2b", "2c", "3a", "3b", "3c", "3d", "3e", "3f", "3g", "3h", "4a", "4b", "4c"]
        
        if let layerIndex = allLayerOrder.firstIndex(of: layerCode.lowercased()),
           let maxIndex = allLayerOrder.firstIndex(of: maxUnlocked.lowercased()) {
            if layerIndex <= maxIndex {
                return true
            }
        }
        
        if let layerIndex = allLayerOrder.firstIndex(of: layerCode.lowercased()), layerIndex > 0 {
            let previousCode = allLayerOrder[layerIndex - 1]
            let previousProgress = UserDefaults.standard.double(forKey: "layer_progress_\(previousCode)")
            if previousProgress >= 0.9 {
                return true
            }
        }
        
        return false
    }
    
    private func maxLayerFromPlacement(_ code: String) -> String {
        let lower = code.lowercased().trimmingCharacters(in: .whitespaces)
        switch lower {
        case "l0": return "1a"
        case "l1", "l1a": return "1c"
        case "l1b": return "2b"
        case "l2", "l2a", "l2b": return "2b"
        case "l3": return "2b"
        case "l4", "l5": return "3c"
        // CEFR placement: layer codes (1a, 2a, 4a, 7a, 10a) or raw CEFR from cloud (a1, a2, b1, b2, c1)
        case "1a", "2a", "4a", "7a", "10a": return lower
        case "a1": return "1a"
        case "a2": return "2a"
        case "b1": return "4a"
        case "b2": return "7a"
        case "c1": return "10a"
        default: return "1a"
        }
    }
    
    func openCafe() {
        showCafe = true
    }
    
    func refresh() async {
        await ProgressService.shared.loadProgress()
        loadUserData()
        loadGoalStationData()
        loadTutorTips()
        await loadDecks()
    }
}

// MARK: - AI Deck Generator Sheet

struct AIDeckGeneratorSheet: View {
    @Environment(\.dismiss) var dismiss
    @State private var topic = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?
    
    private var userLevel: String {
        let placementCode = UserDefaults.standard.string(forKey: "placementLevelCode") ?? "L0"
        switch placementCode.lowercased() {
        case "l0": return "absolute_beginner"
        case "l1", "l1a": return "beginner"
        case "l1b", "l2", "l3": return "elementary"
        case "l4", "l5", "l2a", "l2b": return "intermediate"
        default: return "beginner"
        }
    }
    
    private var userBaseLang: String {
        UserDefaults.standard.string(forKey: "baseLanguageName") ?? "English"
    }
    
    /// Target language code for API (e.g. "es", "fr"). Two-letter from settings.
    private var userTargetLang: String {
        if let db = UserDefaults.standard.string(forKey: "targetLanguageDbCode"), !db.isEmpty { return db }
        let full = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
        return String(full.prefix(2))
    }
    
    /// Target language display name for API (e.g. "Spanish", "French").
    private var targetLanguageDisplay: String {
        UserDefaults.standard.string(forKey: "targetLanguageName") ?? "Spanish"
    }
    
    /// Base language display name for API (e.g. "English").
    private var baseLanguageDisplay: String {
        UserDefaults.standard.string(forKey: "baseLanguageName") ?? "English"
    }
    
    var body: some View {
        NavigationView {
            ZStack {
                AmbientBackgroundView(theme: .purple)
                
                VStack(spacing: LayRunaTheme.Spacing.lg) {
                    VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
                        Text("home.create_your_deck".localized)
                            .font(LayRunaTheme.Typography.title(24))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        
                        Text("home.create_personalized_deck".localized
                            .replacingOccurrences(of: "{language}", with: targetLanguageDisplay))
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, LayRunaTheme.Spacing.lg)
                    
                    VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
                        Text("home.topic".localized)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.textMuted)
                        
                        TextField("home.topic_placeholder".localized, text: $topic)
                            .textFieldStyle(.plain)
                            .font(LayRunaTheme.Typography.body(16))
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                            .padding()
                            .background(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                    .fill(LayRunaTheme.Purple.textMuted.opacity(0.2))
                            )
                    }
                    .padding(.horizontal)
                    
                    Spacer()
                    
                    if let error = errorMessage {
                        Text(error)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(.red)
                            .padding(.horizontal)
                    }
                    
                    Button(action: generateDeck) {
                        HStack {
                            if isGenerating {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: LayRunaTheme.Purple.primary))
                                Text("common.generating".localized)
                            } else {
                                Image(systemName: "sparkles")
                                Text("home.generate_deck_button".localized)
                            }
                        }
                        .font(LayRunaTheme.Typography.headline(16))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            LinearGradient(
                                colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .cornerRadius(LayRunaTheme.Radius.lg)
                        .shadow(color: LayRunaTheme.Purple.primary.opacity(0.4), radius: 12)
                    }
                    .disabled(topic.isEmpty || isGenerating)
                    .padding(.horizontal)
                    .padding(.bottom, LayRunaTheme.Spacing.xl)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("common.cancel".localized) {
                        dismiss()
                    }
                    .foregroundColor(LayRunaTheme.Purple.primary)
                }
            }
        }
    }
    
    /// Infers card count from topic text.
    /// Examples:
    /// - "top 50 verbs" -> 50
    /// - "entire Spanish alphabet" -> 28
    /// - default -> 10
    private func inferredCardCount(for topic: String) -> Int {
        let lower = topic.lowercased()

        // Respect explicit numeric requests in the prompt, e.g. "top 50 verbs".
        if let requested = extractRequestedCardCount(from: lower) {
            return min(max(requested, 5), 100)
        }

        if lower.contains("alphabet") && (lower.contains("entire") || lower.contains("full") || lower.contains("all letters") || lower.contains("all the letters")) {
            return 28
        }
        if lower.contains("alfabeto") && (lower.contains("completo") || lower.contains("entero") || lower.contains("todas las letras")) {
            return 28
        }
        return 10
    }

    private func extractRequestedCardCount(from topic: String) -> Int? {
        // Capture first standalone number token.
        let pattern = #"(?<!\d)(\d{1,3})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(topic.startIndex..<topic.endIndex, in: topic)
        guard let match = regex.firstMatch(in: topic, options: [], range: range),
              let numRange = Range(match.range(at: 1), in: topic) else {
            return nil
        }
        return Int(topic[numRange])
    }
    
    private func generateDeck() {
        guard !topic.isEmpty else { return }
        
        isGenerating = true
        errorMessage = nil
        
        let level = userLevel
        let topicTrimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        // Uses explicit requested number when present ("top 50 verbs"), otherwise sensible default.
        let cardCount = inferredCardCount(for: topicTrimmed)
        
        Task {
            do {
                let result = try await AIContentService.shared.generateDeck(
                    topic: topicTrimmed,
                    baseLang: baseLanguageDisplay,
                    targetLang: targetLanguageDisplay,
                    level: level,
                    cardCount: cardCount
                )
                
                await MainActor.run {
                    isGenerating = false
                    if result.success {
                        if let id = result.deckId {
                            UserDefaults.standard.set(topicTrimmed, forKey: "deck_title_\(id)")
                        }
                        NotificationCenter.default.post(name: .decksDidChange, object: nil)
                        dismiss()
                    } else {
                        errorMessage = result.message ?? "home.failed_to_generate_deck".localized
                    }
                }
            } catch {
                await MainActor.run {
                    isGenerating = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Preview

#Preview {
    HomeDashboardView()
}
