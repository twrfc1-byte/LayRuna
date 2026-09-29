//
//  GoalStationView.swift
//  LayRuna
//
//  Goal Station - Adaptive learning goals that promote healthy study habits
//  Different from typical "X minutes per day" - focuses on outcomes & weekly consistency
//
//  Philosophy:
//  - Weekly goals are more forgiving than daily (life happens!)
//  - Rest days are built in (brain needs consolidation time)
//  - Focus on achievements, not just time
//  - Adaptive to user's pace and schedule
//

// ✅ LOCALIZED: User-facing strings use .localized (ViewModel preserved)

import SwiftUI
import Combine

// MARK: - Learning Pace

enum LearningPace: String, CaseIterable, Codable {
    case casual = "explorer"
    case steady = "committed"
    case intensive = "focused"
    
    var displayName: String {
        switch self {
        case .casual: return "pace.explorer".localized
        case .steady: return "pace.committed".localized
        case .intensive: return "pace.focused".localized
        }
    }
    
    var daysPerWeek: Int {
        switch self {
        case .casual: return 3
        case .steady: return 5
        case .intensive: return 7
        }
    }
    
    var description: String {
        switch self {
        case .casual: return "pace.explorer.desc".localized
        case .steady: return "pace.committed.desc".localized
        case .intensive: return "pace.focused.desc".localized
        }
    }
    
    var tagline: String {
        switch self {
        case .casual: return "pace.explorer.tagline".localized
        case .steady: return "pace.committed.tagline".localized
        case .intensive: return "pace.focused.tagline".localized
        }
    }
    
    var icon: String {
        switch self {
        case .casual: return "leaf.fill"
        case .steady: return "figure.walk"
        case .intensive: return "flame.fill"
        }
    }
    
    var color: Color {
        switch self {
        case .casual: return LayRunaTheme.Gold.primary
        case .steady: return LayRunaTheme.Purple.primary
        case .intensive: return LayRunaTheme.Purple.primaryLight
        }
    }
    
    var dailyTasks: [DailyTask] {
        switch self {
        case .casual:
            return [
                DailyTask(type: .vocabulary, target: 5, description: "task.study_words".localized.replacingOccurrences(of: "{count}", with: "5")),
                DailyTask(type: .lesson, target: 1, description: "task.complete_classroom_lesson".localized.replacingOccurrences(of: "{count}", with: "1")),
                DailyTask(type: .game, target: 1, description: "task.play_game".localized.replacingOccurrences(of: "{count}", with: "1")),
                DailyTask(type: .cafe, target: 1, description: "task.cafe_conversation".localized.replacingOccurrences(of: "{count}", with: "1"))
            ]
        case .steady:
            return [
                DailyTask(type: .vocabulary, target: 10, description: "task.study_words".localized.replacingOccurrences(of: "{count}", with: "10")),
                DailyTask(type: .lesson, target: 1, description: "task.complete_classroom_lesson".localized.replacingOccurrences(of: "{count}", with: "1")),
                DailyTask(type: .game, target: 1, description: "task.play_game".localized.replacingOccurrences(of: "{count}", with: "1")),
                DailyTask(type: .cafe, target: 1, description: "task.cafe_conversation".localized.replacingOccurrences(of: "{count}", with: "1"))
            ]
        case .intensive:
            return [
                DailyTask(type: .vocabulary, target: 20, description: "task.master_words".localized.replacingOccurrences(of: "{count}", with: "20")),
                DailyTask(type: .lesson, target: 1, description: "task.complete_classroom_lesson".localized.replacingOccurrences(of: "{count}", with: "1")),
                DailyTask(type: .game, target: 2, description: "task.complete_games".localized.replacingOccurrences(of: "{count}", with: "2")),
                DailyTask(type: .cafe, target: 1, description: "task.cafe_conversation".localized.replacingOccurrences(of: "{count}", with: "1"))
            ]
        }
    }
    
    var weeklyVocabTarget: Int {
        switch self {
        case .casual: return 15
        case .steady: return 50
        case .intensive: return 100
        }
    }
}

// MARK: - Daily Task

