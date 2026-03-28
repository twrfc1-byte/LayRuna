//
//  LearningTracker.swift
//  LayRuna
//
//  Central tracking service for all learning activities
//  Connects: Flashcards, Games, Café conversations → Goal Station
//
//  INTEGRATION POINTS:
//  1. LayerStudyViewModel → call recordWordsStudied() when cards completed
//  2. GameProgressManager → already calls recordGamePlayed() 
//  3. CafeConversationViewModel → call recordCafeSession() when conversation ends
//

import Foundation
import Combine

@MainActor
class LearningTracker: ObservableObject {
    static let shared = LearningTracker()
    
    // MARK: - Published Properties
    
    @Published var todaysWordsStudied: Int = 0
    @Published var todaysGamesPlayed: Int = 0
    @Published var todaysCafeSessions: Int = 0
    @Published var todaysLessonsCompleted: Int = 0
    @Published var todaysStudyMinutes: Int = 0
    
    @Published var weeklyWordsStudied: Int = 0
    @Published var weeklyGamesPlayed: Int = 0
    @Published var weeklyCafeSessions: Int = 0
    @Published var weeklyLessonsCompleted: Int = 0
    
    @Published var totalWordsLearned: Int = 0
    @Published var currentStreak: Int = 0
    @Published var totalStudyMinutes: Int = 0  // NEW: Track total study time
    
    // MARK: - Private Properties
    
    private var studyStartTime: Date?
    private var cancellables = Set<AnyCancellable>()
    
    // MARK: - Keys
    
    private var todayKey: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
    
    private var weekKey: String {
        let calendar = Calendar.current
        let week = calendar.component(.weekOfYear, from: Date())
        let year = calendar.component(.year, from: Date())
        return "\(year)-W\(week)"
    }
    
    // MARK: - Initialization
    
    private init() {
        loadTodaysProgress()
        loadWeeklyProgress()
        loadTotalProgress()
        
        print("📊 LearningTracker initialized")
        print("   Today: \(todaysWordsStudied) words, \(todaysGamesPlayed) games, \(todaysCafeSessions) cafés, \(todaysLessonsCompleted) lessons")
    }
    
    // MARK: - Recording Methods
    
    /// Call when user completes flashcard(s) in study session
    /// - Parameter count: Number of words studied/reviewed
    func recordWordsStudied(_ count: Int) {
        todaysWordsStudied += count
        weeklyWordsStudied += count
        totalWordsLearned += count
        
        saveTodaysProgress()
        saveWeeklyProgress()
        saveTotalProgress()
        updateStreak()
        
        // Notify Goal Station so streak and stats refresh
        NotificationCenter.default.post(
            name: .learningProgressUpdated,
            object: nil,
            userInfo: ["type": "words", "count": count]
        )
        
        print("📚 Recorded \(count) words studied (today: \(todaysWordsStudied))")
    }
    
    /// Call when user completes a game
    func recordGamePlayed() {
        todaysGamesPlayed += 1
        weeklyGamesPlayed += 1
        
        saveTodaysProgress()
        saveWeeklyProgress()
        updateStreak()
        
        NotificationCenter.default.post(
            name: .learningProgressUpdated,
            object: nil,
            userInfo: ["type": "game", "count": 1]
        )
        
        print("🎮 Recorded game played (today: \(todaysGamesPlayed))")
    }
    
    /// Call when user completes a café conversation session
    /// - Parameter wordsUsed: Number of target vocabulary words used in conversation
    func recordCafeSession(wordsUsed: Int = 0) {
        todaysCafeSessions += 1
        weeklyCafeSessions += 1
        
        // Café conversations also count toward words
        if wordsUsed > 0 {
            recordWordsStudied(wordsUsed)
        }
        
        saveTodaysProgress()
        saveWeeklyProgress()
        updateStreak()
        
        NotificationCenter.default.post(
            name: .learningProgressUpdated,
            object: nil,
            userInfo: ["type": "cafe", "count": 1]
        )
        
        print("☕ Recorded café session (today: \(todaysCafeSessions))")
    }

    /// Call when user completes a classroom lesson.
    func recordLessonCompleted() {
        todaysLessonsCompleted += 1
        weeklyLessonsCompleted += 1

        saveTodaysProgress()
        saveWeeklyProgress()
        updateStreak()

        NotificationCenter.default.post(
            name: .learningProgressUpdated,
            object: nil,
            userInfo: ["type": "lesson", "count": 1]
        )

        print("📘 Recorded lesson completed (today: \(todaysLessonsCompleted))")
    }
    
