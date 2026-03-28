//
//  HapticHelper.swift
//  LayRuna
//
//  Light haptics for correct answers and streak milestones (UX polish).
//

import UIKit

enum HapticHelper {
    /// Light impact when user gets a correct answer (study or game).
    static func correctAnswer() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.prepare()
        gen.impactOccurred()
    }
    
    /// Success notification for mastered card or perfect score.
    static func success() {
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.success)
    }
    
    /// Light impact for streak milestone (e.g. 3, 7, 30 days).
    static func streakMilestone() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.prepare()
        gen.impactOccurred()
    }
    
    /// Soft tap for neutral feedback (e.g. need more practice).
    static func softTap() {
        let gen = UIImpactFeedbackGenerator(style: .soft)
        gen.prepare()
        gen.impactOccurred()
    }
}