struct DailyTask: Identifiable {
    let id = UUID()
    let type: TaskType
    let target: Int
    let description: String
    
    enum TaskType: String {
        case vocabulary = "vocabulary"
        case lesson = "lesson"
        case game = "game"
        case cafe = "cafe"
        
        var icon: String {
            switch self {
            case .vocabulary: return "character.book.closed.fill"
            case .lesson: return "books.vertical.fill"
            case .game: return "gamecontroller.fill"
            case .cafe: return "cup.and.saucer.fill"
            }
        }
        
        var color: Color {
            switch self {
            case .vocabulary: return LayRunaTheme.Purple.primary
            case .lesson: return LayRunaTheme.Purple.primaryLight
            case .game: return LayRunaTheme.Gold.primary
            case .cafe: return LayRunaTheme.Purple.primaryLight
            }
        }
    }
}

// MARK: - Goal Station View

struct GoalStationView: View {
    @StateObject private var viewModel = GoalStationViewModel()
    @State private var showPaceSelector = false
    @State private var showDetailedProgress = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            // Header
            HStack {
                Image(systemName: "target")
                    .foregroundColor(viewModel.currentPace.color)
                Text("goal.station.title".localized)
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                
                Spacer()
                
                Button {
                    showPaceSelector = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: viewModel.currentPace.icon)
                            .font(LayRunaTheme.Typography.caption(12))
                        Text(viewModel.currentPace.displayName)
                            .font(LayRunaTheme.Typography.caption(12))
                            .fontWeight(.medium)
                    }
                    .foregroundColor(viewModel.currentPace.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(viewModel.currentPace.color.opacity(0.15))
                    )
                }
            }
            
            // Weekly Progress Ring
            weeklyProgressSection
            
            // Today's Focus
            if viewModel.isRestDay {
                restDayCard
            } else {
                todaysFocusSection
            }
            
            // Motivational message
            motivationalMessage
        }
        .padding(LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Purple.surface.opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .stroke(viewModel.currentPace.color.opacity(0.2), lineWidth: 1)
                )
        )
        .sheet(isPresented: $showPaceSelector) {
            PaceSelectorSheet(
                currentPace: viewModel.currentPace,
                onSelect: { pace in
                    viewModel.setPace(pace)
                }
            )
        }
        .sheet(isPresented: $showDetailedProgress) {
            WeeklyProgressSheet(viewModel: viewModel)
        }
        .onAppear {
            viewModel.loadProgress()
        }
    }
    
    // MARK: - Weekly Progress Section
    
    private var weeklyProgressSection: some View {
        Button {
            showDetailedProgress = true
        } label: {
            HStack(spacing: LayRunaTheme.Spacing.md) {
                // Progress Ring
                ZStack {
                    Circle()
                        .stroke(LayRunaTheme.Purple.textMuted.opacity(0.2), lineWidth: 8)
                        .frame(width: 70, height: 70)
                    
                    Circle()
                        .trim(from: 0, to: viewModel.weeklyProgress)
                        .stroke(
                            LinearGradient(
                                colors: [viewModel.currentPace.color, viewModel.currentPace.color.opacity(0.6)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 8, lineCap: .round)
                        )
                        .frame(width: 70, height: 70)
                        .rotationEffect(.degrees(-90))
                    
                    VStack(spacing: 0) {
                        Text("\(viewModel.daysCompletedThisWeek)")
                            .font(LayRunaTheme.Typography.title(22))
                    .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        Text("/\(viewModel.currentPace.daysPerWeek)")
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                }
                
                // Week Stats
                VStack(alignment: .leading, spacing: 6) {
                    Text("goal.this_week".localized)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    
                    Text("goal.days_out_of".localized(with: ["completed": "\(viewModel.daysCompletedThisWeek)", "total": "\(viewModel.currentPace.daysPerWeek)"]))
                        .font(LayRunaTheme.Typography.caption(11))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    
                    // Day indicators (Mon–Sun)
                    HStack(spacing: 5) {
                        ForEach(0..<7, id: \.self) { day in
                            DayIndicator(
                                dayIndex: day,
                                isCompleted: viewModel.isDayCompleted(day),
                                isToday: viewModel.isToday(day),
                                isRestDay: viewModel.isRestDayIndex(day),
                                paceColor: viewModel.currentPace.color
                            )
                        }
                    }
                    
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.success)
                        Text("goal.words_this_week".localized.replacingOccurrences(of: "{count}", with: "\(viewModel.wordsLearnedThisWeek)"))
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textMuted)
            }
            .padding(LayRunaTheme.Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(LayRunaTheme.Purple.surface.opacity(0.6))
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Today's Focus Section
    
    private var todaysFocusSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            HStack {
                Text("goal.todays_focus".localized)
                    .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                
                Spacer()
                
                if viewModel.todayCompleted {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(LayRunaTheme.Purple.success)
                        Text("goal.complete".localized)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.success)
                    }
                }
            }
            
            VStack(spacing: 8) {
                ForEach(viewModel.todaysTasks) { task in
                    TaskRowView(
                        task: task,
                        progress: viewModel.taskProgress(for: task),
                        onTap: {
                            viewModel.handleTaskTap(task)
                        }
                    )
                }
            }
        }
    }
    
    // MARK: - Rest Day Card
    
    private var restDayCard: some View {
        VStack(spacing: LayRunaTheme.Spacing.md) {
            Image(systemName: "moon.stars.fill")
                .font(LayRunaTheme.Typography.title(28))
                .foregroundColor(.indigo)
            
            Text("goal.rest_day".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text("goals.rest_day_message".localized)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
            
            Text("goals.optional_light_review".localized)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textMuted)
                .italic()
        }
        .frame(maxWidth: .infinity)
        .padding(LayRunaTheme.Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                .fill(Color.indigo.opacity(0.1))
        )
    }
    
    // MARK: - Motivational Message
    
    private var motivationalMessage: some View {
        HStack(spacing: LayRunaTheme.Spacing.sm) {
            Image(systemName: viewModel.motivationalIcon)
                .foregroundColor(viewModel.currentPace.color)
            
            Text(viewModel.motivationalMessage)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .italic()
        }
    }
}

