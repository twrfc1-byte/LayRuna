// ProfileView.swift
// LayRuna - Profile & Settings
// Premium profile view with tutor customization, stats, and settings

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI

struct ProfileView: View {
    @EnvironmentObject var userSession: UserSession
    @StateObject private var progressService = ProgressService.shared
    
    // Sheet states
    @State private var showPersonalityPicker = false
    @State private var showSettings = false
    @State private var showRetakePlacement = false
    @State private var showWeeklyReport = false
    @State private var showProgressDashboard = false
    @State private var showTutorKnows = false
    
    // Avatar customization state (persisted via AppStorage)
    @AppStorage("hasCompletedPlacement") private var hasCompletedPlacement = true
    
    var body: some View {
        ZStack {
            AmbientBackgroundView(theme: .gold)
            
            ScrollView {
                VStack(spacing: LayRunaTheme.Spacing.lg) {
                    // Header
                    headerSection
                    
                    // Profile Card
                    profileCard
                    
                    // Fluency (hero card)
                    FluencyCardView(style: .full, theme: .gold)
                    
                    // Stats Overview
                    statsSection
                    
                    // Tutor Customization
                    tutorSection
                    
                    // Quick Actions
                    actionsSection
                    
                    // Settings & About
                    settingsSection
                    
                    // Bottom spacing
                    Spacer().frame(height: 120)
                }
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                .padding(.top, LayRunaTheme.Spacing.lg)
            }
        }
        .sheet(isPresented: $showPersonalityPicker) {
            PersonalityPickerView(selected: Binding(
                get: { userSession.activeTutor },
                set: { userSession.setActiveTutor($0) }
            ))
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showWeeklyReport) {
            WeeklyProgressReportView()
                .environmentObject(userSession)
        }
        .sheet(isPresented: $showTutorKnows) {
            TutorKnowsView()
        }
        .sheet(isPresented: $showProgressDashboard) {
            NavigationStack {
                ProgressDashboardView()
            }
        }
        .fullScreenCover(isPresented: $showRetakePlacement) {
            RetakePlacementView {
                showRetakePlacement = false
            }
        }
        .onAppear {
            Task { await ProgressService.shared.loadProgress() }
        }
    }
    
    // MARK: - Header
    
