import Foundation
import Combine

// MARK: - Language Model

/// Represents a language option in the app
struct LayRunaLanguage: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let code: String // BCP-47 code (e.g., "es-ES", "en-US")
    let shortCode: String // Short code for APIs (e.g., "es", "en")
    
    init(name: String, code: String) {
        self.id = code
        self.name = name
        self.code = code
        self.shortCode = String(code.prefix(2))
    }
    
    /// Flag emoji for the language
    var flagEmoji: String {
        switch shortCode {
        case "en": return "🇺🇸"
        case "es": return "🇪🇸"
        case "ca": return "🏴󠁥󠁳󠁣󠁴󠁿"  // Catalan flag
        case "fr": return "🇫🇷"
        case "de": return "🇩🇪"
        case "it": return "🇮🇹"
        case "pt": return "🇵🇹"
        case "ja": return "🇯🇵"
        case "ko": return "🇰🇷"
        case "zh": return "🇨🇳"
        case "ru": return "🇷🇺"
        case "ar": return "🇸🇦"
        case "nl": return "🇳🇱"
        case "hi": return "🇮🇳"
        default: return "🌍"
        }
    }
    
    /// Available languages/regions in the app. Multiple entries per language = region variants (e.g. Spanish Spain vs Mexico).
    static let all: [LayRunaLanguage] = [
        LayRunaLanguage(name: "English (US)", code: "en-US"),
        LayRunaLanguage(name: "English (UK)", code: "en-GB"),
        LayRunaLanguage(name: "Spanish (Spain)", code: "es-ES"),
        LayRunaLanguage(name: "Spanish (Mexico)", code: "es-MX"),
        LayRunaLanguage(name: "Catalan", code: "ca-ES"),
        LayRunaLanguage(name: "French", code: "fr-FR"),
        LayRunaLanguage(name: "German", code: "de-DE"),
        LayRunaLanguage(name: "Italian", code: "it-IT"),
        LayRunaLanguage(name: "Portuguese", code: "pt-PT"),
        LayRunaLanguage(name: "Brazilian Portuguese", code: "pt-BR"),
        LayRunaLanguage(name: "Japanese", code: "ja-JP"),
        LayRunaLanguage(name: "Korean", code: "ko-KR"),
        LayRunaLanguage(name: "Chinese (Simplified)", code: "zh-CN"),
        LayRunaLanguage(name: "Chinese (Traditional)", code: "zh-TW")
    ]
    
    /// Find a language by code (supports full code like "es-ES" or short code like "es")
    static func find(byCode code: String) -> LayRunaLanguage? {
        // Try exact match first
        if let exact = all.first(where: { $0.code == code }) {
            return exact
        }
        // Try matching by short code
        if let byShort = all.first(where: { $0.shortCode == code }) {
            return byShort
        }
        // Try prefix match (e.g., "es" matches "es-ES")
        let prefix = String(code.prefix(2))
        return all.first { $0.shortCode == prefix }
    }
    
    /// Default base language (English)
    static var defaultBase: LayRunaLanguage {
        all.first { $0.code == "en-US" }!
    }
    
    /// Default target language (Spanish - Spain)
    static var defaultTarget: LayRunaLanguage {
        all.first { $0.code == "es-ES" }!
    }
    
    /// Base language display name for grouping (e.g. "Spanish" for es-ES and es-MX). Used in onboarding region step.
    static func baseName(for code: String) -> String {
        let short = String(code.prefix(2))
        switch short {
        case "en": return "English"
        case "es": return "Spanish"
        case "pt": return "Portuguese"
        case "zh": return "Chinese"
        default: return all.first { $0.shortCode == short }?.name ?? short.uppercased()
        }
    }
    
    /// Region options for a given base (shortCode). Used so onboarding can show "Which variety?" after language choice.
    static func regions(forBase shortCode: String) -> [LayRunaLanguage] {
        all.filter { $0.shortCode == shortCode }
    }
    
    /// Whether this base language has multiple region options (show region step in onboarding).
    static func hasMultipleRegions(shortCode: String) -> Bool {
        regions(forBase: shortCode).count > 1
    }

    /// Detect device language and return matching LayRunaLanguage, or English as fallback
    static func detectDeviceLanguage() -> LayRunaLanguage {
        // Get device's preferred language (e.g., "ca", "es-ES", "en-US")
        let preferredLanguage = Locale.preferredLanguages.first ?? "en"
        let deviceLanguageCode = String(preferredLanguage.prefix(2))
        
        print("🔍 Device preferred languages: \(Locale.preferredLanguages)")
        print("🔍 Extracting language code: \(deviceLanguageCode)")
        
        // Try to find matching language in our supported list
        if let language = LayRunaLanguage.find(byCode: deviceLanguageCode) {
            print("🌍 Detected device language: \(language.name) (\(deviceLanguageCode))")
            return language
        }
        
        // Fallback to English if device language not supported
        print("🌍 Device language '\(deviceLanguageCode)' not supported, defaulting to English")
        return defaultBase
    }

}