// MARK: - Day Indicator

struct DayIndicator: View {
    let dayIndex: Int
    let isCompleted: Bool
    let isToday: Bool
    let isRestDay: Bool
    let paceColor: Color
    
    private var dayLetters: [String] {
        [
            "day.letter_monday".localized,
            "day.letter_tuesday".localized,
            "day.letter_wednesday".localized,
            "day.letter_thursday".localized,
            "day.letter_friday".localized,
            "day.letter_saturday".localized,
            "day.letter_sunday".localized
        ]
    }
    
    var body: some View {
        VStack(spacing: 2) {
            Text(dayLetters[dayIndex])
                .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.semibold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .fixedSize()  // Prevent truncation
            
            ZStack {
                Circle()
                    .fill(backgroundColor)
                    .frame(width: 22, height: 22)
                
                if isCompleted {
                    Image(systemName: "checkmark")
                        .font(LayRunaTheme.Typography.caption(12))
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Purple.success)
                } else if isRestDay {
                    Image(systemName: "moon.fill")
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(.indigo.opacity(0.6))
                }
            }
            .overlay(
                Circle()
                    .stroke(isToday ? paceColor : Color.clear, lineWidth: 2)
            )
        }
    }
    
    private var backgroundColor: Color {
        if isCompleted {
            return LayRunaTheme.Purple.success.opacity(0.25)
        } else if isRestDay {
            return Color.indigo.opacity(0.2)
        } else {
            return LayRunaTheme.Purple.textMuted.opacity(0.15)
        }
    }
}

// MARK: - Task Row View

