//
//  TutorScore.swift
//  LayRuna
//
//  Official score for flashcard pronunciation (80% word match, 20% pronunciation). Shared by LayerStudyViewModel and FlashcardScoringService.
//

import Foundation

struct TutorScore {
    let wordMatchScore: Double
    let pronunciationScore: Double
    let finalScore: Double
    let isMastered: Bool
    let spokeBeforeReveal: Bool
    let processingTimeMs: Int64

    init(wordMatch: Double, pronunciation: Double, spokeBeforeReveal: Bool, processingTimeMs: Int64 = 0) {
        self.wordMatchScore = wordMatch
        self.pronunciationScore = pronunciation
        self.finalScore = (wordMatch * 0.8) + (pronunciation * 0.2)
        self.spokeBeforeReveal = spokeBeforeReveal
        if spokeBeforeReveal {
            self.isMastered = self.finalScore >= 0.70
        } else {
            self.isMastered = false
        }
        self.processingTimeMs = processingTimeMs
    }

    var masteryBlockedReason: String? {
        if !spokeBeforeReveal && finalScore >= 0.70 {
            return "Try speaking before flipping to earn mastery"
        }
        return nil
    }
}
