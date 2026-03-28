//
//  LocalProgressStore.swift
//  LayRuna
//
//  Single place for progress-related UserDefaults: layer progress, streaks, XP, game progress, learning tracker.
//

import Foundation

enum LocalProgressStore {
    private static let defaults = UserDefaults.standard
    
    // MARK: - Layer progress
    static func layerProgress(_ layerCode: String) -> Double {
        defaults.double(forKey: "layer_progress_\(layerCode)")
    }
    static func setLayerProgress(_ layerCode: String, _ value: Double) {
        defaults.set(value, forKey: "layer_progress_\(layerCode)")
    }
    
    static func layerCardIndex(_ layerCode: String) -> Int {
        defaults.integer(forKey: "layer_cardIndex_\(layerCode)")
    }
    static func setLayerCardIndex(_ layerCode: String, _ value: Int) {
        defaults.set(value, forKey: "layer_cardIndex_\(layerCode)")
    }
    
    static func layerStrugglingWords(_ layerCode: String) -> [String] {
        (defaults.array(forKey: "layer_struggling_\(layerCode)") as? [String]) ?? []
    }
    static func setLayerStrugglingWords(_ layerCode: String, _ value: [String]) {
        defaults.set(value, forKey: "layer_struggling_\(layerCode)")
    }
    
    // MARK: - Café completion
    static func cafeCompleted(_ layerCode: String) -> Bool {
        defaults.bool(forKey: "cafe_completed_\(layerCode)") ||
        defaults.bool(forKey: "cafe_completed_\(layerCode.lowercased())")
    }
    static func setCafeCompleted(_ layerCode: String, _ value: Bool) {
        defaults.set(value, forKey: "cafe_completed_\(layerCode)")
        defaults.set(value, forKey: "cafe_completed_\(layerCode.lowercased())")
    }

    // MARK: - Classroom lesson completion
    static func lessonCompleted(_ layerCode: String) -> Bool {
        defaults.bool(forKey: "lesson_completed_\(layerCode)") ||
        defaults.bool(forKey: "lesson_completed_\(layerCode.lowercased())")
    }
    static func setLessonCompleted(_ layerCode: String, _ value: Bool) {
        defaults.set(value, forKey: "lesson_completed_\(layerCode)")
        defaults.set(value, forKey: "lesson_completed_\(layerCode.lowercased())")
    }
    
    // MARK: - XP & streak
    static var totalXP: Int {
        get { defaults.integer(forKey: "LayRuna_total_xp") }
        set { defaults.set(newValue, forKey: "LayRuna_total_xp") }
    }
    static var streakDays: Int {
        get { defaults.integer(forKey: "LayRuna_streak_days") }
        set { defaults.set(newValue, forKey: "LayRuna_streak_days") }
    }
    static var lastActivityDate: Date? {
        get { defaults.object(forKey: "LayRuna_last_activity") as? Date }
        set { defaults.set(newValue, forKey: "LayRuna_last_activity") }
    }
    static var lastCompletedLayerCode: String? {
        get { defaults.string(forKey: "LayRuna_last_completed_layer") }
        set { defaults.set(newValue, forKey: "LayRuna_last_completed_layer") }
    }
    
    // MARK: - Layer accuracy (for persistence)
    static func layerAccuracy(_ layerCode: String) -> Double {
        defaults.double(forKey: "layer_accuracy_\(layerCode)")
    }
    static func setLayerAccuracy(_ layerCode: String, _ value: Double) {
        defaults.set(value, forKey: "layer_accuracy_\(layerCode)")
    }
    
    static func synchronize() {
        defaults.synchronize()
    }
    
    // MARK: - Game progress (GameProgressManager)
    static var gameTotalXP: Int {
        get { defaults.integer(forKey: "game_total_xp") }
        set { defaults.set(newValue, forKey: "game_total_xp") }
    }
    static var gameCurrentStreak: Int {
        get { defaults.integer(forKey: "game_current_streak") }
        set { defaults.set(newValue, forKey: "game_current_streak") }
    }
    static var gameLongestStreak: Int {
        get { defaults.integer(forKey: "game_longest_streak") }
        set { defaults.set(newValue, forKey: "game_longest_streak") }
    }
    static var gameGamesPlayedToday: Int {
        get { defaults.integer(forKey: "game_games_today") }
        set { defaults.set(newValue, forKey: "game_games_today") }
    }
    static var gameTotalStars: Int {
        get { defaults.integer(forKey: "game_total_stars") }
        set { defaults.set(newValue, forKey: "game_total_stars") }
    }
    static var gameLastPlayedDate: Date? {
        get { defaults.object(forKey: "game_last_played") as? Date }
        set { defaults.set(newValue, forKey: "game_last_played") }
    }
    static var gameUnlockedLevels: Set<Int> {
        get {
            guard let data = defaults.data(forKey: "game_unlocked_levels"),
                  let levels = try? JSONDecoder().decode(Set<Int>.self, from: data) else { return [1] }
            return levels
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "game_unlocked_levels")
            }
        }
    }
    static var gameLevelStars: [String: Int] {
        get {
            guard let data = defaults.data(forKey: "game_level_stars"),
                  let stars = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
            return stars
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "game_level_stars")
            }
        }
    }
    static var gameHighScores: [String: Int] {
        get {
            guard let data = defaults.data(forKey: "game_high_scores"),
                  let scores = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
            return scores
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "game_high_scores")
            }
        }
    }
}
