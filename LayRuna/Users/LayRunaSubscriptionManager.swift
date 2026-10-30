import Foundation
import Combine
import StoreKit
import UIKit
import Supabase

/// Manages subscription tiers and feature access for LayRuna
final class LayRunaSubscriptionManager: ObservableObject {
    
    // MARK: - Subscription Tiers
    
    enum SubscriptionTier: String, CaseIterable {
        case free    = "free"
        case pro     = "pro"
        case premium = "premium"
        
        var displayName: String {
            switch self {
            case .free:    return "subscription.free".localized
            case .pro:     return "subscription.pro".localized
            case .premium: return "subscription.premium".localized
            }
        }
        
        var dailyDeckLimit: Int {
            switch self {
            case .free:    return 10
            case .pro:     return 40
            case .premium: return Int.max
            }
        }

        /// Ordering for "highest wins" resolution between Apple and server-granted tiers.
        var rank: Int {
            switch self {
            case .free:    return 0
            case .pro:     return 1
            case .premium: return 2
            }
        }

        static func highest(_ a: SubscriptionTier, _ b: SubscriptionTier) -> SubscriptionTier {
            a.rank >= b.rank ? a : b
        }
    }
    
    // MARK: - Premium Features
    
    enum PremiumFeature {
        case advancedAI
        case unlimitedDecks
        case premiumContent
        case offlineMode
        case voiceCustomization
        case weeklyAIReports
        case fluencyRadarChart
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
    private let tierKey = "LayRuna_subscriptionTier"
    private let serverTierKey = "LayRuna_serverGrantedTier"
    private let serverTierExpiryKey = "LayRuna_serverGrantedTierExpiry"
    private var updatesTask: Task<Void, Never>?

    /// Membership granted server-side (Supabase `profiles.subscription_tier`), independent of Apple.
    /// Cached locally so the last known grant survives offline launches.
    private var serverGrantedTier: SubscriptionTier = .free
    private var serverGrantedExpiry: Date?

    enum PurchaseError: LocalizedError {
        case pending
        case cancelled
        case failedVerification

        var errorDescription: String? {
            switch self {
            case .pending: return "Purchase is pending approval."
            case .cancelled: return "Purchase was cancelled."
            case .failedVerification: return "Purchase could not be verified."
            }
        }
    }

    enum RestoreResult {
        case restored
        case noPurchasesFound
    }
    
    // MARK: - Initialization
    
    init() {
        resetDailyUsageIfNeeded()
        loadCurrentUsage()
        loadServerTier()
        loadPersistedTier()
        updatesTask = observeTransactionUpdates()
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    deinit {
        updatesTask?.cancel()
    }
    
    // MARK: - Feature Access
    
    func canAccessFeature(_ feature: PremiumFeature) -> Bool {
        if LayRunaConfig.isPaywallBypassedForTestFlight { return true }
        switch feature {
        case .advancedAI:
            return subscriptionTier == .pro || subscriptionTier == .premium
        case .unlimitedDecks:
            return subscriptionTier == .premium
        case .premiumContent:
            return subscriptionTier == .pro || subscriptionTier == .premium
        case .offlineMode:
            return subscriptionTier == .premium
        case .voiceCustomization:
            return subscriptionTier == .pro || subscriptionTier == .premium
        case .weeklyAIReports:
            return subscriptionTier == .premium
        case .fluencyRadarChart:
            return subscriptionTier == .premium
        }
    }

    /// Daily games cap by tier. `nil` means unlimited.
    var dailyGamesLimit: Int? {
        switch subscriptionTier {
        case .free:
            return 4
        case .pro, .premium:
            return nil
        }
    }

    /// Daily AI Cafe minutes cap by tier. `nil` means unlimited.
    var dailyCafeMinutesLimit: Int? {
        switch subscriptionTier {
        case .free:
            return 30
        case .pro:
            return 60
        case .premium:
            return nil
        }
    }

    /// Helper for UI/business logic call sites.
    func hasReachedDailyGamesLimit(gamesPlayedToday: Int) -> Bool {
        guard let limit = dailyGamesLimit else { return false }
        return gamesPlayedToday >= limit
    }

    /// Helper for UI/business logic call sites.
    func hasReachedDailyCafeMinutesLimit(cafeMinutesToday: Int) -> Bool {
        guard let limit = dailyCafeMinutesLimit else { return false }
        return cafeMinutesToday >= limit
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

    private func loadPersistedTier() {
        let raw = defaults.string(forKey: tierKey) ?? SubscriptionTier.free.rawValue
        let storeKitTier = SubscriptionTier(rawValue: raw) ?? .free
        subscriptionTier = SubscriptionTier.highest(storeKitTier, effectiveServerTier())
    }

    private func persistTier(_ tier: SubscriptionTier) {
        defaults.set(tier.rawValue, forKey: tierKey)
    }

    private func loadServerTier() {
        let raw = defaults.string(forKey: serverTierKey) ?? SubscriptionTier.free.rawValue
        serverGrantedTier = SubscriptionTier(rawValue: raw) ?? .free
        serverGrantedExpiry = defaults.object(forKey: serverTierExpiryKey) as? Date
    }

    /// The server grant, treated as `.free` once its optional expiry has passed.
    private func effectiveServerTier() -> SubscriptionTier {
        if let expiry = serverGrantedExpiry, expiry < Date() { return .free }
        return serverGrantedTier
    }

    /// Clear the cached server grant (call on sign-out so a comp doesn't leak to the next
    /// account on this device). Apple StoreKit entitlements are re-resolved separately.
    func clearServerTier() {
        serverGrantedTier = .free
        serverGrantedExpiry = nil
        defaults.removeObject(forKey: serverTierKey)
        defaults.removeObject(forKey: serverTierExpiryKey)
        Task { await refreshEntitlements() }
    }

    /// Apply the membership tier read from Supabase (`profiles.subscription_tier`).
    /// Caches it locally and re-resolves the effective tier as max(Apple, server).
    /// Call from the main actor after sign-in / profile refresh.
    func applyServerTier(_ tier: SubscriptionTier, expiresAt: Date? = nil) {
        serverGrantedTier = tier
        serverGrantedExpiry = expiresAt
        defaults.set(tier.rawValue, forKey: serverTierKey)
        if let expiresAt {
            defaults.set(expiresAt, forKey: serverTierExpiryKey)
        } else {
            defaults.removeObject(forKey: serverTierExpiryKey)
        }
        Task { await refreshEntitlements() }
    }
    
    // MARK: - Subscription Management
    
    func upgradeTo(_ tier: SubscriptionTier) {
        subscriptionTier = tier
        persistTier(tier)
    }
    
    // MARK: - StoreKit Integration
    
    func loadProducts() async {
        let ids = LayRunaConfig.storeKitProductIDs
        guard !ids.isEmpty else {
            await MainActor.run { self.products = [] }
            return
        }
        do {
            let fetched = try await Product.products(for: ids)
            let sorted = fetched.sorted { a, b in
                let apri = productPriority(a.id)
                let bpri = productPriority(b.id)
                if apri != bpri { return apri < bpri }
                return a.displayPrice < b.displayPrice
            }
            await MainActor.run { self.products = sorted }
        } catch {
            print("⚠️ StoreKit loadProducts failed: \(error.localizedDescription)")
            await MainActor.run { self.products = [] }
        }
    }
    
    func purchase(_ product: Product) async throws {
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                await transaction.finish()
                await refreshEntitlements()
                await MainActor.run { self.showPaywall = false }
            case .unverified:
                throw PurchaseError.failedVerification
            }
        case .pending:
            throw PurchaseError.pending
        case .userCancelled:
            throw PurchaseError.cancelled
        @unknown default:
            throw PurchaseError.failedVerification
        }
    }