    /// Call when user starts a study session (for time tracking)
    func startStudySession() {
        studyStartTime = Date()
        print("⏱️ Study session started")
    }
    
    /// Call when user ends a study session
    func endStudySession() {
        guard let startTime = studyStartTime else { return }
        
        let minutes = Int(Date().timeIntervalSince(startTime) / 60)
        let actualMinutes = max(minutes, 1) // At least 1 minute
        
        todaysStudyMinutes += actualMinutes
        totalStudyMinutes += actualMinutes  // NEW: Accumulate total
        
        saveTodaysProgress()
        saveTotalProgress()  // NEW: Save total minutes
        studyStartTime = nil
        
        print("⏱️ Study session ended: \(minutes) minutes (total: \(totalStudyMinutes))")
    }
    
    /// Call to check and update streak
    func updateStreak() {
        let lastStudyDate = UserDefaults.standard.string(forKey: "last_study_date") ?? ""
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let yesterdayKey = formatDate(yesterday)
        
        if lastStudyDate == yesterdayKey {
            // Studied yesterday, streak continues
            currentStreak = UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
        } else if lastStudyDate != todayKey {
            // Didn't study yesterday and not today yet - check if streak should reset
            if lastStudyDate != todayKey && lastStudyDate != yesterdayKey {
                currentStreak = 0
                UserDefaults.standard.set(0, forKey: "LayRuna_streak_days")
            }
        }
        
        // Mark today as studied if we have any activity
        if todaysWordsStudied > 0 || todaysGamesPlayed > 0 || todaysCafeSessions > 0 || todaysLessonsCompleted > 0 {
            if lastStudyDate != todayKey {
                // First activity today - increment streak
                currentStreak += 1
                UserDefaults.standard.set(currentStreak, forKey: "LayRuna_streak_days")
                UserDefaults.standard.set(todayKey, forKey: "last_study_date")
                print("🔥 Streak updated: \(currentStreak) days")
                // Haptic on streak milestones (3, 7, 14, 30 days)
                if [3, 7, 14, 30].contains(currentStreak) {
                    HapticHelper.streakMilestone()
                }
            }
        }
    }
    
    // MARK: - Query Methods
    
    /// Check if user has completed their daily goal
    func isDailyGoalComplete(wordsTarget: Int, gamesTarget: Int, cafeTarget: Int) -> Bool {
        return todaysWordsStudied >= wordsTarget &&
               todaysGamesPlayed >= gamesTarget &&
               todaysCafeSessions >= cafeTarget
    }
    
    /// Reset today's progress (e.g. when user first enters app after onboarding so they don't see stale counts)
    func resetTodaysProgress() {
        todaysWordsStudied = 0
        todaysGamesPlayed = 0
        todaysCafeSessions = 0
        todaysLessonsCompleted = 0
        todaysStudyMinutes = 0
        saveTodaysProgress()
        // Reload weekly so display is consistent (weekly is derived from daily saves)
        loadWeeklyProgress()
        print("📊 LearningTracker: reset today's progress (first time after placement)")
    }
    
    /// Get progress toward a specific task (0.0 to 1.0)
    func progress(forWords target: Int) -> Double {
        guard target > 0 else { return 1.0 }
        return min(Double(todaysWordsStudied) / Double(target), 1.0)
    }
    
    func progress(forGames target: Int) -> Double {
        guard target > 0 else { return 1.0 }
        return min(Double(todaysGamesPlayed) / Double(target), 1.0)
    }
    
    func progress(forCafe target: Int) -> Double {
        guard target > 0 else { return 1.0 }
        return min(Double(todaysCafeSessions) / Double(target), 1.0)
    }

    func progress(forLessons target: Int) -> Double {
        guard target > 0 else { return 1.0 }
        return min(Double(todaysLessonsCompleted) / Double(target), 1.0)
    }
    
    // MARK: - Persistence
    
    private func loadTodaysProgress() {
        let key = "learning_tracker_\(todayKey)"
        if let data = UserDefaults.standard.dictionary(forKey: key) {
            todaysWordsStudied = data["words"] as? Int ?? 0
            todaysGamesPlayed = data["games"] as? Int ?? 0
            todaysCafeSessions = data["cafe"] as? Int ?? 0
            todaysLessonsCompleted = data["lessons"] as? Int ?? 0
            todaysStudyMinutes = data["minutes"] as? Int ?? 0
        } else {
            // New day - reset daily counters
            todaysWordsStudied = 0
            todaysGamesPlayed = 0
            todaysCafeSessions = 0
            todaysLessonsCompleted = 0
            todaysStudyMinutes = 0
        }
    }
    