// MARK: - UserSession

/// Global session for the current LayRuna user.
/// Manages:
/// - User identity and display name
/// - Language preferences (base and target)
/// - Card display preferences
/// - Tutor personality
/// - Subscription management
@MainActor
final class UserSession: ObservableObject {

    // MARK: - Singleton

    static let shared = UserSession()
    
    // MARK: - Subscription Management
    
    @Published var subscriptionManager = LayRunaSubscriptionManager()

    // MARK: - User identity
    
    /// The authenticated user's ID (from Supabase Auth)
    /// Falls back to a local device ID if not authenticated
    @Published var userId: UUID
    var userIdString: String { userId.uuidString }
    
    /// User's email (from auth)
    @Published var userEmail: String?
    
    /// Authentication provider used for sign in
    @Published var authProvider: AuthProvider = .unknown
    
    /// Authentication provider types
    enum AuthProvider: String {
        case email = "email"
        case apple = "apple"
        case google = "google"
        case unknown = "unknown"
    }
    
    /// User's display name (persisted to UserDefaults and synced with tutor memory)
    /// Track last display name update time to debounce
    private static var lastDisplayNameUpdateTime: Date? = nil
    
    @Published var displayName: String {
        didSet {
            let trimmed = displayName.trimmingCharacters(in: .whitespaces)
            
            // Only proceed if name actually changed (prevents infinite loops)
            let previousName = UserDefaults.standard.string(forKey: "user_display_name") ?? ""
            guard trimmed != previousName else {
                return // No change, skip all updates
            }
            
            // Time-based debounce: Don't sync to auth more than once per 10 seconds
            if let lastUpdate = Self.lastDisplayNameUpdateTime,
               Date().timeIntervalSince(lastUpdate) < 10.0 {
                // Save locally but don't sync to auth (too soon)
                UserDefaults.standard.set(trimmed, forKey: "user_display_name")
                UserDefaults.standard.set(trimmed, forKey: "LayRuna_user_name")
                return
            }
            
            UserDefaults.standard.set(trimmed, forKey: "user_display_name")
            UserDefaults.standard.set(trimmed, forKey: "LayRuna_user_name") // For HomeDashboard compatibility
            
            // Also update tutor memory
            Task { @MainActor in
                TutorMemoryService.shared.setStudentName(trimmed)
            }
            
            // Sync to auth if signed in (but NOT during initial load)
            // This prevents loops where auth update → userUpdated → displayName set → auth update
            if LayRunaAuthService.shared.authState.isSignedIn && !trimmed.isEmpty {
                Self.lastDisplayNameUpdateTime = Date()
                Task {
                    try? await LayRunaAuthService.shared.updateDisplayName(trimmed)
                }
            }
        }
    }
    
    /// User's initials for avatar display
    var userInitials: String {
        let parts = displayName.split(separator: " ")
        if parts.count >= 2 {
            return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased()
        } else if !displayName.isEmpty {
            return String(displayName.prefix(2)).uppercased()
        } else {
            return "VX"
        }
    }
    