struct TaskRowView: View {
    let task: DailyTask
    let progress: Double
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: LayRunaTheme.Spacing.sm) {
                ZStack {
                    Circle()
                        .fill(task.type.color.opacity(0.2))
                        .frame(width: 32, height: 32)
                    
                    if progress >= 1.0 {
                        Image(systemName: "checkmark")
                            .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.bold)
                            .foregroundColor(task.type.color)
                    } else {
                        Image(systemName: task.type.icon)
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(task.type.color)
                    }
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.description)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(progress >= 1.0 ? LayRunaTheme.Purple.textSecondary : LayRunaTheme.Purple.textPrimary)
                        .strikethrough(progress >= 1.0)
                    
                    // Progress bar
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(LayRunaTheme.Purple.textMuted.opacity(0.12))
                                .frame(height: 4)
                            
                            RoundedRectangle(cornerRadius: 2)
                                .fill(task.type.color)
                                .frame(width: geometry.size.width * min(progress, 1.0), height: 4)
                        }
                    }
                    .frame(height: 4)
                }
                
                Spacer()
                
                if progress < 1.0 {
                    Image(systemName: "chevron.right")
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                }
            }
            .padding(LayRunaTheme.Spacing.sm)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.sm)
                    .fill(LayRunaTheme.Purple.surface.opacity(progress >= 1.0 ? 0.5 : 0.8))
            )
        }
        .buttonStyle(.plain)
        .disabled(progress >= 1.0)
    }
}

// MARK: - Pace Selector Sheet

struct PaceSelectorSheet: View {
    @Environment(\.dismiss) var dismiss
    let currentPace: LearningPace
    let onSelect: (LearningPace) -> Void
    
    var body: some View {
        NavigationView {
            ZStack {
                LayRunaTheme.Purple.backgroundDeep.ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Header
                        VStack(spacing: 8) {
                            Image(systemName: "figure.run")
                                .font(LayRunaTheme.Typography.display(32))
                                .foregroundColor(LayRunaTheme.Purple.primary)
                            
                            Text("goal.choose_pace".localized)
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                            
                            Text("goals.no_wrong_choice".localized)
                                .font(.subheadline)
                                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 20)
                        
                        // Pace Options
                        VStack(spacing: 16) {
                            ForEach(LearningPace.allCases, id: \.self) { pace in
                                PaceOptionCard(
                                    pace: pace,
                                    isSelected: currentPace == pace,
                                    onSelect: {
                                        onSelect(pace)
                                        dismiss()
                                    }
                                )
                            }
                        }
                        .padding(.horizontal)
                        
                        // Philosophy Note
                        VStack(spacing: 8) {
                            Text("goals.the_science".localized)
                                .font(.headline)
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                            
                            Text("goals.consistency_message".localized)
                                .font(.caption)
                                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding()
                        .background(LayRunaTheme.Purple.surface.opacity(0.8))
                        .cornerRadius(12)
                        .padding(.horizontal)
                        
                        Spacer().frame(height: 40)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("common.done".localized) { dismiss() }
                        .foregroundColor(LayRunaTheme.Purple.primary)
                }
            }
        }
    }
}

// MARK: - Pace Option Card