    private var headerSection: some View {
        HStack {
            Text("profile.title".localized)
                .font(LayRunaTheme.Typography.display(28))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            Spacer()
            
            Button(action: { showSettings = true }) {
                Image(systemName: "gearshape.fill")
                    .font(LayRunaTheme.Typography.title(20))
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(LayRunaTheme.Gold.textMuted.opacity(0.15)))
            }
        }
    }
    
    // MARK: - Profile Card
    
    private var profileCard: some View {
        VStack(spacing: LayRunaTheme.Spacing.lg) {
            // Avatar
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [LayRunaTheme.Gold.primary, LayRunaTheme.Gold.primaryLight],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)
                    .shadow(color: LayRunaTheme.Gold.primary.opacity(0.4), radius: 16, x: 0, y: 8)
                
                Text(userInitials)
                    .font(LayRunaTheme.Typography.display(36))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Gold.background)
            }
            
            // Name & Level
            VStack(spacing: LayRunaTheme.Spacing.xs) {
                Text(userName)
                    .font(LayRunaTheme.Typography.title(24))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                
                // ✅ FIX: Use layer-based level calculation instead of XP-based from Supabase
                HStack(spacing: LayRunaTheme.Spacing.sm) {
                    LevelBadge(
                        level: "profile.level_badge".localized.replacingOccurrences(of: "{level}", with: "\(layersCompleted)"),
                        color: LayRunaTheme.Gold.primary
                    )
                    
                    Text("•")
                        .foregroundColor(LayRunaTheme.Gold.textMuted)
                    
                    // XP display (keep showing from progressService if available)
                    if let progress = progressService.cachedProgress {
                        Text("profile.xp".localized.replacingOccurrences(of: "{xp}", with: "\(progress.totalXp)"))
                            .font(LayRunaTheme.Typography.caption(14))
                            .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    }
                }
            }
            
            // Placement Level
            HStack(spacing: LayRunaTheme.Spacing.sm) {
                Image(systemName: "flag.fill")
                    .foregroundColor(LayRunaTheme.Gold.primary)
                Text("profile.started_at".localized.replacingOccurrences(of: "{level}", with: placementLevelDisplay))
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(LayRunaTheme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl)
                .fill(LayRunaTheme.Gold.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl)
                        .stroke(LayRunaTheme.Gold.primary.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Stats Section
    
    private var statsSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            Text("profile.your_progress".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            HStack(spacing: LayRunaTheme.Spacing.md) {
                ProfileStatCard(
                    icon: "flame.fill",
                    value: "\(currentStreak)",
                    label: "profile.day_streak".localized,
                    color: .orange
                )
                
                ProfileStatCard(
                    icon: "star.fill",
                    value: "\(layersCompleted)",
                    label: "profile.layers_done".localized,
                    color: .yellow
                )
                
                ProfileStatCard(
                    icon: "clock.fill",
                    value: "\(totalStudyMinutes)",
                    label: "profile.minutes".localized,
                    color: .cyan
                )
            }
        }
    }
    
    // MARK: - Tutor Section
    
    private var tutorSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            Text("profile.your_ai_tutor".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            VStack(spacing: LayRunaTheme.Spacing.sm) {
                // Current Tutor Display
                HStack(spacing: LayRunaTheme.Spacing.md) {
                    // Tutor Avatar
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [LayRunaTheme.Purple.primary.opacity(0.3), LayRunaTheme.Purple.primaryLight.opacity(0.2)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 60, height: 60)
                        
                        Image(systemName: personalityIcon)
                            .font(LayRunaTheme.Typography.title(28))
                            .foregroundColor(personalityColor)
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        // Avatar name (Sofia, George, etc.)
                        Text(avatarDisplayName)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        
                        // Personality type as subtitle
                        Text(userSession.activeTutor.displayName)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    }
                    
                    Spacer()
                    
                    Button(action: { showPersonalityPicker = true }) {
                        Text("profile.change".localized)
                            .font(LayRunaTheme.Typography.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(LayRunaTheme.Purple.primary)
                            .padding(.horizontal, LayRunaTheme.Spacing.md)
                            .padding(.vertical, LayRunaTheme.Spacing.xs)
                            .background(
                                Capsule()
                                    .fill(LayRunaTheme.Purple.primary.opacity(0.15))
                            )
                    }
                }
                .padding(LayRunaTheme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .fill(LayRunaTheme.Gold.surface)
                )
            }
        }
    }
    
    // MARK: - Actions Section
    
    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            Text("profile.quick_actions".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            VStack(spacing: LayRunaTheme.Spacing.sm) {
                ProfileActionRow(
                    icon: "brain.head.profile",
                    title: "brain.knows.title".localized(with: ["name": TutorBrainService.tutorName(for: userSession.activeTutor.id)]),
                    subtitle: "brain.knows.subtitle".localized,
                    color: .pink,
                    action: { showTutorKnows = true }
                )

                ProfileActionRow(
                    icon: "doc.text.magnifyingglass",
                    title: "profile.weekly_ai_report".localized,
                    subtitle: "profile.weekly_ai_report_subtitle".localized,
                    color: .purple,
                    action: openWeeklyReport
                )

                ProfileActionRow(
                    icon: "chart.xyaxis.line",
                    title: "profile.progress_analytics".localized,
                    subtitle: "profile.progress_analytics_subtitle".localized,
                    color: .indigo,
                    action: openProgressAnalytics
                )

                ProfileActionRow(
                    icon: "arrow.counterclockwise",
                    title: "profile.retake_placement".localized,
                    subtitle: "profile.adjust_level".localized,
                    color: .orange,
                    action: { showRetakePlacement = true }
                )
                
                ProfileActionRow(
                    icon: "square.and.arrow.up",
                    title: "profile.share_progress".localized,
                    subtitle: "profile.tell_friends".localized,
                    color: .blue,
                    action: shareProgress
                )
            }
        }
    }
    
    // MARK: - Settings Section
    
    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            Text("profile.settings_about".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            VStack(spacing: LayRunaTheme.Spacing.sm) {
                ProfileActionRow(
                    icon: "gearshape.fill",
                    title: "profile.app_settings".localized,
                    subtitle: "profile.notifications_language".localized,
                    color: .gray,
                    action: { showSettings = true }
                )
                
                ProfileActionRow(
                    icon: "info.circle.fill",
                    title: "profile.about_LayRuna".localized,
                    subtitle: "profile.version_info".localized,
                    color: .cyan,
                    action: { /* Navigate to about */ }
                )
            }
        }
    }
    
    // MARK: - Computed Properties
    
    private var userName: String {
        // Try to get from UserDefaults or return default
        if let savedName = UserDefaults.standard.string(forKey: "user_display_name"), !savedName.isEmpty {
            return savedName
        }
        return "profile.guest".localized
    }
    
    private var userInitials: String {
        let name = userName
        let components = name.components(separatedBy: " ")
        if components.count >= 2 {
            let first = components[0].prefix(1).uppercased()
            let last = components[1].prefix(1).uppercased()
            return "\(first)\(last)"
        } else {
            return String(name.prefix(2)).uppercased()
        }
    }
    
    private var currentStreak: Int {
        UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
    }
    
    private var layersCompleted: Int {
        // Count completed layers from UserDefaults
        var completed = 0
        for layer in LayerMethodCurriculum.allLayersSorted {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            if progress >= 0.9 {
                completed += 1
            }
        }
        return completed
    }
    
    private var totalStudyMinutes: Int {
        UserDefaults.standard.integer(forKey: "total_study_minutes")
    }
    
    private var placementLevelDisplay: String {
        let levelCode = UserDefaults.standard.string(forKey: "placementLevelCode") ?? "L0"
        
        switch levelCode {
        case "L0": return "placement.absolute_beginner".localized
        case "L1": return "placement.beginner".localized
        case "L2": return "placement.elementary".localized
        case "L3": return "placement.intermediate".localized
        case "L4": return "placement.upper_intermediate".localized
        case "L5": return "placement.advanced".localized
        default: return levelCode
        }
    }
    
    private var personalityColor: Color {
        switch userSession.activeTutor.id {
        case "friendly": return .green
        case "direct": return .blue
        case "playful": return .orange
        case "calm": return .purple
        case "business": return .gray
        default: return LayRunaTheme.Purple.primary
        }
    }
    
    private var personalityIcon: String {
        switch userSession.activeTutor.id {
        case "friendly": return "heart.fill"
        case "direct": return "target"
        case "playful": return "star.fill"
        case "calm": return "leaf.fill"
        case "business": return "briefcase.fill"
        default: return "person.fill"
        }
    }
    
    private var avatarDisplayName: String {
        // Map personality ID to avatar name
        switch userSession.activeTutor.id {
        case "friendly": return "Sofia"
        case "direct": return "George"
        case "playful": return "Kayla"
        case "calm": return "Claudia"
        case "business": return "Fred"
        default: return "Sofia"
        }
    }
    
    // MARK: - Actions

    private func openWeeklyReport() {
        guard userSession.canAccess(.weeklyAIReports) else {
            userSession.subscriptionManager.showPaywall = true
            return
        }
        showWeeklyReport = true
    }

    private func openProgressAnalytics() {
        // Free users can open the dashboard to see their basic stats; the premium fluency
        // insights (trend + radar) are shown as a locked teaser inside the dashboard with an
        // upgrade prompt, so they know the feature exists.
        showProgressDashboard = true
    }
    
    private func shareProgress() {
        let progress = progressService.cachedProgress
        // ✅ FIX: Use layer-based level instead of XP-based level
        let levelText = "profile.level_badge".localized.replacingOccurrences(of: "{level}", with: "\(layersCompleted)")
        let text = """
        🎯 My LayRuna Progress:
        📊 \(levelText)
        ⚡️ \(progress?.totalXp ?? 0) XP
        🔥 \(currentStreak) day streak
        📚 \(layersCompleted) layers completed
        
        Learning Spanish with LayRuna! 🇪🇸
        """
        
        let activityVC = UIActivityViewController(
            activityItems: [text],
            applicationActivities: nil
        )
        
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = windowScene.windows.first,
           let rootVC = window.rootViewController {
            rootVC.present(activityVC, animated: true)
        }
    }
}