    /// Whether the user is currently authenticated
    var isAuthenticated: Bool {
        LayRunaAuthService.shared.authState.isSignedIn
    }
    
    // Non-MainActor safe access for userId
    // Returns the authenticated user ID if available, otherwise a device-specific fallback
    nonisolated var userIdForServices: UUID {
        // Try to get cached authenticated user ID
        if let cachedIdString = UserDefaults.standard.string(forKey: "authenticated_user_id"),
           let cachedId = UUID(uuidString: cachedIdString) {
            return cachedId
        }
        // Fallback to device ID (for offline/anonymous use)
        return getOrCreateDeviceUserId()
    }
    
    /// Get or create a persistent device-specific user ID (for offline/anonymous use)
    private nonisolated func getOrCreateDeviceUserId() -> UUID {
        let key = "LayRuna_device_user_id"
        if let existing = UserDefaults.standard.string(forKey: key),
           let uuid = UUID(uuidString: existing) {
            return uuid
        }
        let newId = UUID()
        UserDefaults.standard.set(newId.uuidString, forKey: key)
        return newId
    }
    
    /// Update session with authenticated user data
    func updateFromAuth(user: LayRunaUser) {
        self.userId = user.id
        self.userEmail = user.email
        
        // Detect auth provider from email pattern
        if let email = user.email {
            if email.contains("privaterelay.appleid.com") {
                // Apple private relay email
                self.authProvider = .apple
            } else {
                // Regular email authentication
                self.authProvider = .email
            }
        } else {
            // No email likely means Apple Sign In with hidden email
            self.authProvider = .apple
        }
        
        // Cache the authenticated user ID for service access
        UserDefaults.standard.set(user.id.uuidString, forKey: "authenticated_user_id")
        
        // Tutor memory keys are per `userId`; reload so we read the slot for this account (not device UUID).
        TutorMemoryService.shared.reloadForCurrentUser()
        
        // Update display name if we got one from auth
        if let authName = user.displayName, !authName.isEmpty {
            self.displayName = authName
        }
        
        print("📱 UserSession updated from auth: \(user.email ?? "no email"), provider: \(authProvider.rawValue)")
    }
    
    /// Clear auth-specific data on sign out
    func clearAuthData() {
        UserDefaults.standard.removeObject(forKey: "authenticated_user_id")
        self.userEmail = nil
        self.authProvider = .unknown
        // Reset to device ID
        self.userId = getOrCreateDeviceUserId()
        
        // FIXED: Reset language preferences to defaults
        self.baseLanguage = LayRunaLanguage.detectDeviceLanguage()
        self.targetLanguage = LayRunaLanguage.defaultTarget
        self.showTargetLanguageFirst = false
        
        // Reset display name
        self.displayName = "Learner"
        
        print("📱 UserSession auth data cleared (including language preferences)")
    }
    
    /// Reload language preferences from UserDefaults (call after cloud restore)
    func reloadLanguagePreferences() {
        let defaults = UserDefaults.standard
        
        // Base language
        if let baseCode = defaults.string(forKey: "baseLanguageCode"),
           let base = LayRunaLanguage.find(byCode: baseCode) {
            self.baseLanguage = base
        }
        
        // Target language
        if let targetCode = defaults.string(forKey: "targetLanguageCode"),
           let target = LayRunaLanguage.find(byCode: targetCode) {
            self.targetLanguage = target
        }
        
        // Card display preference
        self.showTargetLanguageFirst = defaults.bool(forKey: "showTargetLanguageFirst")
        
        // Display name
        if let name = defaults.string(forKey: "user_display_name") {
            self.displayName = name
        }
        
        // ✅ FIX: Update LocalizationService with restored base language
        // This ensures UI strings display in the user's chosen base language after login
        if let baseDbCode = defaults.string(forKey: "baseLanguageDbCode") {
            LocalizationService.shared.setLanguage(baseDbCode)
            print("🌍 LocalizationService updated to: \(baseDbCode)")
        }
        
        print("📱 UserSession language preferences reloaded: \(baseLanguage.name) → \(targetLanguage.name)")
    }