    private func saveTodaysProgress() {
        let key = "learning_tracker_\(todayKey)"
        let data: [String: Int] = [
            "words": todaysWordsStudied,
            "games": todaysGamesPlayed,
            "cafe": todaysCafeSessions,
            "lessons": todaysLessonsCompleted,
            "minutes": todaysStudyMinutes
        ]
        UserDefaults.standard.set(data, forKey: key)
        
        // Calendar of days with any study (aligns Goal Station week rings with streak)
        recordStudyDayIfActive()
        
        // Also update streak
        updateStreak()
    }
    
    /// Persist yyyy-MM-dd whenever the user has any learning activity (matches streak semantics).
    private func recordStudyDayIfActive() {
        guard todaysWordsStudied > 0 || todaysGamesPlayed > 0 || todaysCafeSessions > 0 || todaysLessonsCompleted > 0 else { return }
        var dates = Set(UserDefaults.standard.stringArray(forKey: "LayRuna_study_calendar_dates") ?? [])
        dates.insert(todayKey)
        // Cap stored history (~4 months) to avoid unbounded growth
        let sorted = dates.sorted()
        if sorted.count > 120 {
            dates = Set(sorted.suffix(120))
        }
        UserDefaults.standard.set(Array(dates).sorted(), forKey: "LayRuna_study_calendar_dates")
    }
    
    private func loadWeeklyProgress() {
        let key = "learning_tracker_week_\(weekKey)"
        if let data = UserDefaults.standard.dictionary(forKey: key) {
            weeklyWordsStudied = data["words"] as? Int ?? 0
            weeklyGamesPlayed = data["games"] as? Int ?? 0
            weeklyCafeSessions = data["cafe"] as? Int ?? 0
            weeklyLessonsCompleted = data["lessons"] as? Int ?? 0
        }
    }
    
    private func saveWeeklyProgress() {
        let key = "learning_tracker_week_\(weekKey)"
        let data: [String: Int] = [
            "words": weeklyWordsStudied,
            "games": weeklyGamesPlayed,
            "cafe": weeklyCafeSessions,
            "lessons": weeklyLessonsCompleted
        ]
        UserDefaults.standard.set(data, forKey: key)
    }
    
    private func loadTotalProgress() {
        totalWordsLearned = UserDefaults.standard.integer(forKey: "learning_tracker_total_words")
        currentStreak = UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
        totalStudyMinutes = UserDefaults.standard.integer(forKey: "total_study_minutes")  // NEW: Load total minutes
    }
    
    private func saveTotalProgress() {
        UserDefaults.standard.set(totalWordsLearned, forKey: "learning_tracker_total_words")
        UserDefaults.standard.set(totalStudyMinutes, forKey: "total_study_minutes")  // NEW: Save total minutes
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    
    // MARK: - Debug
    
    func debugPrintStatus() {
        print("""
        📊 LearningTracker Status:
           Today: \(todaysWordsStudied) words, \(todaysGamesPlayed) games, \(todaysCafeSessions) cafés, \(todaysStudyMinutes) min
           Week: \(weeklyWordsStudied) words, \(weeklyGamesPlayed) games, \(weeklyCafeSessions) cafés, \(weeklyLessonsCompleted) lessons
           Total: \(totalWordsLearned) words learned
           Streak: \(currentStreak) days
        """)
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let learningProgressUpdated = Notification.Name("learningProgressUpdated")
}

// MARK: - Integration Examples
/*
 
 HOW TO INTEGRATE:
 
 1. In LayerStudyViewModel, when a card is completed:
    ```
    LearningTracker.shared.recordWordsStudied(1)
    ```
 
 2. In GameProgressManager.completeLevel(), it already tracks games.
    Add this line:
    ```
    LearningTracker.shared.recordGamePlayed()
    ```
 
 3. In CafeConversationViewModel, when conversation ends:
    ```
    LearningTracker.shared.recordCafeSession(wordsUsed: wordsUsedInConversation.count)
    ```
 
 4. Goal Station listens for .learningProgressUpdated notifications
    to update UI in real-time.
 
*/