// MARK: - Profile Stat Card

struct ProfileStatCard: View {
    let icon: String
    let value: String
    let label: String
    let color: Color
    
    var body: some View {
        VStack(spacing: LayRunaTheme.Spacing.sm) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.title(24))
                .foregroundColor(color)
            
            Text(value)
                .font(LayRunaTheme.Typography.title(24))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            Text(label)
                .font(LayRunaTheme.Typography.caption(11))
                .foregroundColor(LayRunaTheme.Gold.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LayRunaTheme.Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Gold.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .stroke(color.opacity(0.2), lineWidth: 1)
                )
        )
    }
}

// MARK: - Profile Action Row

struct ProfileActionRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: LayRunaTheme.Spacing.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.sm)
                        .fill(color.opacity(0.2))
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: icon)
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(color)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(LayRunaTheme.Typography.body(14))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    
                    Text(subtitle)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
            }
            .padding(LayRunaTheme.Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(LayRunaTheme.Gold.surface)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Retake Placement View

struct RetakePlacementView: View {
    let onDismiss: () -> Void
    
    @State private var showConfirmation = true
    @AppStorage("hasCompletedPlacement") private var hasCompletedPlacement = true
    @AppStorage("placementLevelCode") private var placementLevelCode = "L0"
    
    var body: some View {
        if showConfirmation {
            confirmationView
        } else {
            // Use new assessment flow
            LayRunaAssessmentContainer(didCompletePlacement: Binding(
                get: { hasCompletedPlacement },
                set: { newValue in
                    hasCompletedPlacement = newValue
                    if newValue {
                        onDismiss()
                    }
                }
            ))
        }
    }
    
    private var confirmationView: some View {
        ZStack {
            AmbientBackgroundView(theme: .gold)
            
            VStack(spacing: LayRunaTheme.Spacing.xl) {
                Spacer()
                
                // Icon
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.2))
                        .frame(width: 100, height: 100)
                    
                    Image(systemName: "arrow.counterclockwise")
                        .font(LayRunaTheme.Typography.display(32))
                        .foregroundColor(.orange)
                }
                
                // Text
                VStack(spacing: LayRunaTheme.Spacing.md) {
                    Text("profile.retake_quiz_title".localized)
                        .font(LayRunaTheme.Typography.title(24))
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    
                    Text("profile.retake_quiz_message".localized)
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, LayRunaTheme.Spacing.lg)
                }
                
                // Current level
                HStack {
                    Text("profile.current_placement".localized)
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    Text(placementLevelCode)
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Gold.primary)
                }
                .font(LayRunaTheme.Typography.caption(14))
                
                Spacer()
                
                // Buttons
                VStack(spacing: LayRunaTheme.Spacing.md) {
                    Button(action: {
                        withAnimation {
                            showConfirmation = false
                        }
                    }) {
                        Text("profile.yes_retake".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(
                                LinearGradient(
                                    colors: [LayRunaTheme.Gold.primary, LayRunaTheme.Gold.primaryLight],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .cornerRadius(LayRunaTheme.Radius.lg)
                    }
                    
                    Button(action: onDismiss) {
                        Text("common.cancel".localized)
                            .font(LayRunaTheme.Typography.body(16))
                            .foregroundColor(LayRunaTheme.Gold.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                                    .fill(Color.white.opacity(0.08))
                            )
                    }
                }
                .padding(.horizontal, LayRunaTheme.Spacing.lg)
                .padding(.bottom, LayRunaTheme.Spacing.xl)
            }
        }
    }
}