    // MARK: - Language Preferences
    
    /// The user's native/base language (what they know)
    @Published var baseLanguage: LayRunaLanguage {
        didSet {
            UserDefaults.standard.set(baseLanguage.code, forKey: "baseLanguageCode")
            UserDefaults.standard.set(baseLanguage.name, forKey: "baseLanguageName")
            UserDefaults.standard.set(baseLanguage.shortCode, forKey: "baseLanguageDbCode")
            
            // ✅ FIX: Update LocalizationService when base language changes
            LocalizationService.shared.setLanguage(baseLanguage.shortCode)
            
            // Clear translation cache when base language changes
            Task { @MainActor in
                CardTranslationService.shared.clearCache()
            }
            print("🌍 Base language changed to: \(baseLanguage.name)")
        }
    }
    
    /// The user's target language (what they're learning). Code is full locale (e.g. es-ES, es-MX) for region-aware TTS/tutors.
    @Published var targetLanguage: LayRunaLanguage {
        didSet {
            UserDefaults.standard.set(targetLanguage.code, forKey: "targetLanguageCode")
            UserDefaults.standard.set(targetLanguage.name, forKey: "targetLanguageName")
            UserDefaults.standard.set(targetLanguage.shortCode, forKey: "targetLanguageDbCode")
        }
    }
    
    /// Convenience: target language name for display
    var targetLanguageName: String { targetLanguage.name }
    var baseLanguageName: String { baseLanguage.name }
    
    /// Convenience: language codes for APIs
    var targetLanguageCode: String { targetLanguage.code }
    var baseLanguageCodeValue: String { baseLanguage.code }
    var targetLanguageShortCode: String { targetLanguage.shortCode }
    var baseLanguageShortCode: String { baseLanguage.shortCode }
    
    // MARK: - Card Display Preferences
    
    /// When true, cards show target language first (reversed mode)
    /// Default is false: show base language first (normal study mode)
    @Published var showTargetLanguageFirst: Bool {
        didSet {
            UserDefaults.standard.set(showTargetLanguageFirst, forKey: "showTargetLanguageFirst")
        }
    }
    
    /// User-friendly description of current card mode
    var cardModeDescription: String {
        if showTargetLanguageFirst {
            return "See \(targetLanguageName) → Say \(baseLanguageName)"
        } else {
            return "See \(baseLanguageName) → Say \(targetLanguageName)"
        }
    }

    // MARK: - Tutor selection

    /// The currently active AI tutor personality for this user.
    @Published var activeTutor: TutorPersonality

    /// Convenience: the tutor's id.
    var activeTutorId: String { activeTutor.id }

    /// Convenience: avatar style derived from the active tutor.
    var activeTutorAvatarStyle: TutorAvatarStyle {
        activeTutor.defaultAvatarStyle
    }

    // MARK: - Init