    func restorePurchases() async throws -> RestoreResult {
        try await AppStore.sync()
        let restoredTier = await highestVerifiedStoreKitTier()
        await refreshEntitlements()
        return restoredTier == .free ? .noPurchasesFound : .restored
    }

    func refreshEntitlements() async {
        let storeKitTier = await highestVerifiedStoreKitTier()
        await MainActor.run {
            // "Highest wins": a server-granted comp survives even with no Apple purchase,
            // and a real Apple purchase still upgrades a free server row.
            self.persistTier(storeKitTier)
            let resolved = SubscriptionTier.highest(storeKitTier, self.effectiveServerTier())
            self.subscriptionTier = resolved
            if resolved != .free { self.showPaywall = false }
        }
        await syncPurchasesToServer()
    }

    /// Sends the signed StoreKit transactions to the `verify-purchase` edge function, which checks
    /// Apple's signature and records the tier on the server. The server tier unlocks server-side
    /// features (live tutor, Pro layers) and makes the purchase visible on the web app too.
    private func syncPurchasesToServer() async {
        var signed: [String] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified = result else { continue }
            signed.append(result.jwsRepresentation)
        }
        guard let access = try? await LayRunaSupabaseService.shared.client.auth.session.accessToken else { return }
        var request = URLRequest(url: LayRunaConfig.supabaseURL.appendingPathComponent("functions/v1/verify-purchase"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        request.setValue(LayRunaConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["transactions": signed])
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            print("🧾 verify-purchase \(status): \(String(data: data, encoding: .utf8)?.prefix(160) ?? "")")
        } catch {
            print("⚠️ verify-purchase failed: \(error.localizedDescription)")
        }
    }

    /// Presents Apple's Offer Code redemption sheet (App Store Connect–issued codes).
    /// Redeemed offers arrive as verified StoreKit transactions via `observeTransactionUpdates()`,
    /// which then grants entitlement through the normal `refreshEntitlements()` path — no
    /// custom unlock state, keeping us compliant with App Store Guideline 3.1.1.
    @available(iOS 16.0, *)
    func presentOfferCodeRedemption(in scene: UIWindowScene) async throws {
        try await AppStore.presentOfferCodeRedeemSheet(in: scene)
    }

    private func observeTransactionUpdates() -> Task<Void, Never> {
        Task { [weak self] in
            guard let self else { return }
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }
                await transaction.finish()
                await self.refreshEntitlements()
            }
        }
    }

    private func highestVerifiedStoreKitTier() async -> SubscriptionTier {
        var highest: SubscriptionTier = .free
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.revocationDate != nil { continue }
            if let exp = transaction.expirationDate, exp < Date() { continue }
            let tier = tier(for: transaction.productID)
            if tier == .premium { return .premium }
            if tier == .pro { highest = .pro }
        }
        return highest
    }

    private func tier(for productID: String) -> SubscriptionTier {
        guard let raw = LayRunaConfig.storeKitProductToTier[productID] else { return .free }
        return SubscriptionTier(rawValue: raw) ?? .free
    }

    private func productPriority(_ productID: String) -> Int {
        let tier = tier(for: productID)
        switch tier {
        case .pro: return 0
        case .premium: return 1
        case .free: return 2
        }
    }
}
