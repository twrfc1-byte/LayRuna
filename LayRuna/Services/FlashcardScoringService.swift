//
//  FlashcardScoringService.swift
//  LayRuna
//
//  Maps tutor score + behavior to grade, mood, message, and XP. Extracted from LayerStudyViewModel.
//

import Foundation

enum FlashcardScoringService {
    /// Generate tutor feedback from TutorScore (grade, mood, message, xp).
    static func gradeFromTutorScore(
        tutorScore: TutorScore,
        spokeBeforeFlip: Bool
    ) -> (grade: String, mood: TutorAvatarMood, message: String, xp: Int) {
        let score = tutorScore.finalScore
        var xp: Int
        if score >= 0.95 { xp = 20 }
        else if score >= 0.85 { xp = 15 }
        else if score >= 0.70 { xp = 10 }
        else if score >= 0.50 { xp = 5 }
        else { xp = 3 }
        if spokeBeforeFlip { xp += 5 }
        
        let peekedFirst = !spokeBeforeFlip
        if score >= 0.95 && spokeBeforeFlip {
            return ("Perfect!", .happy, "tutor.perfect_pronunciation".localized, xp)
        } else if score >= 0.95 && peekedFirst {
            return ("Good Repeat", .encouraging, "tutor.peeked_good_repeat".localized, xp)
        } else if score >= 0.85 && spokeBeforeFlip {
            return ("Excellent", .happy, "tutor.excellent_job".localized, xp)
        } else if score >= 0.85 && peekedFirst {
            return ("Good Repeat", .encouraging, "tutor.peeked_challenge".localized, xp)
        } else if score >= 0.70 && spokeBeforeFlip {
            return ("Good", .encouraging, "tutor.good_work".localized, xp)
        } else if score >= 0.70 && peekedFirst {
            return ("Practice", .thinking, "tutor.practice_speak_first".localized, xp)
        } else if score >= 0.50 {
            let wordMatchNote = tutorScore.wordMatchScore < 0.7 ? "Make sure you're saying the right word. " : ""
            let pronNote = tutorScore.pronunciationScore < 0.7 ? "Focus on the pronunciation." : ""
            let combinedNote = "\(wordMatchNote)\(pronNote)"
            return ("Keep Trying", .thinking, "tutor.keep_trying".localized.replacingOccurrences(of: "{note}", with: combinedNote), xp)
        } else {
            return ("Practice", .concerned, "tutor.practice_more".localized, xp)
        }
    }
}
