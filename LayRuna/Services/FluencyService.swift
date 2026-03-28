//
//  FluencyService.swift
//  LayRuna
//
//  State-of-the-art fluency tracking: single 0–100 score + level, daily trend,
//  layer strength heatmap, and cloud sync. One formula, one source of truth.
//

import Foundation
import SwiftUI
import Combine
import Supabase

// MARK: - Fluency Level (display + backend)

enum FluencyLevel: String, CaseIterable, Codable {
    case beginner
    case elementary
    case preIntermediate = "pre_intermediate"
    case intermediate
    case upperIntermediate = "upper_intermediate"
    case advanced
    case fluent

    var displayName: String {
        switch self {
        case .beginner: return "fluency.level.beginner".localized
        case .elementary: return "fluency.level.elementary".localized
        case .preIntermediate: return "fluency.level.pre_intermediate".localized
        case .intermediate: return "fluency.level.intermediate".localized
        case .upperIntermediate: return "fluency.level.upper_intermediate".localized
        case .advanced: return "fluency.level.advanced".localized
        case .fluent: return "fluency.level.fluent".localized
        }
    }

    /// 0–10 for Café prompt scaling (language-agnostic)
    var promptScale: Int {
        switch self {
        case .beginner: return 1
        case .elementary: return 2
        case .preIntermediate: return 4
        case .intermediate: return 5
        case .upperIntermediate: return 6
        case .advanced: return 8
        case .fluent: return 10
        }
    }

    static func from(score: Int) -> FluencyLevel {
        switch score {
        case ..<15: return .beginner
        case 15..<30: return .elementary
        case 30..<45: return .preIntermediate
        case 45..<60: return .intermediate
        case 60..<75: return .upperIntermediate
        case 75..<90: return .advanced
        default: return .fluent
        }
    }

    static func from(raw: String?) -> FluencyLevel {
        guard let raw = raw?.lowercased() else { return .beginner }
        return FluencyLevel(rawValue: raw.replacingOccurrences(of: " ", with: "_")) ?? .beginner
    }
}

// MARK: - Fluency Data Point (trend)

struct FluencyDay: Identifiable {
    let id: String
    let date: Date
    let score: Double
}

// MARK: - Layer Strength (heatmap)

enum LayerStrength {
    case strong
    case medium
    case weak

    var color: Color {
        switch self {
        case .strong: return LayRunaDesignSystem.successMint
        case .medium: return LayRunaDesignSystem.rewardAmber
        case .weak: return LayRunaDesignSystem.errorRose
        }
    }
}

// MARK: - Fluency Service

@MainActor
final class FluencyService: ObservableObject {
    static let shared = FluencyService()

    private let defaults = UserDefaults.standard
    private let fluencyScoresKey = "LayRuna_fluency_daily"
    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Current fluency 0–100 (single source of truth for UI and Café)
    @Published private(set) var currentScore: Int = 0
    /// Current level label
    @Published private(set) var currentLevel: FluencyLevel = .beginner
    /// Last time we recalculated (from cloud or local)
    @Published private(set) var lastCalculatedAt: Date?

    @Published private(set) var last7Days: [FluencyDay] = []
    @Published private(set) var last30Days: [FluencyDay] = []

    /// 0–10 for Café prompts (derived from currentScore)
    var fluencyLevelForCafePrompt: Int {
        currentLevel.promptScale
    }

    private init() {
        loadTrend()
    }

    // MARK: - Recalculate from progress (cloud or local)

    /// Call after ProgressService loads progress. Uses DB fluency if present, else computes.
    func recalculateFromProgress(
        cloudFluencyScore: Int?,
        cloudFluencyLevel: String?,
        placementLevel: String?,
        totalCardsReviewed: Int,
        totalCardsCorrect: Int,
        layerProgress: [String: (progress: Double, cafeCompleted: Bool)]
    ) {
        if let score = cloudFluencyScore, score >= 0 {
            currentScore = min(100, score)
            currentLevel = FluencyLevel.from(raw: cloudFluencyLevel)
            lastCalculatedAt = Date()
            recordTodayInTrend(Double(currentScore))
            return
        }

        let (score, level) = computeFluency(
            placementLevel: placementLevel,
            totalCardsReviewed: totalCardsReviewed,
            totalCardsCorrect: totalCardsCorrect,
            layerProgress: layerProgress
        )
        currentScore = score
        currentLevel = level
        lastCalculatedAt = Date()
        recordTodayInTrend(Double(score))
    }

    /// Recalculate from current ProgressService cache and persist to cloud.
    func recalculateAndPersist() async {
        let progress = ProgressService.shared.cachedProgress
        let layers = ProgressService.shared.cachedLayerProgress
        let placement = UserDefaults.standard.string(forKey: "placementLevelCode")

        var layerDict: [String: (progress: Double, cafeCompleted: Bool)] = [:]
        for (code, lp) in layers {
            layerDict[code] = (lp.progress, lp.cafeCompleted)
        }

        let totalReviewed = progress?.totalCardsReviewed ?? 0
        let totalCorrect = progress?.totalCardsCorrect ?? 0

        let (score, level) = computeFluency(
            placementLevel: placement,
            totalCardsReviewed: totalReviewed,
            totalCardsCorrect: totalCorrect,
            layerProgress: layerDict
        )

        currentScore = score
        currentLevel = level
        lastCalculatedAt = Date()
        recordTodayInTrend(Double(score))

        await persistToCloud(score: score, level: level)
    }

