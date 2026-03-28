//
//  PlacementAssessmentData.swift
//  LayRuna
//
//  CEFR-based static placement: types and 20-question bank. No SwiftUI. Localization via .localized at runtime.
//

import Foundation

// MARK: - CEFR Level

enum CEFRLevel: String, CaseIterable, Codable, Sendable {
    case a1 = "A1"
    case a2 = "A2"
    case b1 = "B1"
    case b2 = "B2"
    case c1 = "C1"

    var displayName: String {
        switch self {
        case .a1: return "placement.level.a1.name".localized
        case .a2: return "placement.level.a2.name".localized
        case .b1: return "placement.level.b1.name".localized
        case .b2: return "placement.level.b2.name".localized
        case .c1: return "placement.level.c1.name".localized
        }
    }

    /// Minimum raw score (out of 20) to be placed at this level
    var minimumScore: Int {
        switch self {
        case .a1: return 0
        case .a2: return 5
        case .b1: return 9
        case .b2: return 13
        case .c1: return 17
        }
    }

    /// Starting layer code to assign in profiles table
    var startingLayer: String {
        switch self {
        case .a1: return "1a"
        case .a2: return "2a"
        case .b1: return "4a"
        case .b2: return "7a"
        case .c1: return "10a"
        }
    }

    var learningPathDescription: String {
        "placement.level.\(rawValue.lowercased()).path".localized
    }
}

// MARK: - Skill Dimension

enum PlacementSkill: String, Codable, CaseIterable, Sendable {
    case vocabulary    = "Vocabulary"
    case grammar       = "Grammar"
    case reading       = "Reading"
    case discourse     = "Discourse"
    case idioms        = "Idioms"
}

// MARK: - Question Model

struct PlacementQuestion: Identifiable, Codable, Sendable {
    let id: Int
    let level: CEFRLevel
    let skill: PlacementSkill

    /// Localization key — resolved via LocalizationService at runtime
    let questionKey: String

    /// Optional reading passage localization key. Nil if no passage.
    let passageKey: String?

    /// Four option localization keys, always exactly 4
    let optionKeys: [String]

    /// Zero-indexed correct answer index (0–3)
    let correctIndex: Int

    /// Localization key for the explanation shown after answering
    let explanationKey: String
}

// MARK: - Static Question Bank

struct PlacementAssessmentBank {