// MARK: - Weekly AI Progress Report

private struct WeeklyProgressReport: Decodable {
    let summary: String
    let highlights: [String]
    let focus: [String]
}

private enum WeeklyProgressReportGenerator {
    static func buildFallback(tracker: LearningTracker, fluency: FluencyService) -> WeeklyProgressReport {
        let summary = "report.fallback_summary".localized(with: [
            "words": "\(tracker.weeklyWordsStudied)",
            "lessons": "\(tracker.weeklyLessonsCompleted)",
            "games": "\(tracker.weeklyGamesPlayed)",
            "cafe": "\(tracker.weeklyCafeSessions)",
            "score": "\(fluency.currentScore)",
            "level": fluency.currentLevel.displayName
        ])
        let highlights = [
            "report.words_studied".localized(with: ["count": "\(tracker.weeklyWordsStudied)"]),
            "report.lessons_completed".localized(with: ["count": "\(tracker.weeklyLessonsCompleted)"]),
            "report.cafe_sessions".localized(with: ["count": "\(tracker.weeklyCafeSessions)"])
        ]
        let focus = [
            "report.focus_1".localized,
            "report.focus_2".localized,
            "report.focus_3".localized
        ]
        return WeeklyProgressReport(summary: summary, highlights: highlights, focus: focus)
    }

    static func generate() async -> WeeklyProgressReport {
        let tracker = LearningTracker.shared
        let fluency = FluencyService.shared
        let fallback = buildFallback(tracker: tracker, fluency: fluency)
        guard !LayRunaConfig.isOfflineModeEnabled else { return fallback }

        let prompt = """
        Create a concise weekly language-learning report in JSON.
        Return only JSON with keys: summary (string), highlights (array of exactly 3 strings), focus (array of exactly 3 strings).
        Keep practical tone, no markdown, no emojis.
        Write every string in \(LocalizationService.shared.currentLanguageName), addressing the learner directly.

        Data:
        - Weekly words studied: \(tracker.weeklyWordsStudied)
        - Weekly lessons completed: \(tracker.weeklyLessonsCompleted)
        - Weekly games played: \(tracker.weeklyGamesPlayed)
        - Weekly cafe sessions: \(tracker.weeklyCafeSessions)
        - Current streak days: \(tracker.currentStreak)
        - Fluency score: \(fluency.currentScore)
        - Fluency level: \(fluency.currentLevel.displayName)
        """

        do {
            let content = try await LayRunaAIService.shared.chat(
                systemPrompt: "You are a language learning coach. Return valid JSON only.",
                turns: [.init(role: "user", content: prompt)],
                maxTokens: 300,
                temperature: 0.5
            )
            guard let data = content.data(using: .utf8),
                  let parsed = try? JSONDecoder().decode(WeeklyProgressReport.self, from: data) else {
                return fallback
            }
            return parsed
        } catch {
            return fallback
        }
    }
}

