import SwiftUI

struct ProgressDashboardView: View {
    @StateObject private var progressService = ProgressService.shared
    @ObservedObject private var fluencyService = FluencyService.shared
    @State private var showingHistory = false
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Header with level and XP
                headerSection
                
                // Stats grid
                statsGridSection
                
                // Level progress
                levelProgressSection
                
                // Streak section
                streakSection
                
                // Accuracy section
                accuracySection
                
                // Fluency trend (last 7 days)
                fluencyTrendSection
                
                // Topic strength heatmap
                topicStrengthHeatmapSection
                
                // Recent activity button
                recentActivityButton
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("progress.my_progress".localized)
        .navigationBarTitleDisplayMode(.large)
        .task {
            await progressService.loadProgress()
            fluencyService.refreshFromLayerData()
        }
        .refreshable {
            await progressService.loadProgress()
            fluencyService.refreshFromLayerData()
        }
        .sheet(isPresented: $showingHistory) {
            SessionHistoryView()
        }
    }
    
    // MARK: - Header Section
    
    private var headerSection: some View {
        VStack(spacing: 16) {
            // Avatar and level badge
            ZStack(alignment: .bottomTrailing) {
                // User avatar placeholder
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.purple, .blue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)
                    .overlay(
                        Text(levelEmoji)
                            .font(LayRunaTheme.Typography.display(32))
                    )
                
                // Level badge
                Text("progress.level".localized.replacingOccurrences(of: "{level}", with: "\(progress?.currentLevel ?? 1)"))
                    .font(.caption.bold())
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.orange)
                    .clipShape(Capsule())
                    .offset(x: 8, y: 4)
            }
            
            // Total XP
            VStack(spacing: 4) {
                Text("\(progress?.totalXp ?? 0)")
                    .font(LayRunaTheme.Typography.display(28))
                    .fontWeight(.bold)
                    .foregroundColor(.primary)
                
                Text("progress.total_xp".localized)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color(.systemBackground))
        )
    }
    
    // MARK: - Stats Grid
    
    private var statsGridSection: some View {
        LazyVGrid(columns: [
            GridItem(.flexible()),
            GridItem(.flexible())
        ], spacing: 16) {
            StatCard(
                icon: "flame.fill",
                iconColor: .orange,
                value: "\(progress?.currentStreak ?? 0)",
                label: "progress.day_streak".localized
            )
            
            StatCard(
                icon: "trophy.fill",
                iconColor: .yellow,
                value: "\(progress?.longestStreak ?? 0)",
                label: "progress.best_streak".localized
            )
            
            StatCard(
                icon: "rectangle.stack.fill",
                iconColor: .blue,
                value: "\(progress?.totalCardsReviewed ?? 0)",
                label: "progress.cards_studied".localized
            )
            
            StatCard(
                icon: "clock.fill",
                iconColor: .green,
                value: progress?.formattedStudyTime ?? "0m",
                label: "progress.study_time".localized
            )
        }
    }
    
    // MARK: - Level Progress Section
    
    private var levelProgressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("progress.level_progress".localized)
                    .font(.headline)
                
                Spacer()
                
                Text("progress.level_range".localized
                    .replacingOccurrences(of: "{current}", with: "\(progress?.currentLevel ?? 1)")
                    .replacingOccurrences(of: "{next}", with: "\((progress?.currentLevel ?? 1) + 1)"))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    // Background
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.purple.opacity(0.2))
                        .frame(height: 16)
                    
                    // Progress
                    RoundedRectangle(cornerRadius: 8)
                        .fill(
                            LinearGradient(
                                colors: [.purple, .pink],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * (progress?.levelProgress ?? 0), height: 16)
                }
            }
            .frame(height: 16)
            
            // XP to next level
            HStack {
                Text("progress.xp_count".localized.replacingOccurrences(of: "{xp}", with: "\(xpInCurrentLevel)"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Text("progress.xp_to_level".localized.replacingOccurrences(of: "{xp}", with: "\(100 - xpInCurrentLevel)"))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
        )
    }
    
    // MARK: - Streak Section
    
    private var streakSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "flame.fill")
                    .foregroundColor(.orange)
                    .font(.title2)
                
                Text("progress.study_streak".localized)
                    .font(.headline)
                
                Spacer()
            }
            
            // Week view
            HStack(spacing: 8) {
                ForEach(0..<7, id: \.self) { dayOffset in
                    DayCircle(
                        day: dayLabel(for: dayOffset),
                        isCompleted: isDayCompleted(dayOffset),
                        isToday: dayOffset == 6
                    )
                }
            }
            
            // Streak message
            Text(streakMessage)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 4)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
        )
    }
    
    // MARK: - Accuracy Section
    
    private var accuracySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "target")
                    .foregroundColor(.green)
                    .font(.title2)
                
                Text("progress.accuracy".localized)
                    .font(.headline)
                
                Spacer()
                
                Text("progress.accuracy".localized.replacingOccurrences(of: "{accuracy}", with: "\(Int(progress?.accuracy ?? 0))"))
                    .font(.title2.bold())
                    .foregroundColor(accuracyColor)
            }
            
            // Accuracy bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    // Background
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.green.opacity(0.2))
                        .frame(height: 12)
                    
                    // Progress
                    RoundedRectangle(cornerRadius: 8)
                        .fill(accuracyColor)
                        .frame(width: geo.size.width * ((progress?.accuracy ?? 0) / 100), height: 12)
                }
            }
            .frame(height: 12)
            
            // Stats
            HStack {
                Text("progress.cards_correct".localized.replacingOccurrences(of: "{count}", with: "\(progress?.totalCardsCorrect ?? 0)"))
                    .font(.caption)
                    .foregroundColor(.green)
                
                Spacer()
                
                Text("progress.cards_to_improve".localized.replacingOccurrences(of: "{count}", with: "\((progress?.totalCardsReviewed ?? 0) - (progress?.totalCardsCorrect ?? 0))"))
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
        )
    }
    
    // MARK: - Fluency Trend (last 7 days)
    
    private var fluencyTrendSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundColor(.purple)
                    .font(.title2)
                Text("progress.fluency_trend".localized)
                    .font(.headline)
                Spacer()
            }
            if fluencyService.last7Days.isEmpty {
                Text("progress.fluency_no_data".localized)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(fluencyService.last7Days) { day in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.purple.opacity(0.7))
                                .frame(width: 28, height: max(4, CGFloat(day.score) * 0.8))
                            Text(dayLabelShort(day.date))
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 80)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
        )
    }
    
    private func dayLabelShort(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f.string(from: date)
    }
    
    // MARK: - Topic Strength Heatmap
    
    private var topicStrengthHeatmapSection: some View {
        let strengths = fluencyService.layerStrengths()
        let touched = strengths.filter { s in
            let p = LocalProgressStore.layerProgress(s.layerCode)
            return p > 0
        }
        return Group {
            if !touched.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "square.grid.3x3.fill")
                            .foregroundColor(.green)
                            .font(.title2)
                        Text("progress.topic_strength".localized)
                            .font(.headline)
                        Spacer()
                    }
                    Text("progress.topic_strength_hint".localized)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 8) {
                        ForEach(Array(touched.prefix(24).enumerated()), id: \.offset) { _, item in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(item.strength.color)
                                    .frame(width: 10, height: 10)
                                Text(item.name)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .foregroundColor(.primary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(.secondarySystemBackground))
                            )
                        }
                    }
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(.systemBackground))
                )
            }
        }
    }
    
    // MARK: - Recent Activity Button
    
    private var recentActivityButton: some View {
        Button {
            showingHistory = true
        } label: {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                Text("progress.view_session_history".localized)
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(.systemBackground))
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Helpers
    
    private var progress: UserProgress? {
        progressService.cachedProgress
    }
    
    private var xpInCurrentLevel: Int {
        (progress?.totalXp ?? 0) % 100
    }
    
    private var levelEmoji: String {
        let level = progress?.currentLevel ?? 1
        switch level {
        case 1...5: return "🌱"
        case 6...10: return "🌿"
        case 11...20: return "🌳"
        case 21...30: return "⭐️"
        case 31...50: return "🌟"
        case 51...75: return "💫"
        case 76...100: return "👑"
        default: return "🏆"
        }
    }
    
    private var accuracyColor: Color {
        let accuracy = progress?.accuracy ?? 0
        switch accuracy {
        case 80...100: return .green
        case 60..<80: return .orange
        default: return .red
        }
    }
    
    private var streakMessage: String {
        let streak = progress?.currentStreak ?? 0
        switch streak {
        case 0:
            return "Start your streak today!"
        case 1:
            return "Great start! Keep it going!"
        case 2...6:
            return "You're on fire! \(streak) days strong!"
        case 7...13:
            return "Amazing! A whole week+ of learning!"
        case 14...29:
            return "Incredible dedication! \(streak) days!"
        default:
            return "Legendary! \(streak) day streak! 🏆"
        }
    }
    
    private func dayLabel(for offset: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(byAdding: .day, value: offset - 6, to: Date()) ?? Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return String(formatter.string(from: date).prefix(1))
    }
    
    private func isDayCompleted(_ offset: Int) -> Bool {
        // For now, show streak days as completed
        // In production, check actual study dates
        let streak = progress?.currentStreak ?? 0
        let daysFromToday = 6 - offset
        return daysFromToday < streak
    }
}