    private init() {
        // Initialize subscription manager first
        self.subscriptionManager = LayRunaSubscriptionManager()
        
        // Initialize with authenticated user ID if available, otherwise device ID
        if let cachedIdString = UserDefaults.standard.string(forKey: "authenticated_user_id"),
           let cachedId = UUID(uuidString: cachedIdString) {
            self.userId = cachedId
        } else {
            // Create or get device-specific ID for offline/anonymous use
            let deviceKey = "LayRuna_device_user_id"
            if let existing = UserDefaults.standard.string(forKey: deviceKey),
               let uuid = UUID(uuidString: existing) {
                self.userId = uuid
            } else {
                let newId = UUID()
                UserDefaults.standard.set(newId.uuidString, forKey: deviceKey)
                self.userId = newId
            }
        }
        
        // Load email if cached
        self.userEmail = nil  // Will be set by auth observer
        
        // Load preferences from UserDefaults
        let defaults = UserDefaults.standard
        
        // Load display name (with fallback to "Learner"; Home shows localized "home.learner" when empty/default)
        self.displayName = defaults.string(forKey: "user_display_name") ?? "Learner"
        
        // Base language
        if let baseCode = defaults.string(forKey: "baseLanguageCode"),
           let base = LayRunaLanguage.find(byCode: baseCode) {
            self.baseLanguage = base
        } else {
            self.baseLanguage = LayRunaLanguage.detectDeviceLanguage()
        }
        
        // Target language
        if let targetCode = defaults.string(forKey: "targetLanguageCode"),
           let target = LayRunaLanguage.find(byCode: targetCode) {
            self.targetLanguage = target
        } else {
            self.targetLanguage = LayRunaLanguage.defaultTarget
        }
        
        // Card display preference (default: false = show base language first)
        self.showTargetLanguageFirst = defaults.bool(forKey: "showTargetLanguageFirst")

        // Restore last chosen tutor from UserDefaults if possible.
        if
            let personalityId = defaults.string(forKey: "tutorPersonalityId"),
            let personality = TutorPersonalityLibrary.get(by: personalityId)
        {
            self.activeTutor = personality
        } else if let first = TutorPersonalityLibrary.all.first {
            self.activeTutor = first
        } else {
            // Hard fallback if the library is unexpectedly empty.
            self.activeTutor = TutorPersonality(
                id: "fallback",
                displayNameKey: "tutor.fallback.name",
                descriptionKey: "tutor.fallback.description",
                toneStyle: "warm",
                teachingStyle: "encourager",
                energyLevel: "medium",
                avatarMoodProfile: ["neutral"],
                voiceProfile: "default-01"
            )
        }
        
        // Set up auth state observation
        setupAuthObserver()
        
        // ✅ FIX: Manually sync LocalizationService since didSet doesn't fire during init
        // This ensures UI strings are in the correct language on app relaunch
        LocalizationService.shared.setLanguage(baseLanguage.shortCode)
    }
    
    // MARK: - Auth Observer
    
    private func setupAuthObserver() {
        // Observe auth state changes and update session accordingly
        Task { @MainActor in
            // Initial check
            if let user = LayRunaAuthService.shared.authState.user {
                updateFromAuth(user: user)
            }
        }
    }

    // MARK: - Language API

    /// Set the base language
    func setBaseLanguage(_ language: LayRunaLanguage) {
        baseLanguage = language
    }
    
    /// Set the target language
    func setTargetLanguage(_ language: LayRunaLanguage) {
        targetLanguage = language
    }
    
    /// Toggle card orientation preference
    func toggleCardOrientation() {
        showTargetLanguageFirst.toggle()
    }

    // MARK: - Tutor API

    /// Set the active tutor and persist the choice.
    func setActiveTutor(_ personality: TutorPersonality) {
        setActiveTutor(personality, syncToCloud: true)
    }

    /// `syncToCloud: false` when applying a value that came from the cloud (avoids a write-back).
    func setActiveTutor(_ personality: TutorPersonality, syncToCloud: Bool) {
        activeTutor = personality
        UserDefaults.standard.set(personality.id, forKey: "tutorPersonalityId")
        if syncToCloud {
            Task { await LayRunaAuthService.shared.saveStudyPreferences(tutorPersonalityId: personality.id) }
        }
    }

    /// Set the active tutor by id if it exists in the library.
    func setActiveTutor(byId id: String, syncToCloud: Bool = true) {
        guard let personality = TutorPersonalityLibrary.get(by: id) else { return }
        setActiveTutor(personality, syncToCloud: syncToCloud)
    }
    
    // MARK: - Premium Features
    
    /// Check if user can access a premium feature
    func canAccess(_ feature: LayRunaSubscriptionManager.PremiumFeature) -> Bool {
        return subscriptionManager.canAccessFeature(feature)
    }
    
    /// Track usage for paywall triggers
    func trackDeckUsage() {
        subscriptionManager.trackDeckUsage()
    }
    
    /// Check if user has reached daily limit (respects TestFlight bypass)
    var hasReachedDailyLimit: Bool {
        return subscriptionManager.hasReachedDailyLimit()
    }
}
