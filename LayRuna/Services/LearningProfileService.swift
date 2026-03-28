//
//  LearningProfileService.swift
//  LayRuna
//
//  Aggregates progress from layers, decks, café, and games. Exposes recommended next activities for Today / Learning Path.
//  Phase 1: Next Best Action (single action + reason) and Today's Plan (3–5 actions, persisted).
//

import Foundation
import SwiftUI
import Combine

// MARK: - Next Best Action (single recommendation + reason)

struct NextBestAction: Identifiable {
    let id = UUID()
    let action: String
    let reason: String
}

// MARK: - Recommended Activity

enum RecommendedActivity: Identifiable {
    case studyLayer(layerCode: String, layerName: String, progress: Double, reason: String)
    case playGame(gameName: String, subtitle: String, reason: String)
    case cafeSession(layerCode: String?, subtitle: String, reason: String)
    
    var id: String {
        switch self {
        case .studyLayer(let code, _, _, _): return "study-\(code)"
        case .playGame(let name, _, _): return "game-\(name)"
        case .cafeSession(let code, _, _): return "cafe-\(code ?? "any")"
        }
    }
    
    var title: String {
        switch self {
        case .studyLayer(_, let name, _, _): return name
        case .playGame(let name, _, _): return name
        case .cafeSession(_, _, _): return "learning_path.cafe_conversation".localized
        }
    }
    
    var subtitle: String {
        switch self {
        case .studyLayer(_, _, let p, _): return "learning_path.percent_complete".localized(with: ["percent": "\(Int(p * 100))"])
        case .playGame(_, let sub, _): return sub
        case .cafeSession(_, let sub, _): return sub
        }
    }
    
    /// Short "why" line for this recommendation (shown under subtitle on home).
    var reason: String {
        switch self {
        case .studyLayer(_, _, _, let r): return r
        case .playGame(_, _, let r): return r
        case .cafeSession(_, _, let r): return r
        }
    }
    
    var iconName: String {
        switch self {
        case .studyLayer: return "book.fill"
        case .playGame: return "gamecontroller.fill"
        case .cafeSession: return "cup.and.saucer.fill"
        }
    }
}

// MARK: - Learning Profile Service

private let todaysPlanKey = "LayRuna_todays_plan"
private let todaysPlanDateKey = "LayRuna_todays_plan_date"

@MainActor
final class LearningProfileService: ObservableObject {
    static let shared = LearningProfileService()
    
    @Published private(set) var recommendedNextActivities: [RecommendedActivity] = []
    @Published private(set) var layerProgress: [String: Double] = [:]
    @Published private(set) var nextLayerToStudy: (code: String, name: String)?
    /// Single "next best" action with a short reason (from layer progress, weak areas, streak, etc.).
    @Published private(set) var nextBestAction: NextBestAction?
    /// Today's plan: 3–5 concrete actions, persisted per day in UserDefaults.
    @Published private(set) var todayPlan: [String] = []
    /// Weak spots: layers that contain words you marked hard (for "Fix your #1 weakness" link).
    @Published private(set) var weakLayerNames: [(code: String, name: String)] = []
    /// The actual words you said were hard (from DrillWordStore) — weak spots = these words.
    @Published private(set) var weakSpotsWords: [(targetWord: String, baseWord: String, layerName: String)] = []
    
    private init() {}
    
    /// Call after progress changes to refresh recommendations, next best action, and today's plan.
    func refresh() {
        loadLayerProgress()
        loadWeakSpots()
        buildRecommendations()
        buildNextBestAction()
        buildAndPersistTodayPlan()
    }
    
    private func loadLayerProgress() {
        var progress: [String: Double] = [:]
        for code in LayerMethodCurriculum.allLayerCodes {
            progress[code] = LocalProgressStore.layerProgress(code)
        }
        layerProgress = progress
        
        // Next layer: first with progress < 0.9, in curriculum order
        for code in LayerMethodCurriculum.allLayerCodes {
            let p = progress[code] ?? 0
            if p < 0.9 {
                let name = LayerMethodCurriculum.localizedLayerName(for: code)
                nextLayerToStudy = (code, name)
                return
            }
        }
        nextLayerToStudy = nil
    }
    
    /// Weak spots = words the user said were hard (from DrillWordStore). Layers with those words become "weak layers" for targeting.
    private func loadWeakSpots() {
        let pairs = DrillWordStore.shared.pairs
        weakSpotsWords = pairs.map { p in
            (targetWord: p.back, baseWord: p.front, layerName: LayerMethodCurriculum.localizedLayerName(for: p.layerCode))
        }
        var layerSet: Set<String> = []
        var weak: [(code: String, name: String)] = []
        for p in pairs {
            if layerSet.insert(p.layerCode).inserted {
                weak.append((p.layerCode, LayerMethodCurriculum.localizedLayerName(for: p.layerCode)))
            }
        }
        weakLayerNames = weak.sorted { ($0.code.localizedStandardCompare($1.code) == .orderedAscending) }
    }
    