// MARK: - Stat Card Component

struct StatCard: View {
    let icon: String
    let iconColor: Color
    let value: String
    let label: String
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(iconColor)
            
            Text(value)
                .font(.title2.bold())
                .foregroundColor(.primary)
            
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
        )
    }
}

// MARK: - Day Circle Component

struct DayCircle: View {
    let day: String
    let isCompleted: Bool
    let isToday: Bool
    
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(isCompleted ? Color.orange : Color(.systemGray5))
                    .frame(width: 36, height: 36)
                
                if isCompleted {
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                } else if isToday {
                    Circle()
                        .stroke(Color.orange, lineWidth: 2)
                        .frame(width: 36, height: 36)
                }
            }
            
            Text(day)
                .font(.caption2)
                .foregroundColor(isToday ? .orange : .secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Session History View

struct SessionHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var sessions: [StudySession] = []
    @State private var isLoading = true
    
    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading history...")
                } else if sessions.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "clock.badge.questionmark")
                            .font(LayRunaTheme.Typography.display(32))
                            .foregroundColor(.secondary)
                        
                        Text("progress.no_sessions_yet".localized)
                            .font(.headline)
                        
                        Text("progress.complete_a_study_session_to_see_your_history_here".localized)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                } else {
                    List(sessions) { session in
                        SessionRow(session: session)
                    }
                }
            }
            .navigationTitle("progress.session_history".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.done".localized) { dismiss() }
                }
            }
            .task {
                await loadSessions()
            }
        }
    }
    
    private func loadSessions() async {
        // For now, use placeholder data
        // In production, call ProgressService.getRecentSessions()
        isLoading = false
        
        // Placeholder sessions for preview
        sessions = [
            StudySession(id: UUID(), deckTitle: "Basic Greetings", cardsReviewed: 10, cardsCorrect: 8, xpEarned: 95, durationSeconds: 300, date: Date()),
            StudySession(id: UUID(), deckTitle: "Numbers 1-20", cardsReviewed: 15, cardsCorrect: 12, xpEarned: 120, durationSeconds: 480, date: Date().addingTimeInterval(-86400)),
            StudySession(id: UUID(), deckTitle: "Common Phrases", cardsReviewed: 8, cardsCorrect: 7, xpEarned: 75, durationSeconds: 240, date: Date().addingTimeInterval(-172800)),
        ]
    }
}

