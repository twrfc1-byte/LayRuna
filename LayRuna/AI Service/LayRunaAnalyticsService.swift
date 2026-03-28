import Foundation
import SwiftUI
import Combine

final class LayRunaAnalyticsService: ObservableObject {
    
    // MARK: - User Engagement Events
    
    func trackAppLaunch() {
        logEvent("app_launched", parameters: [
            "session_id": UUID().uuidString,
            "user_tier": UserSession.shared.subscriptionManager.subscriptionTier.rawValue
        ])
    }
    
    func trackDeckStarted(deckId: String, deckType: String) {
        logEvent("deck_started", parameters: [
            "deck_id": deckId,
            "deck_type": deckType,
            "user_level": UserSession.shared.activeTutor.id
        ])
        
        // Track usage for paywall
        UserSession.shared.trackDeckUsage()
    }
    
    func trackCardCompleted(cardId: String, correct: Bool, timeSpent: TimeInterval) {
        logEvent("card_completed", parameters: [
            "card_id": cardId,
            "correct": correct,
            "time_spent": timeSpent,
            "tutor": UserSession.shared.activeTutor.id
        ])
    }
    
    func trackDeckCompleted(deckId: String, accuracy: Double, totalTime: TimeInterval) {
        logEvent("deck_completed", parameters: [
            "deck_id": deckId,
            "accuracy": accuracy,
            "total_time": totalTime,
            "completion_rate": 1.0
        ])
    }
    
    // MARK: - Revenue Events
    
    func trackPaywallShown(trigger: String) {
        logEvent("paywall_shown", parameters: [
            "trigger": trigger,
            "decks_used_today": UserSession.shared.subscriptionManager.dailyDecksUsed
        ])
    }
    
    func trackSubscriptionStarted(productId: String, price: String) {
        logEvent("subscription_started", parameters: [
            "product_id": productId,
            "price": price,
            "trial": true
        ])
    }
    
    func trackSubscriptionCancelled() {
        logEvent("subscription_cancelled", parameters: [:])
    }
    
    // MARK: - AI Feature Usage
    
    func trackAIFeatureUsed(feature: String, success: Bool) {
        logEvent("ai_feature_used", parameters: [
            "feature": feature,
            "success": success,
            "user_tier": UserSession.shared.subscriptionManager.subscriptionTier.rawValue
        ])
    }
    
    func trackTutorPersonalityChanged(from: String, to: String) {
        logEvent("tutor_changed", parameters: [
            "from_tutor": from,
            "to_tutor": to
        ])
    }
    
    // MARK: - Retention Metrics
    
    func trackSessionLength(duration: TimeInterval) {
        logEvent("session_ended", parameters: [
            "duration": duration,
            "productive": duration > 300 // 5+ minutes = productive
        ])
    }
    
    func trackRetentionMilestone(day: Int) {
        logEvent("retention_milestone", parameters: [
            "day": day,
            "total_decks": UserSession.shared.subscriptionManager.totalDecksUsed
        ])
    }
    
    // MARK: - Churn Prevention
    
    func identifyChurnRisk() -> ChurnRisk {
        let daysSinceLastUse = calculateDaysSinceLastUse()
        let accuracyTrend = calculateAccuracyTrend()
        let engagementScore = calculateEngagementScore()
        
        if daysSinceLastUse > 7 {
            return .high("Inactive for 7+ days")
        } else if accuracyTrend < 0.5 {
            return .medium("Struggling with accuracy")
        } else if engagementScore < 0.3 {
            return .medium("Low engagement")
        } else {
            return .low("Healthy usage")
        }
    }
    
    enum ChurnRisk {
        case low(String)
        case medium(String)
        case high(String)
        
        var interventionStrategy: String {
            switch self {
            case .low:
                return "Continue current experience"
            case .medium(let reason):
                return "Offer easier content or different tutor - Reason: \(reason)"
            case .high(let reason):
                return "Re-engagement campaign needed - Reason: \(reason)"
            }
        }
    }
    
    // MARK: - Private Helpers
    
    private func logEvent(_ name: String, parameters: [String: Any]) {
        // In production, send to your analytics provider
        // For now, just log locally for debugging
        print("📊 Analytics: \(name) - \(parameters)")
        
        // TODO: Integrate with PostHog, Mixpanel, or similar
        // Example:
        // PostHog.shared.capture(name, properties: parameters)
    }
    
    private func calculateDaysSinceLastUse() -> Int {
        // TODO: Implement based on UserDefaults or database
        return 0
    }
    
    private func calculateAccuracyTrend() -> Double {
        // TODO: Calculate from recent sessions
        return 0.75
    }
    
    private func calculateEngagementScore() -> Double {
        // TODO: Calculate based on session frequency, duration, completion rates
        return 0.8
    }
}