    /// Returns all 20 questions. Order is fixed: A1×4, A2×4, B1×4, B2×4, C1×4.
    static let questions: [PlacementQuestion] = [

        // ─── A1 ───────────────────────────────────────────────────────────
        PlacementQuestion(
            id: 1, level: .a1, skill: .vocabulary,
            questionKey:   "placement.q1.question",
            passageKey:    nil,
            optionKeys:    ["placement.q1.opt_a", "placement.q1.opt_b", "placement.q1.opt_c", "placement.q1.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q1.explanation"
        ),
        PlacementQuestion(
            id: 2, level: .a1, skill: .grammar,
            questionKey:   "placement.q2.question",
            passageKey:    nil,
            optionKeys:    ["placement.q2.opt_a", "placement.q2.opt_b", "placement.q2.opt_c", "placement.q2.opt_d"],
            correctIndex:  1,
            explanationKey: "placement.q2.explanation"
        ),
        PlacementQuestion(
            id: 3, level: .a1, skill: .vocabulary,
            questionKey:   "placement.q3.question",
            passageKey:    nil,
            optionKeys:    ["placement.q3.opt_a", "placement.q3.opt_b", "placement.q3.opt_c", "placement.q3.opt_d"],
            correctIndex:  3,
            explanationKey: "placement.q3.explanation"
        ),
        PlacementQuestion(
            id: 4, level: .a1, skill: .grammar,
            questionKey:   "placement.q4.question",
            passageKey:    nil,
            optionKeys:    ["placement.q4.opt_a", "placement.q4.opt_b", "placement.q4.opt_c", "placement.q4.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q4.explanation"
        ),

        // ─── A2 ───────────────────────────────────────────────────────────
        PlacementQuestion(
            id: 5, level: .a2, skill: .grammar,
            questionKey:   "placement.q5.question",
            passageKey:    nil,
            optionKeys:    ["placement.q5.opt_a", "placement.q5.opt_b", "placement.q5.opt_c", "placement.q5.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q5.explanation"
        ),
        PlacementQuestion(
            id: 6, level: .a2, skill: .vocabulary,
            questionKey:   "placement.q6.question",
            passageKey:    nil,
            optionKeys:    ["placement.q6.opt_a", "placement.q6.opt_b", "placement.q6.opt_c", "placement.q6.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q6.explanation"
        ),
        PlacementQuestion(
            id: 7, level: .a2, skill: .grammar,
            questionKey:   "placement.q7.question",
            passageKey:    nil,
            optionKeys:    ["placement.q7.opt_a", "placement.q7.opt_b", "placement.q7.opt_c", "placement.q7.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q7.explanation"
        ),
        PlacementQuestion(
            id: 8, level: .a2, skill: .grammar,
            questionKey:   "placement.q8.question",
            passageKey:    nil,
            optionKeys:    ["placement.q8.opt_a", "placement.q8.opt_b", "placement.q8.opt_c", "placement.q8.opt_d"],
            correctIndex:  1,
            explanationKey: "placement.q8.explanation"
        ),

        // ─── B1 ───────────────────────────────────────────────────────────
        PlacementQuestion(
            id: 9, level: .b1, skill: .grammar,
            questionKey:   "placement.q9.question",
            passageKey:    nil,
            optionKeys:    ["placement.q9.opt_a", "placement.q9.opt_b", "placement.q9.opt_c", "placement.q9.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q9.explanation"
        ),
        PlacementQuestion(
            id: 10, level: .b1, skill: .grammar,
            questionKey:   "placement.q10.question",
            passageKey:    nil,
            optionKeys:    ["placement.q10.opt_a", "placement.q10.opt_b", "placement.q10.opt_c", "placement.q10.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q10.explanation"
        ),
        PlacementQuestion(
            id: 11, level: .b1, skill: .discourse,
            questionKey:   "placement.q11.question",
            passageKey:    nil,
            optionKeys:    ["placement.q11.opt_a", "placement.q11.opt_b", "placement.q11.opt_c", "placement.q11.opt_d"],
            correctIndex:  1,
            explanationKey: "placement.q11.explanation"
        ),
        PlacementQuestion(
            id: 12, level: .b1, skill: .reading,
            questionKey:   "placement.q12.question",
            passageKey:    "placement.q12.passage",
            optionKeys:    ["placement.q12.opt_a", "placement.q12.opt_b", "placement.q12.opt_c", "placement.q12.opt_d"],
            correctIndex:  1,
            explanationKey: "placement.q12.explanation"
        ),

        // ─── B2 ───────────────────────────────────────────────────────────
        PlacementQuestion(
            id: 13, level: .b2, skill: .grammar,
            questionKey:   "placement.q13.question",
            passageKey:    nil,
            optionKeys:    ["placement.q13.opt_a", "placement.q13.opt_b", "placement.q13.opt_c", "placement.q13.opt_d"],
            correctIndex:  1,
            explanationKey: "placement.q13.explanation"
        ),
        PlacementQuestion(
            id: 14, level: .b2, skill: .grammar,
            questionKey:   "placement.q14.question",
            passageKey:    nil,
            optionKeys:    ["placement.q14.opt_a", "placement.q14.opt_b", "placement.q14.opt_c", "placement.q14.opt_d"],
            correctIndex:  1,
            explanationKey: "placement.q14.explanation"
        ),
        PlacementQuestion(
            id: 15, level: .b2, skill: .vocabulary,
            questionKey:   "placement.q15.question",
            passageKey:    nil,
            optionKeys:    ["placement.q15.opt_a", "placement.q15.opt_b", "placement.q15.opt_c", "placement.q15.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q15.explanation"
        ),
        PlacementQuestion(
            id: 16, level: .b2, skill: .grammar,
            questionKey:   "placement.q16.question",
            passageKey:    nil,
            optionKeys:    ["placement.q16.opt_a", "placement.q16.opt_b", "placement.q16.opt_c", "placement.q16.opt_d"],
            correctIndex:  0,
            explanationKey: "placement.q16.explanation"
        ),

        // ─── C1 ───────────────────────────────────────────────────────────
        PlacementQuestion(
            id: 17, level: .c1, skill: .idioms,
            questionKey:   "placement.q17.question",
            passageKey:    nil,
            optionKeys:    ["placement.q17.opt_a", "placement.q17.opt_b", "placement.q17.opt_c", "placement.q17.opt_d"],
            correctIndex:  0,
            explanationKey: "placement.q17.explanation"
        ),
        PlacementQuestion(
            id: 18, level: .c1, skill: .grammar,
            questionKey:   "placement.q18.question",
            passageKey:    nil,
            optionKeys:    ["placement.q18.opt_a", "placement.q18.opt_b", "placement.q18.opt_c", "placement.q18.opt_d"],
            correctIndex:  2,
            explanationKey: "placement.q18.explanation"
        ),
        PlacementQuestion(
            id: 19, level: .c1, skill: .reading,
            questionKey:   "placement.q19.question",
            passageKey:    "placement.q19.passage",
            optionKeys:    ["placement.q19.opt_a", "placement.q19.opt_b", "placement.q19.opt_c", "placement.q19.opt_d"],
            correctIndex:  1,
            explanationKey: "placement.q19.explanation"
        ),
        PlacementQuestion(
            id: 20, level: .c1, skill: .vocabulary,
            questionKey:   "placement.q20.question",
            passageKey:    nil,
            optionKeys:    ["placement.q20.opt_a", "placement.q20.opt_b", "placement.q20.opt_c", "placement.q20.opt_d"],
            correctIndex:  0,
            explanationKey: "placement.q20.explanation"
        )
    ]
}