// MARK: - Study Session Model (for history)

struct StudySession: Identifiable {
    let id: UUID
    let deckTitle: String
    let cardsReviewed: Int
    let cardsCorrect: Int
    let xpEarned: Int
    let durationSeconds: Int
    let date: Date
    
    var accuracy: Double {
        guard cardsReviewed > 0 else { return 0 }
        return Double(cardsCorrect) / Double(cardsReviewed) * 100
    }
    
    var formattedDuration: String {
        let minutes = durationSeconds / 60
        return "\(minutes)m"
    }
    
    var formattedDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Session Row Component

struct SessionRow: View {
    let session: StudySession
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(session.deckTitle)
                    .font(.headline)
                
                Spacer()
                
                Text("progress.xp_earned".localized.replacingOccurrences(of: "{xp}", with: "\(session.xpEarned)"))
                    .font(.subheadline.bold())
                    .foregroundColor(.purple)
            }
            
            HStack(spacing: 16) {
                Label("\(session.cardsCorrect)/\(session.cardsReviewed)", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundColor(.green)
                
                Label("\(Int(session.accuracy))%", systemImage: "target")
                    .font(.caption)
                    .foregroundColor(.blue)
                
                Label(session.formattedDuration, systemImage: "clock")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Text(session.formattedDate)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        ProgressDashboardView()
    }
}