    /// Single formula: 0–100 from placement (25) + layer completion (40) + accuracy (15) + café (20).
    private func computeFluency(
        placementLevel: String?,
        totalCardsReviewed: Int,
        totalCardsCorrect: Int,
        layerProgress: [String: (progress: Double, cafeCompleted: Bool)]
    ) -> (score: Int, level: FluencyLevel) {
        let totalLayers = LayerMethodCurriculum.allLayerCodes.count
        guard totalLayers > 0 else { return (0, .beginner) }

        // Placement (0–25)
        let placementScore: Double = {
            let p = (placementLevel ?? "l0").lowercased().trimmingCharacters(in: .whitespaces)
            switch p {
            case "l0": return 0
            case "l1": return 5
            case "l2": return 10
            case "l3": return 15
            case "l4": return 20
            default: return 25
            }
        }()

        // Layer completion (0–40): % of curriculum layers at ≥90%
        var completed = 0
        var cafeDone = 0
        for code in LayerMethodCurriculum.allLayerCodes {
            let data = layerProgress[code] ?? (0, false)
            if data.progress >= 0.9 { completed += 1 }
            if data.cafeCompleted { cafeDone += 1 }
        }
        let layerScore = 40.0 * Double(completed) / Double(totalLayers)
        let cafeScore = 20.0 * Double(cafeDone) / Double(totalLayers)

        // Accuracy (0–15)
        let accuracyScore: Double = totalCardsReviewed > 0
            ? min(15, Double(totalCardsCorrect) / Double(totalCardsReviewed) * 15)
            : 0

        let raw = placementScore + layerScore + accuracyScore + cafeScore
        let score = min(100, max(0, Int(raw.rounded())))
        let level = FluencyLevel.from(score: score)
        return (score, level)
    }

    private func recordTodayInTrend(_ score: Double) {
        let today = dateFormatter.string(from: Date())
        var stored = (defaults.dictionary(forKey: fluencyScoresKey) as? [String: Double]) ?? [:]
        stored[today] = score
        defaults.set(stored, forKey: fluencyScoresKey)
        loadTrend()
    }

    private func persistToCloud(score: Int, level: FluencyLevel) async {
        let userId = UserSession.shared.userIdForServices
        do {
            _ = try await LayRunaSupabaseService.shared.client
                .rpc("save_fluency", params: [
                    "p_user_id": userId.uuidString,
                    "p_score":String(score),
                    "p_level": level.rawValue
                ])
                .execute()
            print("☁️ Fluency saved: \(score) (\(level.rawValue))")
        } catch {
            print("⚠️ Fluency cloud save failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Daily trend

    func recordSessionEnd(sessionScore: Double) {
        let today = dateFormatter.string(from: Date())
        var stored = (defaults.dictionary(forKey: fluencyScoresKey) as? [String: Double]) ?? [:]
        let countKey = "LayRuna_fluency_count_\(today)"
        let count = defaults.integer(forKey: countKey)
        let newCount = count + 1
        let existing = stored[today] ?? 0
        let newAvg = (existing * Double(count) + sessionScore) / Double(newCount)
        stored[today] = newAvg
        defaults.set(newCount, forKey: countKey)
        defaults.set(stored, forKey: fluencyScoresKey)
        loadTrend()
    }

    /// Recompute from local layer data (e.g. on dashboard appear when offline).
    func refreshFromLayerData() {
        var layerDict: [String: (progress: Double, cafeCompleted: Bool)] = [:]
        for code in LayerMethodCurriculum.allLayerCodes {
            let progress = LocalProgressStore.layerProgress(code)
            let cafe = LocalProgressStore.cafeCompleted(code)
            layerDict[code] = (progress, cafe)
        }
        let reviewed = ProgressService.shared.cachedProgress?.totalCardsReviewed ?? 0
        let correct = ProgressService.shared.cachedProgress?.totalCardsCorrect ?? 0
        let placement = UserDefaults.standard.string(forKey: "placementLevelCode")
        let (score, level) = computeFluency(
            placementLevel: placement,
            totalCardsReviewed: reviewed,
            totalCardsCorrect: correct,
            layerProgress: layerDict
        )
        currentScore = score
        currentLevel = level
        lastCalculatedAt = Date()
        recordTodayInTrend(Double(score))
    }

    private func loadTrend() {
        let stored = (defaults.dictionary(forKey: fluencyScoresKey) as? [String: Double]) ?? [:]
        let calendar = Calendar.current
        var days: [FluencyDay] = []
        for dayOffset in (0..<30).reversed() {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: Date()) else { continue }
            let key = dateFormatter.string(from: date)
            guard let score = stored[key] else { continue }
            days.append(FluencyDay(id: key, date: date, score: score))
        }
        last30Days = days
        last7Days = Array(days.suffix(7))
    }

    // MARK: - Layer strength (heatmap)

    func layerStrength(_ layerCode: String) -> LayerStrength {
        let progress = LocalProgressStore.layerProgress(layerCode)
        let accuracy = LocalProgressStore.layerAccuracy(layerCode)
        let effective = progress > 0 ? (progress * 0.5 + (accuracy / 100) * 0.5) : 0
        switch effective {
        case 0.8...1.0: return .strong
        case 0.5..<0.8: return .medium
        default: return .weak
        }
    }

    func layerStrengths() -> [(layerCode: String, name: String, strength: LayerStrength)] {
        LayerMethodCurriculum.allLayerCodes.map { code in
            (layerCode: code, name: LayerMethodCurriculum.localizedLayerName(for: code), strength: layerStrength(code))
        }
    }

    /// Clear cache (e.g. on sign out).
    func clearCache() {
        currentScore = 0
        currentLevel = .beginner
        lastCalculatedAt = nil
        loadTrend()
    }
}