private struct WeeklyProgressReportView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var userSession: UserSession
    @ObservedObject private var tracker = LearningTracker.shared
    @ObservedObject private var fluency = FluencyService.shared

    @State private var report: WeeklyProgressReport?
    @State private var loading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.lg) {
                    reportHeader
                    if let report {
                        reportSection(title: "report.summary".localized, items: [report.summary])
                        reportSection(title: "report.highlights".localized, items: report.highlights)
                        reportSection(title: "report.focus_next_week".localized, items: report.focus)
                    } else if loading {
                        ProgressView("report.generating".localized)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else {
                        Text("report.none_yet".localized)
                            .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    }

                    Button(action: { Task { await generateReport() } }) {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text("report.regenerate".localized)
                        }
                        .font(LayRunaTheme.Typography.headline(15))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(LayRunaTheme.Purple.primary))
                    }
                    .disabled(loading)
                }
                .padding(LayRunaTheme.Spacing.md)
            }
            .background(LayRunaTheme.Gold.background.ignoresSafeArea())
            .navigationTitle("report.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close".localized) { dismiss() }
                }
            }
            .task { await generateReport() }
        }
    }

    private var reportHeader: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text("report.snapshot".localized)
                .font(LayRunaTheme.Typography.title(20))
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            Text("report.fluency_streak".localized(with: ["score": "\(fluency.currentScore)", "days": "\(tracker.currentStreak)"]))
                .font(LayRunaTheme.Typography.body(14))
                .foregroundColor(LayRunaTheme.Gold.textSecondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Gold.surface)
        )
    }

    private func reportSection(title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text(title)
                .font(LayRunaTheme.Typography.headline(16))
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            ForEach(Array(items.enumerated()), id: \.offset) { _, text in
                Text("• \(text)")
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Gold.surface)
        )
    }

    private func generateReport() async {
        loading = true
        if userSession.canAccess(.premiumContent) {
            report = await WeeklyProgressReportGenerator.generate()
        } else {
            report = WeeklyProgressReportGenerator.buildFallback(
                tracker: LearningTracker.shared,
                fluency: FluencyService.shared
            )
        }
        loading = false
    }
}

/// Static visual mockup for quick review in Xcode Canvas.
private struct WeeklyProgressReportMockupView: View {
    private let mock = WeeklyProgressReport(
        summary: "This week you studied 64 words across 2 lessons, completed 5 games, and practiced in café 3 times. Your current fluency score is 68/100 (Intermediate).",
        highlights: [
            "Words studied: 64",
            "Lessons completed: 2",
            "Café sessions: 3"
        ],
        focus: [
            "Add 2 more café speaking sessions for confidence.",
            "Review weakest radar-chart topics before new layers.",
            "Keep one short consistency session on low-energy days."
        ]
    )

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.lg) {
                    VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
                        Text("Weekly snapshot")
                            .font(LayRunaTheme.Typography.title(20))
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                        Text("Fluency: 68/100 • Streak: 9 days")
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                            .fill(LayRunaTheme.Gold.surface)
                    )

                    mockSection(title: "Summary", lines: [mock.summary])
                    mockSection(title: "Highlights", lines: mock.highlights)
                    mockSection(title: "Focus Next Week", lines: mock.focus)

                    Button(action: {}) {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text("Regenerate Report")
                        }
                        .font(LayRunaTheme.Typography.headline(15))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(LayRunaTheme.Purple.primary))
                    }
                }
                .padding(LayRunaTheme.Spacing.md)
            }
            .background(LayRunaTheme.Gold.background.ignoresSafeArea())
            .navigationTitle("Weekly AI Report")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func mockSection(title: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text(title)
                .font(LayRunaTheme.Typography.headline(16))
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text("• \(line)")
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Gold.surface)
        )
    }
}

// MARK: - Preview

#Preview("Weekly Report Mockup") {
    WeeklyProgressReportMockupView()
}

#Preview {
    ProfileView()
        .environmentObject(UserSession.shared)
}
