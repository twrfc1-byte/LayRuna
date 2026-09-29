import SwiftUI

struct ProgressDashboardView: View {
    @StateObject private var progressService = ProgressService.shared
    @ObservedObject private var fluencyService = FluencyService.shared
    @ObservedObject private var tracker = LearningTracker.shared
    @State private var showingHistory = false
    @State private var showPaywall = false
    @Environment(\.dismiss) private var dismiss

    /// Fluency insights (7-day trend + skill radar) are a Premium feature.
    private var hasFluencyAccess: Bool {
        UserSession.shared.canAccess(.fluencyRadarChart)
    }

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
                
                // Fluency insights (trend + radar) — Premium-gated
                if hasFluencyAccess {
                    fluencyTrendSection
                    radarChartSection
                } else {
                    lockedFluencyTeaser
                }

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
        .sheet(isPresented: $showPaywall) {
            LayRunaPaywallView()
                .environmentObject(UserSession.shared)
        }
    }

    // MARK: - Locked Fluency Teaser (Premium)

    /// Shown to free users in place of the fluency trend + radar so they can see the feature
    /// exists and upgrade. Tapping "Upgrade" opens the paywall.
    private var lockedFluencyTeaser: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis.circle")
                    .foregroundColor(.indigo)
                    .font(.title2)
                Text("progress.fluency_trend".localized)
                    .font(.headline)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                    Text("subscription.premium".localized)
                        .font(.caption)
                        .fontWeight(.semibold)
                }
                .foregroundColor(.indigo)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.indigo.opacity(0.12)))
            }

            Text("paywall.unlock_subtitle".localized)
                .font(.subheadline)
                .foregroundColor(.secondary)

            Button {
                showPaywall = true
            } label: {
                Text("subscription.upgrade".localized)
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.indigo)
                    )
            }
            .padding(.top, 4)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
        )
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

    // MARK: - Radar Chart

    private var radarChartSection: some View {
        let points = radarPoints
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis.circle")
                    .foregroundColor(.indigo)
                    .font(.title2)
                Text("progress.radar_chart".localized)
                    .font(.headline)
                Spacer()
            }
            RadarChartView(points: points)
                .frame(height: 220)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(points) { p in
                    HStack(spacing: 6) {
                        Circle().fill(p.color).frame(width: 8, height: 8)
                        Text("\(p.label): \(Int(p.value * 100))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
        )
    }

    private var radarPoints: [RadarPoint] {
        let vocabScore = min(1.0, Double(progress?.totalCardsReviewed ?? 0) / 300.0)
        let accuracyScore = min(1.0, max(0.0, Double(progress?.accuracy ?? 0) / 100.0))
        let fluencyScore = min(1.0, Double(fluencyService.currentScore) / 100.0)
        let consistencyScore = min(1.0, Double(progress?.currentStreak ?? 0) / 14.0)
        let conversationScore = min(1.0, Double(tracker.weeklyCafeSessions) / 7.0)
        return [
            RadarPoint(label: "Vocabulary", value: vocabScore, color: .blue),
            RadarPoint(label: "Accuracy", value: accuracyScore, color: .green),
            RadarPoint(label: "Fluency", value: fluencyScore, color: .purple),
            RadarPoint(label: "Consistency", value: consistencyScore, color: .orange),
            RadarPoint(label: "Conversation", value: conversationScore, color: .indigo)
        ]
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

struct RadarPoint: Identifiable {
    let id = UUID()
    let label: String
    let value: Double // 0...1
    let color: Color
}

struct RadarChartView: View {
    let points: [RadarPoint]

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = size * 0.38
            ZStack {
                ForEach(1...4, id: \.self) { ring in
                    radarPolygon(center: center, radius: radius * CGFloat(ring) / 4, values: Array(repeating: 1.0, count: max(points.count, 3)))
                        .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
                }
                radarPolygon(center: center, radius: radius, values: points.map(\.value))
                    .fill(Color.indigo.opacity(0.22))
                radarPolygon(center: center, radius: radius, values: points.map(\.value))
                    .stroke(Color.indigo.opacity(0.8), lineWidth: 2)

                ForEach(Array(points.enumerated()), id: \.offset) { idx, point in
                    let a = angle(for: idx, total: points.count)
                    let axisEnd = CGPoint(
                        x: center.x + cos(a) * radius,
                        y: center.y + sin(a) * radius
                    )
                    Path { p in
                        p.move(to: center)
                        p.addLine(to: axisEnd)
                    }
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 1)

                    let marker = CGPoint(
                        x: center.x + cos(a) * radius * CGFloat(point.value),
                        y: center.y + sin(a) * radius * CGFloat(point.value)
                    )
                    Circle()
                        .fill(point.color)
                        .frame(width: 8, height: 8)
                        .position(marker)

                    Text(point.label)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .position(
                            x: center.x + cos(a) * (radius + 16),
                            y: center.y + sin(a) * (radius + 16)
                        )
                }
            }
        }
    }

    private func angle(for index: Int, total: Int) -> CGFloat {
        guard total > 0 else { return -.pi / 2 }
        return (.pi * 2 * CGFloat(index) / CGFloat(total)) - (.pi / 2)
    }

    private func radarPolygon(center: CGPoint, radius: CGFloat, values: [Double]) -> Path {
        let safe = values.isEmpty ? [0.0, 0.0, 0.0] : values
        var path = Path()
        for i in safe.indices {
            let a = angle(for: i, total: safe.count)
            let r = radius * CGFloat(max(0.0, min(1.0, safe[i])))
            let pt = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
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
        isLoading = false
        sessions = []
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
