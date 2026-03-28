import Foundation
import Combine
import StoreKit

/// Manages subscription tiers and feature access for LayRuna
final class LayRunaSubscriptionManager: ObservableObject {
    
    // MARK: - Subscription Tiers
    
    enum SubscriptionTier: String, CaseIterable {
        case free = "free"
        case plus = "plus"
        case pro = "pro"
        
        var displayName: String {
            switch self {
            case .free: return "Free"
            case .plus: return "Plus"
            case .pro: return "Pro"
            }
        }
        
        var dailyDeckLimit: Int {
            switch self {
            case .free: return 999
            case .plus: return 10
            case .pro: return Int.max // Unlimited
            }
        }
    }
    
    // MARK: - Premium Features
    
    enum PremiumFeature {
        case advancedAI
        case unlimitedDecks
        case premiumContent
        case offlineMode
        case voiceCustomization
    }
    
    // MARK: - Published Properties
    
    @Published var subscriptionTier: SubscriptionTier = .free
    @Published var dailyDecksUsed: Int = 0
    @Published var showPaywall: Bool = false

    /// Use this when presenting the paywall sheet so TestFlight builds never show it.
    var shouldShowPaywall: Bool {
        !LayRunaConfig.isPaywallBypassedForTestFlight && showPaywall
    }
    @Published var products: [Product] = []
    @Published var totalDecksUsed: Int = 0 // Track total lifetime usage
    
    // MARK: - Private Properties
    
    private let defaults = UserDefaults.standard
    private let dailyUsageKey = "dailyDecksUsed"
    private let lastResetDateKey = "lastResetDate"
    
    // MARK: - Initialization
    
    init() {
        resetDailyUsageIfNeeded()
        loadCurrentUsage()
    }
    
    // MARK: - Feature Access
    
    func canAccessFeature(_ feature: PremiumFeature) -> Bool {
        if LayRunaConfig.isPaywallBypassedForTestFlight { return true }
        switch feature {
        case .advancedAI:
            return subscriptionTier == .plus || subscriptionTier == .pro
        case .unlimitedDecks:
            return subscriptionTier == .pro
        case .premiumContent:
            return subscriptionTier == .plus || subscriptionTier == .pro
        case .offlineMode:
            return subscriptionTier == .pro
        case .voiceCustomization:
            return subscriptionTier == .plus || subscriptionTier == .pro
        }
    }
    
    // MARK: - Usage Tracking
    
    func trackDeckUsage() {
        if subscriptionTier == .free {
            dailyDecksUsed += 1
            defaults.set(dailyDecksUsed, forKey: dailyUsageKey)
        }
        
        // Track total usage regardless of tier
        totalDecksUsed += 1
        defaults.set(totalDecksUsed, forKey: "totalDecksUsed")
    }
    
    func hasReachedDailyLimit() -> Bool {
        if LayRunaConfig.isPaywallBypassedForTestFlight { return false }
        return subscriptionTier == .free && dailyDecksUsed >= subscriptionTier.dailyDeckLimit
    }
    
    // MARK: - Private Methods
    
    private func resetDailyUsageIfNeeded() {
        let today = Date()
        let calendar = Calendar.current
        
        if let lastResetDate = defaults.object(forKey: lastResetDateKey) as? Date {
            if !calendar.isDate(lastResetDate, inSameDayAs: today) {
                // New day, reset usage
                dailyDecksUsed = 0
                defaults.set(dailyDecksUsed, forKey: dailyUsageKey)
                defaults.set(today, forKey: lastResetDateKey)
            }
        } else {
            // First time, set today as reset date
            defaults.set(today, forKey: lastResetDateKey)
        }
    }
    
    private func loadCurrentUsage() {
        dailyDecksUsed = defaults.integer(forKey: dailyUsageKey)
        totalDecksUsed = defaults.integer(forKey: "totalDecksUsed")
    }
    
    // MARK: - Subscription Management
    
    func upgradeTo(_ tier: SubscriptionTier) {
        subscriptionTier = tier
        // In a real app, this would integrate with StoreKit
    }
    
    // MARK: - StoreKit Integration
    
    func loadProducts() async {
        // In a real app, this would load products from App Store Connect
        // For now, create mock products
        self.products = []
    }
    
    func purchase(_ product: Product) async throws {
        // In a real app, this would handle the StoreKit purchase
        // Placeholder: production must use StoreKit purchase and server verification
        subscriptionTier = .pro
        showPaywall = false
    }
}
