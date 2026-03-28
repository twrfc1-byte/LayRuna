//
//  PlacementAssessmentViewModel.swift
//  LayRuna
//
//  ViewModel for the CEFR static placement assessment.
//

import Foundation
import SwiftUI
import Combine

// MARK: - Quiz Phase (file-level)

enum PlacementQuizPhase: Sendable {
    case notStarted
    case inProgress
    case answered       // User selected, showing feedback
    case complete
}

// MARK: - Answer Record

struct PlacementAnswer: Sendable {
    let questionId: Int
    let level: CEFRLevel
    let skill: PlacementSkill
    let selectedIndex: Int
    let isCorrect: Bool
}

// MARK: - Result Model

struct PlacementResult: Sendable {
    let totalCorrect: Int
    let totalQuestions: Int
    let cefrLevel: CEFRLevel
    let scoreByLevel: [CEFRLevel: LevelScore]
    let scoreBySkill: [PlacementSkill: SkillScore]
    let completedAt: Date

    struct LevelScore: Sendable {
        let correct: Int
        let total: Int
        var percentage: Double { total > 0 ? Double(correct) / Double(total) * 100 : 0 }
    }

    struct SkillScore: Sendable {
        let correct: Int
        let total: Int
        var percentage: Double { total > 0 ? Double(correct) / Double(total) * 100 : 0 }
    }

    var overallPercentage: Double {
        totalQuestions > 0 ? Double(totalCorrect) / Double(totalQuestions) * 100 : 0
    }
}

// MARK: - ViewModel

@MainActor
final class PlacementAssessmentViewModel: ObservableObject {

    @Published var phase: PlacementQuizPhase = .notStarted
    @Published var currentIndex: Int = 0
    @Published var selectedOptionIndex: Int? = nil
    @Published var answers: [PlacementAnswer] = []
    @Published var result: PlacementResult? = nil
    @Published var isSavingResult: Bool = false
    @Published var saveError: String? = nil

    let questions: [PlacementQuestion] = PlacementAssessmentBank.questions

    var currentQuestion: PlacementQuestion? {
        guard currentIndex < questions.count else { return nil }
        return questions[currentIndex]
    }

    var progressFraction: Double {
        Double(currentIndex) / Double(questions.count)
    }

    var isLastQuestion: Bool {
        currentIndex == questions.count - 1
    }

    // MARK: Actions

    func startAssessment() {
        answers = []
        currentIndex = 0
        selectedOptionIndex = nil
        result = nil
        phase = .inProgress
    }

    func selectOption(_ index: Int) {
        guard phase == .inProgress, selectedOptionIndex == nil else { return }
        guard let q = currentQuestion else { return }

        selectedOptionIndex = index
        let isCorrect = index == q.correctIndex

        answers.append(PlacementAnswer(
            questionId: q.id,
            level: q.level,
            skill: q.skill,
            selectedIndex: index,
            isCorrect: isCorrect
        ))

        phase = .answered
    }

    func advance() {
        guard phase == .answered else { return }

        if isLastQuestion {
            computeResult()
            phase = .complete
        } else {
            currentIndex += 1
            selectedOptionIndex = nil
            phase = .inProgress
        }
    }

    // MARK: Scoring

    private func computeResult() {
        let totalCorrect = answers.filter(\.isCorrect).count

        // CEFR placement: highest level whose minimumScore is <= totalCorrect
        let cefrLevel = CEFRLevel.allCases
            .filter { $0.minimumScore <= totalCorrect }
            .last ?? .a1

        // Score by level
        var byLevel: [CEFRLevel: PlacementResult.LevelScore] = [:]
        for level in CEFRLevel.allCases {
            let levelAnswers = answers.filter { $0.level == level }
            byLevel[level] = PlacementResult.LevelScore(
                correct: levelAnswers.filter(\.isCorrect).count,
                total: levelAnswers.count
            )
        }

        // Score by skill
        var bySkill: [PlacementSkill: PlacementResult.SkillScore] = [:]
        for skill in PlacementSkill.allCases {
            let skillAnswers = answers.filter { $0.skill == skill }
            bySkill[skill] = PlacementResult.SkillScore(
                correct: skillAnswers.filter(\.isCorrect).count,
                total: skillAnswers.count
            )
        }

        result = PlacementResult(
            totalCorrect: totalCorrect,
            totalQuestions: questions.count,
            cefrLevel: cefrLevel,
            scoreByLevel: byLevel,
            scoreBySkill: bySkill,
            completedAt: Date()
        )
    }

    // MARK: Persist Result to Supabase + UserDefaults

    func saveResult(userId: String, placementService: PlacementService) async {
        guard let result else { return }
        isSavingResult = true
        saveError = nil

        do {
            // 1. Write to UserDefaults first (offline resilience)
            UserDefaults.standard.set(true, forKey: "has_completed_placement")
            UserDefaults.standard.set(true, forKey: "hasCompletedPlacement")
            UserDefaults.standard.set(result.cefrLevel.rawValue, forKey: "placement_cefr_level")
            UserDefaults.standard.set(result.cefrLevel.startingLayer, forKey: "placement_starting_layer")
            UserDefaults.standard.set(result.totalCorrect, forKey: "placement_raw_score")
            UserDefaults.standard.set(result.overallPercentage, forKey: "placement_pct")
            UserDefaults.standard.set(result.cefrLevel.startingLayer, forKey: "placementLevelCode")

            // 2. Persist to Supabase profiles table via existing PlacementService
            try await placementService.savePlacementResult(
                level: result.cefrLevel.rawValue,
                startingLayer: result.cefrLevel.startingLayer,
                userId: userId
            )
        } catch {
            saveError = error.localizedDescription
        }

        isSavingResult = false
    }
}