struct PaceOptionCard: View {
    let pace: LearningPace
    let isSelected: Bool
    let onSelect: () -> Void
    
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 16) {
                // Icon
                ZStack {
                    Circle()
                        .fill(pace.color.opacity(0.2))
                        .frame(width: 56, height: 56)
                    
                    Image(systemName: pace.icon)
                        .font(LayRunaTheme.Typography.title(24))
                        .foregroundColor(pace.color)
                }
                
                // Info
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(pace.displayName)
                            .font(.headline)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        
                        Text("• \(pace.description)")
                            .font(.caption)
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                    
                    Text(pace.tagline)
                        .font(.caption)
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    
                    // What you'll do
                    HStack(spacing: 12) {
                        ForEach(pace.dailyTasks.prefix(3)) { task in
                            HStack(spacing: 4) {
                                Image(systemName: task.type.icon)
                                    .font(LayRunaTheme.Typography.caption(12))
                                Text("\(task.target)")
                                    .font(LayRunaTheme.Typography.caption(12))
                            }
                            .foregroundColor(task.type.color.opacity(0.8))
                        }
                    }
                }
                
                Spacer()
                
                // Selection indicator
                ZStack {
                    Circle()
                        .stroke(isSelected ? pace.color : LayRunaTheme.Purple.textMuted.opacity(0.3), lineWidth: 2)
                        .frame(width: 24, height: 24)
                    
                    if isSelected {
                        Circle()
                            .fill(pace.color)
                            .frame(width: 16, height: 16)
                    }
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(LayRunaTheme.Purple.surface.opacity(isSelected ? 0.9 : 0.7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(isSelected ? pace.color : Color.clear, lineWidth: 2)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Weekly Progress Sheet

struct WeeklyProgressSheet: View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var viewModel: GoalStationViewModel
    
    var body: some View {
        NavigationView {
            ZStack {
                LayRunaTheme.Purple.backgroundDeep.ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Big Progress Ring
                        ZStack {
                            Circle()
                                .stroke(LayRunaTheme.Purple.textMuted.opacity(0.2), lineWidth: 16)
                                .frame(width: 180, height: 180)
                            
                            Circle()
                                .trim(from: 0, to: viewModel.weeklyProgress)
                                .stroke(
                                    LinearGradient(
                                        colors: [viewModel.currentPace.color, viewModel.currentPace.color.opacity(0.5)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    style: StrokeStyle(lineWidth: 16, lineCap: .round)
                                )
                                .frame(width: 180, height: 180)
                                .rotationEffect(.degrees(-90))
                            
                            VStack(spacing: 4) {
                                Text("\(Int(viewModel.weeklyProgress * 100))%")
                                    .font(LayRunaTheme.Typography.display(28))
                    .fontWeight(.bold)
                                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                
                                Text("goal.weekly_goal".localized)
                                    .font(.caption)
                                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                            }
                        }
                        .padding(.top, 20)
                        
                        // Day by Day
                        VStack(alignment: .leading, spacing: 12) {
                            Text("goal.this_week".localized)
                                .font(.headline)
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                            
                            HStack(spacing: 8) {
                                ForEach(0..<7, id: \.self) { day in
                                    VStack(spacing: 8) {
                                        Text(dayName(day))
                                            .font(.caption2)
                                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                        
                                        ZStack {
                                            Circle()
                                                .fill(dayBackgroundColor(day))
                                                .frame(width: 36, height: 36)
                                            
                                            if viewModel.isDayCompleted(day) {
                                                Image(systemName: "checkmark")
                                                    .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.bold)
                                                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                            } else if viewModel.isRestDayIndex(day) {
                                                Image(systemName: "moon.fill")
                                                    .font(LayRunaTheme.Typography.caption(12))
                                                    .foregroundColor(.indigo)
                                            }
                                        }
                                        .overlay(
                                            Circle()
                                                .stroke(viewModel.isToday(day) ? viewModel.currentPace.color : Color.clear, lineWidth: 2)
                                        )
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        .padding()
                        .background(LayRunaTheme.Purple.surface.opacity(0.8))
                        .cornerRadius(16)
                        .padding(.horizontal)
                        
                        // Stats
                        VStack(spacing: 16) {
                            StatRow(icon: "character.book.closed.fill", label: "goals.stat.words_this_week".localized, value: "\(viewModel.wordsLearnedThisWeek)", color: .purple)
                            StatRow(icon: "target", label: "goals.stat.weekly_target".localized, value: "goals.stat.words_count".localized(with: ["count": "\(viewModel.currentPace.weeklyVocabTarget)"]), color: .blue)
                            StatRow(icon: "gamecontroller.fill", label: "goals.stat.games_played".localized, value: "\(viewModel.gamesPlayedThisWeek)", color: .orange)
                            StatRow(icon: "cup.and.saucer.fill", label: "goals.stat.cafe_sessions".localized, value: "\(viewModel.cafeSessionsThisWeek)", color: .cyan)
                            StatRow(icon: "flame.fill", label: "goals.stat.current_streak".localized, value: "stats.days_count".localized(with: ["count": "\(viewModel.currentStreak)"]), color: .red)
                        }
                        .padding()
                        .background(LayRunaTheme.Purple.surface.opacity(0.8))
                        .cornerRadius(16)
                        .padding(.horizontal)
                        
                        // Healthy Habit Tip
                        VStack(spacing: 8) {
                            HStack {
                                Image(systemName: "heart.fill")
                                    .foregroundColor(.pink)
                                Text("goals.healthy_learning_tip".localized)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                            }
                            
                            Text(viewModel.healthyHabitTip)
                                .font(.caption)
                                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding()
                        .background(Color.pink.opacity(0.1))
                        .cornerRadius(12)
                        .padding(.horizontal)
                        
                        Spacer().frame(height: 40)
                    }
                }
            }
            .navigationTitle("goals.weekly_progress".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("common.done".localized) { dismiss() }
                        .foregroundColor(LayRunaTheme.Purple.primary)
                }
            }
        }
    }
    
    private func dayName(_ index: Int) -> String {
        ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][index]
    }
    
    private func dayBackgroundColor(_ day: Int) -> Color {
        if viewModel.isDayCompleted(day) {
            return viewModel.currentPace.color
        } else if viewModel.isRestDayIndex(day) {
            return Color.indigo.opacity(0.2)
        } else {
            return LayRunaTheme.Purple.textMuted.opacity(0.15)
        }
    }
}

// MARK: - Stat Row

struct StatRow: View {
    let icon: String
    let label: String
    let value: String
    let color: Color
    
    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(color)
                .frame(width: 24)
            
            Text(label)
                .font(.subheadline)
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
            
            Spacer()
            
            Text(value)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
        }
    }
}

// MARK: - View Model

@MainActor
class GoalStationViewModel: ObservableObject {
    @Published var currentPace: LearningPace = .steady
    @Published var daysCompletedThisWeek: Int = 0
    @Published var wordsLearnedThisWeek: Int = 0
    @Published var gamesPlayedThisWeek: Int = 0
    @Published var cafeSessionsThisWeek: Int = 0
    @Published var currentStreak: Int = 0
    @Published var completedDays: Set<Int> = []
    @Published var restDays: Set<Int> = [6] // Sunday default rest day
    @Published var todaysTasks: [DailyTask] = []
    @Published var taskCompletions: [String: Double] = [:]
    
    private let tracker = LearningTracker.shared
    private var cancellables = Set<AnyCancellable>()
    
    var weeklyProgress: Double {
        Double(daysCompletedThisWeek) / Double(currentPace.daysPerWeek)
    }
    
    var isRestDay: Bool {
        let today = currentDayOfWeek
        return restDays.contains(today) && !completedDays.contains(today)
    }
    
    var todayCompleted: Bool {
        completedDays.contains(currentDayOfWeek)
    }
    
    var currentDayOfWeek: Int {
        let weekday = Calendar.current.component(.weekday, from: Date())
        // Convert from Sunday=1 to Monday=0
        return (weekday + 5) % 7
    }
    
    var motivationalMessage: String {
        if todayCompleted {
            return "motivation.amazing_work".localized
        } else if isRestDay {
            return "motivation.rest_day".localized
        } else if daysCompletedThisWeek >= currentPace.daysPerWeek {
            return "motivation.weekly_complete".localized
        } else {
            let remaining = currentPace.daysPerWeek - daysCompletedThisWeek
            if remaining == 1 {
                return "motivation.days_remaining".localized.replacingOccurrences(of: "{count}", with: "\(remaining)")
            } else {
                return "motivation.days_remaining_plural".localized.replacingOccurrences(of: "{count}", with: "\(remaining)")
            }
        }
    }
    
    var motivationalIcon: String {
        if todayCompleted { return "star.fill" }
        else if isRestDay { return "moon.fill" }
        else { return "sparkles" }
    }
    
    var healthyHabitTip: String {
        let tips = [
            "Sleep is when your brain moves new words from short-term to long-term memory. Get 7-8 hours!",
            "Studying before bed is actually ideal - your brain processes it overnight.",
            "Spread your practice across the week. 3 x 10 min beats 1 x 30 min.",
            "Taking breaks isn't lazy - it's how memory consolidation works!",
            "Mix up your activities: flashcards, games, and conversations use different brain circuits.",
            "Rest days aren't optional - they're when real learning happens.",
            "Celebrating small wins releases dopamine, which helps memory formation!"
        ]
        return tips.randomElement() ?? tips[0]
    }
    
    init() {
        // Listen for progress updates from LearningTracker
        NotificationCenter.default.publisher(for: .learningProgressUpdated)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncWithTracker()
            }
            .store(in: &cancellables)
    }
    
    // MARK: - Day Helpers
    
    func isDayCompleted(_ dayIndex: Int) -> Bool {
        completedDays.contains(dayIndex)
    }
    
    func isToday(_ dayIndex: Int) -> Bool {
        dayIndex == currentDayOfWeek
    }
    
    func isRestDayIndex(_ dayIndex: Int) -> Bool {
        restDays.contains(dayIndex)
    }
    
    func taskProgress(for task: DailyTask) -> Double {
        // Get real-time progress from LearningTracker
        switch task.type {
        case .vocabulary:
            return tracker.progress(forWords: task.target)
        case .lesson:
            return tracker.progress(forLessons: task.target)
        case .game:
            return tracker.progress(forGames: task.target)
        case .cafe:
            return tracker.progress(forCafe: task.target)
        }
    }
    
    // MARK: - Load/Save
    
    func loadProgress() {
        // Load pace
        if let paceString = UserDefaults.standard.string(forKey: "goal_station_pace"),
           let pace = LearningPace(rawValue: paceString) {
            currentPace = pace
        }
        
        // Load rest days preference
        if let restDayArray = UserDefaults.standard.array(forKey: "goal_station_rest_days") as? [Int] {
            restDays = Set(restDayArray)
        }
        
        // Load this week's completed days (saved checkmarks)
        let weekKey = currentWeekKey()
        if let data = UserDefaults.standard.dictionary(forKey: weekKey) {
            if let days = data["completedDays"] as? [Int] {
                completedDays = Set(days)
                daysCompletedThisWeek = completedDays.count
            }
        }
        
        // Repair calendar from streak if daily files were missing (legacy / first install)
        reconcileStudyCalendarWithStreak()
        
        // Backfill: any day with study activity counts (same as streak), not all three tasks
        backfillCompletedDaysFromDailyData()
        
        // Load streak so display matches streak storage
        currentStreak = UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
        
        // Set today's tasks based on pace
        todaysTasks = currentPace.dailyTasks
        
        // Sync with LearningTracker for real-time data
        syncWithTracker()
    }
    
    /// Sync with LearningTracker for real-time progress
    private func syncWithTracker() {
        wordsLearnedThisWeek = tracker.weeklyWordsStudied
        gamesPlayedThisWeek = tracker.weeklyGamesPlayed
        cafeSessionsThisWeek = tracker.weeklyCafeSessions
        currentStreak = tracker.currentStreak
        
        // Backfill so we don't miss a day (e.g. user completed yesterday but app wasn't on Goal Station)
        backfillCompletedDaysFromDailyData()
        // Mark today complete if current tasks are done
        checkDayCompletion()
        
        print("🔄 GoalStation synced: \(wordsLearnedThisWeek) words, \(gamesPlayedThisWeek) games, \(cafeSessionsThisWeek) cafés, \(tracker.weeklyLessonsCompleted) lessons, completedDays: \(completedDays)")
    }
    
    /// Merge streak-consecutive days into the study calendar (fixes empty week when daily keys were never written).
    private func reconcileStudyCalendarWithStreak() {
        let streak = UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
        guard streak > 0,
              let lastStr = UserDefaults.standard.string(forKey: "last_study_date"),
              !lastStr.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard var d = formatter.date(from: lastStr) else { return }
        var dates = Set(UserDefaults.standard.stringArray(forKey: "LayRuna_study_calendar_dates") ?? [])
        for _ in 0..<streak {
            dates.insert(formatter.string(from: d))
            guard let prev = Calendar.current.date(byAdding: .day, value: -1, to: d) else { break }
            d = prev
        }
        UserDefaults.standard.set(Array(dates).sorted(), forKey: "LayRuna_study_calendar_dates")
    }
    
    /// Rebuild completed days from any study activity (words, games, OR café) — aligns with streak / home.
    private func backfillCompletedDaysFromDailyData() {
        let calendar = Calendar.current
        let studyDates = Set(UserDefaults.standard.stringArray(forKey: "LayRuna_study_calendar_dates") ?? [])
        
        // Monday = 0 .. Sunday = 6; get start of current week (Monday)
        let today = Date()
        let weekday = calendar.component(.weekday, from: today) // 1=Sun, 2=Mon, ..., 7=Sat
        let daysFromMonday = (weekday + 5) % 7
        guard let monday = calendar.date(byAdding: .day, value: -daysFromMonday, to: today) else { return }
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        
        for dayIndex in 0..<7 {
            guard let date = calendar.date(byAdding: .day, value: dayIndex, to: monday) else { continue }
            // Don't mark future days
            if date > today { continue }
            let dateKey = formatter.string(from: date)
            
            var hadActivity = studyDates.contains(dateKey)
            if !hadActivity {
                let storageKey = "learning_tracker_\(dateKey)"
                if let data = UserDefaults.standard.dictionary(forKey: storageKey) {
                    let words = data["words"] as? Int ?? 0
                    let games = data["games"] as? Int ?? 0
                    let cafe = data["cafe"] as? Int ?? 0
                    let lessons = data["lessons"] as? Int ?? 0
                    hadActivity = words > 0 || games > 0 || cafe > 0 || lessons > 0
                }
            }
            
            if hadActivity, !completedDays.contains(dayIndex) {
                completedDays.insert(dayIndex)
                daysCompletedThisWeek = completedDays.count
                saveProgress()
                print("✅ Goal Station backfilled day \(dayIndex) (\(dateKey)) — study activity")
            }
        }
    }
    
    func setPace(_ pace: LearningPace) {
        currentPace = pace
        UserDefaults.standard.set(pace.rawValue, forKey: "goal_station_pace")
        Task { await LayRunaAuthService.shared.saveStudyPreferences(learningPace: pace.rawValue) }
        todaysTasks = pace.dailyTasks
        
        // Update rest days based on pace
        switch pace {
        case .casual:
            restDays = Set([2, 4, 6]) // Wed, Fri, Sun
        case .steady:
            restDays = Set([3, 6]) // Thu, Sun
        case .intensive:
            restDays = Set([6]) // Just Sunday
        }
        UserDefaults.standard.set(Array(restDays), forKey: "goal_station_rest_days")
    }
    
    func handleTaskTap(_ task: DailyTask) {
        // This would navigate to the appropriate section
        print("📌 Task tapped: \(task.description)")
        // Navigation would be handled by the parent view
    }
    
    private func checkDayCompletion() {
        let today = currentDayOfWeek
        
        let allTasksComplete = todaysTasks.allSatisfy { task in
            taskProgress(for: task) >= 1.0
        }
        // Match streak: any study today counts as a "green" day on the week strip
        let anyActivity = tracker.todaysWordsStudied > 0 || tracker.todaysGamesPlayed > 0 || tracker.todaysCafeSessions > 0 || tracker.todaysLessonsCompleted > 0
        
        if (anyActivity || allTasksComplete) && !completedDays.contains(today) {
            completedDays.insert(today)
            daysCompletedThisWeek = completedDays.count
            saveProgress()
            print("✅ Day \(today) marked complete (activity=\(anyActivity), allTasks=\(allTasksComplete))")
        }
    }
    
    private func saveProgress() {
        let weekKey = currentWeekKey()
        let data: [String: Any] = [
            "completedDays": Array(completedDays)
        ]
        UserDefaults.standard.set(data, forKey: weekKey)
    }
    
    private func currentWeekKey() -> String {
        let calendar = Calendar.current
        let week = calendar.component(.weekOfYear, from: Date())
        let year = calendar.component(.year, from: Date())
        return "goal_station_week_\(year)_\(week)"
    }
}

#Preview {
    ZStack {
        LayRunaTheme.Purple.backgroundDeep.ignoresSafeArea()
        GoalStationView()
            .padding()
    }
}