    private func buildRecommendations() {
        var list: [RecommendedActivity] = []
        let tracker = LearningTracker.shared
        let gameManager = GameProgressManager.shared
        
        // 1) If we have a weak layer, recommend it first (so "Next best action" tap goes to the right place)
        if let firstWeak = weakLayerNames.first {
            let p = layerProgress[firstWeak.code] ?? 0
            list.append(.studyLayer(
                layerCode: firstWeak.code,
                layerName: firstWeak.name,
                progress: p,
                reason: "learning_path.reason.fix_weakness".localized(with: ["name": firstWeak.name])
            ))
        }
        // 2) Next layer to study (if different from weak or no weak)
        if let next = nextLayerToStudy, weakLayerNames.first(where: { $0.code == next.code }) == nil {
            let p = layerProgress[next.code] ?? 0
            let reason = p < 0.1
                ? "learning_path.reason.start_layer".localized(with: ["name": next.name])
                : "learning_path.reason.percent_layer".localized(with: ["percent": "\(Int(p * 100))", "name": next.name])
            list.append(.studyLayer(layerCode: next.code, layerName: next.name, progress: p, reason: reason))
        }
        
        // 3) Recommend a game if they haven't played today (or played few)
        if tracker.todaysGamesPlayed < 2 {
            list.append(.playGame(
                gameName: "learning_path.speed_round".localized,
                subtitle: gameManager.gamesPlayedToday > 0 ? "learning_path.play_again".localized : "learning_path.play_first_game_today".localized,
                reason: "learning_path.reason.play_today".localized
            ))
        }
        
        // 4) Recommend café if they haven't had a session today
        if tracker.todaysCafeSessions < 1 {
            let layerHint = nextLayerToStudy.map { "learning_path.practice_layer".localized(with: ["name": $0.name]) } ?? "learning_path.practice_conversation".localized
            list.append(.cafeSession(layerCode: nextLayerToStudy?.code, subtitle: layerHint, reason: "learning_path.reason.cafe_today".localized))
        }
        
        recommendedNextActivities = list
    }
    
    // MARK: - Next Best Action (single action + reason)
    
    private func buildNextBestAction() {
        let tracker = LearningTracker.shared
        let tutorMemory = TutorMemoryService.shared.memory
        
        // 0) Weak spot (v1): prefer "Fix your #1 weakness" when we have a weak layer
        if let firstWeak = weakLayerNames.first {
            nextBestAction = NextBestAction(
                action: "learning_path.study_layer".localized(with: ["name": firstWeak.name]),
                reason: "learning_path.reason.fix_weakness".localized(with: ["name": firstWeak.name])
            )
            return
        }
        
        // 1) Next layer to study (with progress-based reason)
        if let next = nextLayerToStudy {
            let p = layerProgress[next.code] ?? 0
            let percent = Int(p * 100)
            if percent < 90 {
                let reason = p < 0.1
                    ? "learning_path.reason.start_layer".localized(with: ["name": next.name])
                    : "learning_path.reason.percent_layer".localized(with: ["percent": "\(percent)", "name": next.name])
                nextBestAction = NextBestAction(
                    action: "learning_path.study_layer".localized(with: ["name": next.name]),
                    reason: reason
                )
                return
            }
        }
        
        // 2) Tutor weak areas (if any) → suggest café to practice
        if !tutorMemory.weakAreas.isEmpty {
            let area = tutorMemory.weakAreas.prefix(2).joined(separator: ", ")
            nextBestAction = NextBestAction(
                action: "learning_path.cafe_conversation".localized,
                reason: "learning_path.reason.weak_areas".localized(with: ["areas": area])
            )
            return
        }
        
        // 3) No game today → suggest game
        if tracker.todaysGamesPlayed < 1 {
            nextBestAction = NextBestAction(
                action: "learning_path.play_game".localized,
                reason: "learning_path.reason.play_today".localized
            )
            return
        }
        
        // 4) No café today → suggest café
        if tracker.todaysCafeSessions < 1 {
            nextBestAction = NextBestAction(
                action: "learning_path.cafe_conversation".localized,
                reason: "learning_path.reason.cafe_today".localized
            )
            return
        }
        
        // 5) Default: continue with next layer or “keep it up”
        if let next = nextLayerToStudy {
            nextBestAction = NextBestAction(
                action: "learning_path.study_layer".localized(with: ["name": next.name]),
                reason: "learning_path.reason.continue".localized
            )
        } else {
            nextBestAction = NextBestAction(
                action: "learning_path.review_any".localized,
                reason: "learning_path.reason.keep_streak".localized
            )
        }
    }
    
    // MARK: - Today's Plan (3–5 actions, persisted per day)
    
    private func buildAndPersistTodayPlan() {
        let defaults = UserDefaults.standard
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        let storedDate = defaults.string(forKey: todaysPlanDateKey)
        
        if storedDate == today, let stored = defaults.array(forKey: todaysPlanKey) as? [String], !stored.isEmpty {
            todayPlan = stored
            return
        }
        
        var plan: [String] = []
        let tracker = LearningTracker.shared
        let tutorMemory = TutorMemoryService.shared.memory
        
        // 1) Weak layer first (if any), then next layer to study
        if let firstWeak = weakLayerNames.first {
            plan.append("learning_path.plan.study".localized(with: ["name": firstWeak.name]))
        }
        if let next = nextLayerToStudy, weakLayerNames.first(where: { $0.code == next.code }) == nil {
            let p = layerProgress[next.code] ?? 0
            if p < 0.9 {
                plan.append("learning_path.plan.study".localized(with: ["name": next.name]))
            }
        }
        
        // 2) Play a game (if few today)
        if tracker.todaysGamesPlayed < 2 {
            plan.append("learning_path.plan.game".localized)
        }
        
        // 3) Café session
        if tracker.todaysCafeSessions < 1 {
            plan.append("learning_path.plan.cafe".localized)
        }
        
        // 4) Weak areas from tutor memory
        if !tutorMemory.weakAreas.isEmpty {
            let area = tutorMemory.weakAreas.first ?? ""
            plan.append("learning_path.plan.weak_area".localized(with: ["area": area]))
        }
        
        // 5) Cap at 5, ensure at least 1 if we have any recommendation
        if plan.isEmpty, let first = recommendedNextActivities.first {
            plan.append(first.title)
        }
        plan = Array(plan.prefix(5))
        
        todayPlan = plan
        defaults.set(plan, forKey: todaysPlanKey)
        defaults.set(today, forKey: todaysPlanDateKey)
    }
}
