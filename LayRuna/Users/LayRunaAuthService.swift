// LayRunaAuthService.swift
// LayRuna - Authentication Service
// Handles Email/Password + Apple Sign In via Supabase Auth
// UPDATED JAN 8: Fresh install detection to handle app reinstalls

import Foundation
import SwiftUI
import Combine
import Supabase
import AuthenticationServices
import CryptoKit
import Security

// MARK: - Auth State

enum AuthState: Equatable {
    case unknown      // Initial state, checking session
    case signedOut    // No user signed in
    case signedIn(LayRunaUser)  // User is authenticated
    
    var isSignedIn: Bool {
        if case .signedIn = self { return true }
        return false
    }
    
    var user: LayRunaUser? {
        if case .signedIn(let user) = self { return user }
        return nil
    }
}

// MARK: - User Model

struct LayRunaUser: Equatable, Identifiable {
    let id: UUID
    let email: String?
    let displayName: String?
    let avatarURL: String?
    let createdAt: Date?
    
    /// User's initials for avatar display
    var initials: String {
        if let name = displayName, !name.isEmpty {
            let parts = name.split(separator: " ")
            if parts.count >= 2 {
                return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased()
            } else {
                return String(name.prefix(2)).uppercased()
            }
        } else if let email = email {
            return String(email.prefix(2)).uppercased()
        }
        return "VX"
    }
}

// MARK: - Auth Error

enum LayRunaAuthError: LocalizedError {
    case invalidEmail
    case weakPassword
    case emailAlreadyInUse
    case invalidCredentials
    case networkError
    case appleSignInFailed(String)
    /// Supabase anon key is missing (placeholder or empty). Add real key in Secrets.xcconfig.
    case apiKeyNotConfigured
    case unknown(String)
    
    var errorDescription: String? {
        switch self {
        case .invalidEmail:
            return "Please enter a valid email address."
        case .weakPassword:
            return "Password must be at least 6 characters."
        case .emailAlreadyInUse:
            return "An account with this email already exists."
        case .invalidCredentials:
            return "Invalid email or password."
        case .networkError:
            return "Network error. Please check your connection."
        case .apiKeyNotConfigured:
            return "Supabase API key is not set. Copy Secrets.template.xcconfig to Secrets.xcconfig, add your SUPABASE_ANON_KEY, then in LayRuna.xcconfig uncomment the line: #include \"Secrets.xcconfig\". See CONFIG.md in the project."
        case .appleSignInFailed(let reason):
            return "Apple Sign In failed: \(reason)"
        case .unknown(let message):
            return message
        }
    }
}

// MARK: - Profile Response (for placement sync)

private struct ProfileWithPlacement: Codable {
    let hasCompletedPlacement: Bool?
    let placementLevel: String?
    let targetLanguage: String?
    let targetLanguageName: String?
    let baseLanguage: String?
    let baseLanguageName: String?
    let subscriptionTier: String?
    let subscriptionExpiresAt: String?
    let tutorPersonalityId: String?
    let learningPace: String?

    enum CodingKeys: String, CodingKey {
        case hasCompletedPlacement = "has_completed_placement"
        case placementLevel = "placement_level"
        case targetLanguage = "target_language"
        case targetLanguageName = "target_language_name"
        case baseLanguage = "base_language"
        case baseLanguageName = "base_language_name"
        case subscriptionTier = "subscription_tier"
        case subscriptionExpiresAt = "subscription_expires_at"
        case tutorPersonalityId = "tutor_personality_id"
        case learningPace = "learning_pace"
    }
}

private struct EmptyResponse: Decodable {}

// MARK: - Keychain Helper (for fresh install detection)

private enum KeychainHelper {
    static let service = "com.LayRuna.x.auth"
    static let installKey = "has_completed_install"
    
    /// Check if this is a fresh install (app was deleted and reinstalled)
    static func isFreshInstall() -> Bool {
        // Check UserDefaults for launch flag
        let hasLaunchedBefore = UserDefaults.standard.bool(forKey: "has_launched_before")
        
        // Check Keychain for persistent install marker
        let hasKeychainMarker = getKeychainValue(forKey: installKey) != nil
        
        // Fresh install = Keychain has marker (persists through deletion) but UserDefaults doesn't
        // This means app was deleted and reinstalled
        if hasKeychainMarker && !hasLaunchedBefore {
            print("🔐 FRESH INSTALL DETECTED: Keychain exists but UserDefaults was wiped")
            return true
        }
        
        return false
    }
    
    /// Mark that app has been installed (call after successful auth setup)
    static func markInstallComplete() {
        // Set UserDefaults flag (wiped on uninstall)
        UserDefaults.standard.set(true, forKey: "has_launched_before")
        
        // Set Keychain marker (persists through uninstall)
        setKeychainValue("1", forKey: installKey)
        
        print("🔐 Install marked complete in both UserDefaults and Keychain")
    }
    
    /// Clear install markers (call on sign out)
    static func clearInstallMarkers() {
        UserDefaults.standard.removeObject(forKey: "has_launched_before")
        deleteKeychainValue(forKey: installKey)
        print("🔐 Install markers cleared")
    }
    
    // MARK: - Keychain Operations
    
    private static func setKeychainValue(_ value: String, forKey key: String) {
        let data = value.data(using: .utf8)!
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data
        ]
        
        // Delete existing item first
        SecItemDelete(query as CFDictionary)
        
        // Add new item
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            print("⚠️ Keychain set failed: \(status)")
        }
    }
    
    private static func getKeychainValue(forKey key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        if status == errSecSuccess, let data = result as? Data {
            return String(data: data, encoding: .utf8)
        }
        return nil
    }
    
    private static func deleteKeychainValue(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Auth Service

@MainActor
final class LayRunaAuthService: ObservableObject {
    
    // MARK: - Singleton
    static let shared = LayRunaAuthService()
    
    // MARK: - Published State
    @Published private(set) var authState: AuthState = .unknown
    @Published private(set) var isLoading = false
    @Published private(set) var isRestoringProgress = false  // NEW: Track restoration state
    @Published var errorMessage: String?
    
    // MARK: - Private
    private let supabase: SupabaseClient
    private var authStateTask: Task<Void, Never>?
    private var hasRestoredThisSession = false  // Prevent multiple restores
    private var lastProcessedUserId: UUID?  // Track which user we've already processed
    private var lastRestoreTime: Date?  // Debounce restores
    
    // For Apple Sign In
    private var currentNonce: String?
    
    // MARK: - Init
    
    private init() {
        self.supabase = LayRunaSupabaseService.shared.client
        setupAuthStateListener()
    }
    
    deinit {
        authStateTask?.cancel()
    }
    
    // MARK: - Auth State Listener
    
    private func setupAuthStateListener() {
        authStateTask = Task { [weak self] in
            guard let self = self else { return }
            
            // Check initial session
            await self.checkSession()
            
            // Listen for auth state changes
            for await (event, session) in self.supabase.auth.authStateChanges {
                await MainActor.run {
                    print("🔐 Auth event: \(event)")
                    
                    switch event {
                    case .initialSession, .signedIn:
                        if let session = session {
                            // DEBOUNCE: Skip if we just processed this user
                            let userId = session.user.id
                            if userId == self.lastProcessedUserId,
                               let lastTime = self.lastRestoreTime,
                               Date().timeIntervalSince(lastTime) < 5.0 {
                                print("🔐 Skipping duplicate auth event (debounced)")
                                return
                            }
                            self.handleSignIn(session: session)
                        }
                    case .signedOut, .userDeleted:
                        self.authState = .signedOut
                    case .tokenRefreshed:
                        // Token refreshed, user still signed in
                        break
                    case .userUpdated:
                        // DON'T call handleSignIn here - it causes infinite loop!
                        // handleSignIn → syncUserProfile → updates user → userUpdated → loop
                        // Just update the display name if changed
                        if let session = session {
                            let displayName = session.user.userMetadata["display_name"]?.stringValue
                                ?? session.user.userMetadata["full_name"]?.stringValue
                            if let name = displayName {
                                print("🔐 Display name updated to: \(name)")
                            }
                        }
                    case .passwordRecovery:
                        // 🔧 FIX: Trigger the password reset sheet when Supabase fires recovery event
                        // This happens after auth.session(from: url) succeeds from the deep link
                        print("🔐 Password recovery event received - showing reset sheet")
                        if let session = session {
                            // Establish session so updatePassword will work
                            let user = LayRunaUser(
                                id: session.user.id,
                                email: session.user.email,
                                displayName: session.user.userMetadata["display_name"]?.stringValue
                                    ?? session.user.userMetadata["full_name"]?.stringValue,
                                avatarURL: session.user.userMetadata["avatar_url"]?.stringValue,
                                createdAt: session.user.createdAt
                            )
                            self.authState = .signedIn(user)
                        }
                        // Show the password reset sheet
                        DeepLinkHandler.shared.showPasswordReset = true
                    case .mfaChallengeVerified:
                        break
                    }
                }
            }
        }
    }
    
    private func checkSession() async {
        // CRITICAL: Check for fresh install FIRST
        // If app was deleted and reinstalled, we need to sign out to clear stale sessions
        if KeychainHelper.isFreshInstall() {
            print("🔐 Fresh install detected - clearing stale session")
            do {
                try await supabase.auth.signOut()
            } catch {
                print("🔐 Error clearing stale session: \(error)")
            }
            
            // Clear all local data since app was reinstalled
            clearAllLocalData()
            
            await MainActor.run {
                self.authState = .signedOut
            }
            return
        }
        
        do {
            let session = try await supabase.auth.session
            await MainActor.run {
                self.handleSignIn(session: session)
            }
            
            // Mark install as complete now that we have a valid session
            KeychainHelper.markInstallComplete()
            
        } catch {
            print("🔐 No existing session: \(error.localizedDescription)")
            await MainActor.run {
                self.authState = .signedOut
            }
        }
    }
    
    /// Clear all local data (called on fresh install or sign out)
    private func clearAllLocalData() {
        print("🧹 Clearing all local data...")
        
        // Clear card memory entries
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "LayRuna_custom_phrase_cards")
        let allKeys = defaults.dictionaryRepresentation().keys
        for key in allKeys {
            if key.hasPrefix("card_memory_") ||
               key.hasPrefix("layer_progress_") ||
               key.hasPrefix("cafe_session_") ||
               key.hasPrefix("deck_") {
                defaults.removeObject(forKey: key)
            }
        }
        
        // Clear user session data
        UserSession.shared.clearAuthData()

        // Drop any server-granted membership so it doesn't carry to the next account on this device
        UserSession.shared.subscriptionManager.clearServerTier()
        
        // Clear progress cache
        ProgressService.shared.clearCache()
        
        Task { @MainActor in
            CustomPhraseStore.shared.clearAndLoadGuest()
        }
        
        print("🧹 Local data cleared")
    }
    
    private func handleSignIn(session: Session) {
        let supaUser = session.user
        
        let user = LayRunaUser(
            id: supaUser.id,
            email: supaUser.email,
            displayName: supaUser.userMetadata["display_name"]?.stringValue 
                ?? supaUser.userMetadata["full_name"]?.stringValue
                ?? supaUser.userMetadata["name"]?.stringValue,
            avatarURL: supaUser.userMetadata["avatar_url"]?.stringValue,
            createdAt: supaUser.createdAt
        )
        
        authState = .signedIn(user)
        errorMessage = nil
        
        print("🔐 Signed in as: \(user.email ?? "unknown") (ID: \(user.id))")
        
        // Mark install complete
        KeychainHelper.markInstallComplete()
        
        // DEBOUNCE CHECK: Skip if we already processed this user recently
        if user.id == lastProcessedUserId && hasRestoredThisSession {
            print("🔐 Already restored for this user, skipping duplicate")
            isRestoringProgress = false
            return
        }
        
        // Set tracking BEFORE starting async work to prevent race conditions
        lastProcessedUserId = user.id
        lastRestoreTime = Date()
        hasRestoredThisSession = true
        
        // Show loading until restore completes so language/preferences are applied before main app appears
        isRestoringProgress = true
        
        // Sync user profile and restore progress (only once)
        Task {
            await syncUserProfile(user)
            await restoreUserProgress(userId: user.id)
        }
    }
    
    /// Restore user's progress from Supabase after sign in
    private func restoreUserProgress(userId: UUID) async {
        print("📥 Restoring user progress from cloud...")
        
        await MainActor.run {
            isRestoringProgress = true
        }
        
        defer {
            Task { @MainActor in
                isRestoringProgress = false
                print("✅ Progress restoration complete")
            }
        }
        
        // 1. Restore placement status and language preferences from profiles table
        do {
            let response: [ProfileWithPlacement] = try await supabase
                .from("profiles")
                .select("has_completed_placement, placement_level, target_language, target_language_name, base_language, base_language_name, subscription_tier, subscription_expires_at, tutor_personality_id, learning_pace")
                .eq("id", value: userId.uuidString)
                .execute()
                .value
            
            if let profile = response.first {
                // Apply server-granted membership tier (max(Apple, server) is resolved inside).
                // Runs regardless of placement status so comps/testers are honored immediately.
                if let tierRaw = profile.subscriptionTier,
                   let serverTier = LayRunaSubscriptionManager.SubscriptionTier(rawValue: tierRaw) {
                    let expiry = profile.subscriptionExpiresAt.flatMap { Self.parseISODate($0) }
                    await MainActor.run {
                        UserSession.shared.subscriptionManager.applyServerTier(serverTier, expiresAt: expiry)
                    }
                    print("✅ Server membership tier applied: \(serverTier.rawValue)")
                }

                // Restore tutor + pace chosen on another device (web or another iPhone).
                if let tutorId = profile.tutorPersonalityId {
                    await MainActor.run {
                        UserSession.shared.setActiveTutor(byId: tutorId, syncToCloud: false)
                    }
                }
                if let pace = profile.learningPace {
                    await MainActor.run {
                        UserDefaults.standard.set(pace, forKey: "goal_station_pace")
                    }
                }

                // Restore placement completion status
                if profile.hasCompletedPlacement == true {
                    await MainActor.run {
                        UserDefaults.standard.set(true, forKey: "hasCompletedPlacement")
                    }
                    print("✅ Placement status restored: completed")
                    
                    // Restore placement when local is unset, placeholder (L0), or not a known placement code.
                    // @AppStorage default "L0" is not a real placement — must not block cloud restore after sign-in.
                    let localLevel = UserDefaults.standard.string(forKey: "placementLevelCode")?.trimmingCharacters(in: .whitespaces)
                    let rawLocal = localLevel ?? ""
                    // L1–L5 from old assessment; 1a, 2a, 4a, 7a, 10a from CEFR placement
                    let validPlacementLevels = ["L1", "L2", "L3", "L4", "L5", "L1a", "L1b", "1a", "2a", "4a", "7a", "10a"]
                    let isUnsetOrPlaceholder = rawLocal.isEmpty || rawLocal.uppercased() == "L0"
                    let hasValidLocalPlacement = !isUnsetOrPlaceholder && validPlacementLevels.contains(rawLocal)
                    if let level = profile.placementLevel, !hasValidLocalPlacement {
                        await MainActor.run {
                            UserDefaults.standard.set(level, forKey: "placementLevelCode")
                        }
                        print("✅ Placement level restored: \(level)")
                    } else if hasValidLocalPlacement {
                        print("✅ Keeping local placement level (\(localLevel ?? "nil")) — not overwriting with cloud")
                    }
                    
                    // Restore target language (full locale e.g. "es-MX" or legacy short "es")
                    if let language = profile.targetLanguage,
                       let languageName = profile.targetLanguageName,
                       isValidLanguagePair(code: language, name: languageName) {
                        await MainActor.run {
                            let fullCode: String
                            let dbCode: String
                            if language.contains("-") {
                                fullCode = language
                                dbCode = String(language.prefix(2))
                            } else {
                                dbCode = language
                                fullCode = languageDbCodeToFullCode(language)
                            }
                            UserDefaults.standard.set(dbCode, forKey: "targetLanguageDbCode")
                            UserDefaults.standard.set(fullCode, forKey: "targetLanguageCode")
                            UserDefaults.standard.set(languageName, forKey: "targetLanguageName")
                        }
                        print("✅ Target language restored: \(languageName) (\(language))")
                    } else if let language = profile.targetLanguage {
                        print("⚠️ Skipping invalid target language: code=\(language), name=\(profile.targetLanguageName ?? "nil")")
                    }
                    
                    // Restore base language (db code)
                    // VALIDATE: Only restore if code and name are consistent
                    if let baseLanguage = profile.baseLanguage,
                       let baseLanguageName = profile.baseLanguageName,
                       isValidLanguagePair(code: baseLanguage, name: baseLanguageName) {
                        await MainActor.run {
                            UserDefaults.standard.set(baseLanguage, forKey: "baseLanguageDbCode")
                            let fullCode = languageDbCodeToFullCode(baseLanguage)
                            UserDefaults.standard.set(fullCode, forKey: "baseLanguageCode")
                            UserDefaults.standard.set(baseLanguageName, forKey: "baseLanguageName")
                        }
                        print("✅ Base language restored: \(baseLanguageName) (\(baseLanguage))")
                    } else if let baseLanguage = profile.baseLanguage {
                        print("⚠️ Skipping invalid base language: code=\(baseLanguage), name=\(profile.baseLanguageName ?? "nil")")
                    }
                    
                    // CRITICAL: Reload UserSession with restored language preferences
                    await MainActor.run {
                        UserSession.shared.reloadLanguagePreferences()
                    }
                    
                    // MIGRATION: If cloud has default/null language values but local has real values,
                    // push local to cloud (handles users who onboarded before language sync was added)
                    let cloudHasDefaults = (profile.targetLanguage == nil || profile.targetLanguage == "es") &&
                                           (profile.baseLanguage == nil || profile.baseLanguage == "en")
                    let localTargetFull = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
                    let localBase = UserDefaults.standard.string(forKey: "baseLanguageDbCode") ?? "en"
                    let localTargetName = UserDefaults.standard.string(forKey: "targetLanguageName") ?? "Spanish"
                    let localBaseName = UserDefaults.standard.string(forKey: "baseLanguageName") ?? "English"
                    
                    // If local values differ from defaults, sync them to cloud (use full locale for target)
                    if cloudHasDefaults && (localTargetFull != "es-ES" || localBase != "en") {
                        print("🔄 MIGRATION: Syncing local language prefs to cloud (cloud had defaults)")
                        await saveLanguagePreferences(
                            targetLanguageCode: localTargetFull,
                            targetLanguageName: localTargetName,
                            baseLanguageCode: localBase,
                            baseLanguageName: localBaseName
                        )
                    }
                } else {
                    print("📝 No placement completed yet - will show onboarding")
                }
            }
        } catch {
            print("⚠️ Failed to restore placement status: \(error)")
        }
        
        // 2. Load overall progress (includes layer progress)
        await ProgressService.shared.loadProgress()
        print("✅ Progress restored from cloud")
        
        // 2.5 AUTO-REPAIR: Fix any layers with progress but missing café completion
        await repairMissingCafeCompletions()
        
        // 3. Load card memory from cloud
        await CardMemoryService.shared.restoreFromCloud(userId: userId.uuidString)
        print("✅ Card memory restored from cloud")
        
        // 4. Load tutor memory from cloud
        await TutorMemoryService.shared.restoreFromCloud(userId: userId.uuidString)
        print("✅ Tutor memory restored from cloud")
        
        // 5. Load custom phrases from cloud (per-user so profiles don't mix on same device)
        await Task { @MainActor in
            await CustomPhraseStore.shared.loadFromSupabase(userId: userId)
            print("✅ Custom phrases restored from cloud")
        }.value
    }
    
    /// Auto-repair: If user has 90%+ progress on a layer but café is not marked complete,
    /// automatically mark it complete. This fixes data loss from reinstalls.
    private func repairMissingCafeCompletions() async {
        print("🔧 Checking for missing café completions...")
        
        let allLayers = LayerMethodCurriculum.allLayersSorted
        var repairedCount = 0
        
        for layer in allLayers {
            let code = layer.code
            let codeLower = code.lowercased()
            
            // Check progress
            let progressExact = UserDefaults.standard.double(forKey: "layer_progress_\(code)")
            let progressLower = UserDefaults.standard.double(forKey: "layer_progress_\(codeLower)")
            let progress = max(progressExact, progressLower)
            
            // Check café completion
            let cafeExact = UserDefaults.standard.bool(forKey: "cafe_completed_\(code)")
            let cafeLower = UserDefaults.standard.bool(forKey: "cafe_completed_\(codeLower)")
            let cafeCompleted = cafeExact || cafeLower
            
            // If progress >= 90% but café not marked complete, repair it
            if progress >= 0.9 && !cafeCompleted {
                print("🔧 REPAIRING: Layer \(code) has \(Int(progress * 100))% progress but café not marked complete")
                
                // Mark as completed locally
                UserDefaults.standard.set(true, forKey: "cafe_completed_\(code)")
                UserDefaults.standard.set(true, forKey: "cafe_completed_\(codeLower)")
                
                repairedCount += 1
            }
        }
        
        if repairedCount > 0 {
            UserDefaults.standard.synchronize()
            print("🔧 Auto-repaired \(repairedCount) café completions")
        } else {
            print("✅ No café repairs needed")
        }
    }
    
    /// Save placement completion status to cloud
    func savePlacementStatus(completed: Bool, level: String? = nil, language: String? = nil) async {
        guard let userId = authState.user?.id else {
            print("⚠️ Cannot save placement - no user signed in")
            return
        }
        
        // Use AnyEncodable to support mixed types (bool, string)
        var updateData: [String: AnyEncodable] = [
            "has_completed_placement": AnyEncodable(completed),
            "updated_at": AnyEncodable(ISO8601DateFormatter().string(from: Date()))
        ]
        
        if let level = level {
            updateData["placement_level"] = AnyEncodable(level)
        }
        
        if let language = language {
            updateData["target_language"] = AnyEncodable(language)
        }
        
        do {
            try await supabase
                .from("profiles")
                .update(updateData)
                .eq("id", value: userId.uuidString)
                .execute()
            
            print("☁️ Placement status synced to cloud: completed=\(completed)")
        } catch {
            print("⚠️ Failed to sync placement status: \(error)")
        }
    }
    
    /// Save language preferences to cloud (called when user changes language)
    func saveLanguagePreferences(
        targetLanguageCode: String,
        targetLanguageName: String,
        baseLanguageCode: String,
        baseLanguageName: String
    ) async {
        guard let userId = authState.user?.id else {
            print("⚠️ Cannot save language prefs - no user signed in")
            return
        }
        
        let updateData: [String: AnyEncodable] = [
            "target_language": AnyEncodable(targetLanguageCode),
            "target_language_name": AnyEncodable(targetLanguageName),
            "base_language": AnyEncodable(baseLanguageCode),
            "base_language_name": AnyEncodable(baseLanguageName),
            "updated_at": AnyEncodable(ISO8601DateFormatter().string(from: Date()))
        ]
        
        do {
            try await supabase
                .from("profiles")
                .update(updateData)
                .eq("id", value: userId.uuidString)
                .execute()
            
            print("☁️ Language preferences synced to cloud: \(baseLanguageName) → \(targetLanguageName)")
        } catch {
            print("⚠️ Failed to sync language preferences: \(error)")
        }
    }
    
    /// Save the chosen tutor and/or Goal Station pace so other devices (and the web app) use them.
    func saveStudyPreferences(tutorPersonalityId: String? = nil, learningPace: String? = nil) async {
        guard let userId = authState.user?.id else { return }
        var updateData: [String: AnyEncodable] = ["updated_at": AnyEncodable(ISO8601DateFormatter().string(from: Date()))]
        if let tutorPersonalityId { updateData["tutor_personality_id"] = AnyEncodable(tutorPersonalityId) }
        if let learningPace { updateData["learning_pace"] = AnyEncodable(learningPace) }
        guard updateData.count > 1 else { return }
        do {
            try await supabase
                .from("profiles")
                .update(updateData)
                .eq("id", value: userId.uuidString)
                .execute()
            print("☁️ Study preferences synced: tutor=\(tutorPersonalityId ?? "-") pace=\(learningPace ?? "-")")
        } catch {
            print("⚠️ Failed to sync study preferences: \(error)")
        }
    }

    /// Parse a Postgres timestamptz string (e.g. "2026-07-26T12:00:00+00:00" or with fractional
    /// seconds) into a Date. Returns nil if unparseable.
    static func parseISODate(_ raw: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFraction.date(from: raw) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }

    /// Helper: Convert 2-letter db code to full TTS code
    private func languageDbCodeToFullCode(_ dbCode: String) -> String {
        switch dbCode.lowercased() {
        case "en": return "en-US"
        case "es": return "es-ES"
        case "fr": return "fr-FR"
        case "de": return "de-DE"
        case "it": return "it-IT"
        case "pt": return "pt-PT"
        case "ca": return "ca-ES"
        case "ja": return "ja-JP"
        case "ko": return "ko-KR"
        case "zh": return "zh-CN"
        case "ru": return "ru-RU"
        case "ar": return "ar-SA"
        case "nl": return "nl-NL"
        case "hi": return "hi-IN"
        default: return "\(dbCode)-\(dbCode.uppercased())"
        }
    }
    
    /// Validate that language code matches language name
    private func isValidLanguagePair(code: String, name: String) -> Bool {
        let expectedNames: [String: [String]] = [
            "en": ["English"],
            "es": ["Spanish", "Español"],
            "fr": ["French", "Français"],
            "de": ["German", "Deutsch"],
            "it": ["Italian", "Italiano"],
            "pt": ["Portuguese", "Português"],
            "ca": ["Catalan", "Català"],
            "ja": ["Japanese", "日本語"],
            "ko": ["Korean", "한국어"],
            "zh": ["Chinese", "中文", "Mandarin"],
            "ru": ["Russian", "Русский"],
            "ar": ["Arabic", "العربية"],
            "nl": ["Dutch", "Nederlands"],
            "hi": ["Hindi", "हिन्दी"]
        ]
        
        guard let validNames = expectedNames[code.lowercased()] else {
            // Unknown code - accept any name
            return true
        }
        
        return validNames.contains { name.lowercased().contains($0.lowercased()) }
    }
    
    // MARK: - Email/Password Auth
    
    /// Sign up with email and password
    func signUp(email: String, password: String, displayName: String) async throws {
        guard !LayRunaConfig.supabaseAnonKey.isEmpty else {
            throw LayRunaAuthError.apiKeyNotConfigured
        }
        guard isValidEmail(email) else {
            throw LayRunaAuthError.invalidEmail
        }
        guard password.count >= 6 else {
            throw LayRunaAuthError.weakPassword
        }
        
        isLoading = true
        errorMessage = nil
        
        defer { isLoading = false }
        
        do {
            let response = try await supabase.auth.signUp(
                email: email,
                password: password,
                data: [
                    "display_name": .string(displayName)
                ]
            )
            
            // Check if email confirmation is required
            if response.session != nil {
                print("🔐 Sign up successful, session created")
                // Session will be handled by auth state listener
            } else {
                print("🔐 Sign up successful, confirmation email sent")
                // User needs to confirm email
                throw LayRunaAuthError.unknown("Please check your email to confirm your account.")
            }
            
        } catch let error as AuthError {
            throw mapAuthError(error)
        } catch let error as LayRunaAuthError {
            throw error
        } catch {
            throw LayRunaAuthError.unknown(error.localizedDescription)
        }
    }
    
    /// Sign in with email and password
    func signIn(email: String, password: String) async throws {
        guard !LayRunaConfig.supabaseAnonKey.isEmpty else {
            throw LayRunaAuthError.apiKeyNotConfigured
        }
        guard isValidEmail(email) else {
            throw LayRunaAuthError.invalidEmail
        }
        
        isLoading = true
        errorMessage = nil
        
        defer { isLoading = false }
        
        do {
            try await supabase.auth.signIn(
                email: email,
                password: password
            )
            print("🔐 Sign in successful")
            // Session will be handled by auth state listener
            
        } catch let error as AuthError {
            throw mapAuthError(error)
        } catch {
            throw LayRunaAuthError.unknown(error.localizedDescription)
        }
    }
    
    /// Send password reset email
    func sendPasswordReset(email: String) async throws {
        guard !LayRunaConfig.supabaseAnonKey.isEmpty else {
            throw LayRunaAuthError.apiKeyNotConfigured
        }
        guard isValidEmail(email) else {
            throw LayRunaAuthError.invalidEmail
        }
        
        isLoading = true
        errorMessage = nil
        
        defer { isLoading = false }
        
        do {
            try await supabase.auth.resetPasswordForEmail(
                email,
                redirectTo: URL(string: "layruna://reset-password")
            )
            print("🔐 Password reset email sent")
        } catch let error as AuthError {
            throw mapAuthError(error)
        } catch {
            throw LayRunaAuthError.unknown(error.localizedDescription)
        }
    }
    
    // MARK: - Apple Sign In
    
    /// Generate a random nonce for Apple Sign In
    func generateNonce() -> String {
        let nonce = randomNonceString()
        currentNonce = nonce
        return sha256(nonce)
    }
    
    /// Handle Apple Sign In credential
    func handleAppleSignIn(credential: ASAuthorizationAppleIDCredential) async throws {
        guard !LayRunaConfig.supabaseAnonKey.isEmpty else {
            throw LayRunaAuthError.apiKeyNotConfigured
        }
        guard let nonce = currentNonce else {
            throw LayRunaAuthError.appleSignInFailed("Invalid state: nonce not found")
        }
        
        guard let appleIDToken = credential.identityToken,
              let idTokenString = String(data: appleIDToken, encoding: .utf8) else {
            throw LayRunaAuthError.appleSignInFailed("Unable to fetch identity token")
        }
        
        isLoading = true
        errorMessage = nil
        
        defer { 
            isLoading = false
            currentNonce = nil
        }
        
        do {
            // Get display name from Apple credential (only available on first sign in)
            var displayName: String? = nil
            if let fullName = credential.fullName {
                let givenName = fullName.givenName ?? ""
                let familyName = fullName.familyName ?? ""
                displayName = [givenName, familyName]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                if displayName?.isEmpty == true {
                    displayName = nil
                }
            }
            
            try await supabase.auth.signInWithIdToken(
                credentials: .init(
                    provider: .apple,
                    idToken: idTokenString,
                    nonce: nonce
                )
            )
            
            print("🔐 Apple Sign In successful")
            
            // Update display name if we got one from Apple
            if let name = displayName {
                _ = try? await updateDisplayName(name)
            }
            
        } catch let error as AuthError {
            throw mapAuthError(error)
        } catch {
            throw LayRunaAuthError.appleSignInFailed(error.localizedDescription)
        }
    }
    
    // MARK: - Sign Out
    
    func signOut() async throws {
        isLoading = true
        errorMessage = nil
        
        defer { isLoading = false }
        
        do {
            try await supabase.auth.signOut()
            print("🔐 Signed out")
            
            // Reset restore flag for next sign in
            hasRestoredThisSession = false
            
            // Clear local data (tutor memory must be per-user — clear all slots before next login)
            await clearLocalUserData()
            
        } catch {
            throw LayRunaAuthError.unknown(error.localizedDescription)
        }
    }
    
    // MARK: - Profile Management
    
    /// Update user's display name
    func updateDisplayName(_ name: String) async throws {
        guard case .signedIn = authState else { return }
        
        do {
            try await supabase.auth.update(user: .init(
                data: ["display_name": .string(name)]
            ))
            
            // Also update in profiles table
            if let userId = authState.user?.id {
                _ = try? await supabase
                    .from("profiles")
                    .update(["display_name": name, "updated_at": ISO8601DateFormatter().string(from: Date())])
                    .eq("id", value: userId.uuidString)
                    .execute()
            }
            
            print("🔐 Display name updated to: \(name)")
        } catch {
            print("⚠️ Failed to update display name: \(error)")
            throw LayRunaAuthError.unknown(error.localizedDescription)
        }
    }
    
    /// Update user's password (called from password reset flow)
    func updatePassword(newPassword: String) async throws {
        guard newPassword.count >= 6 else {
            throw LayRunaAuthError.weakPassword
        }
        
        isLoading = true
        defer { isLoading = false }
        
        do {
            try await supabase.auth.update(user: .init(
                password: newPassword
            ))
            print("🔐 Password updated successfully")
        } catch {
            print("⚠️ Failed to update password: \(error)")
            throw LayRunaAuthError.unknown(error.localizedDescription)
        }
    }
    
    /// Reauthenticate user with current password (for sensitive operations)
    func reauthenticate(password: String) async throws {
        guard case .signedIn(let user) = authState,
              let email = user.email else {
            throw LayRunaAuthError.unknown("Not signed in with email")
        }
        
        do {
            // Sign in again to verify password
            _ = try await supabase.auth.signIn(email: email, password: password)
            print("🔐 Reauthentication successful")
        } catch {
            print("⚠️ Reauthentication failed: \(error)")
            throw LayRunaAuthError.invalidCredentials
        }
    }
    
    /// Delete user account and all associated data
    func deleteAccount() async throws {
        guard case .signedIn(let user) = authState else {
            throw LayRunaAuthError.unknown("Not signed in")
        }
        
        isLoading = true
        defer { isLoading = false }
        
        let userId = user.id.uuidString
        
        do {
            // Delete user data from all tables first
            // Note: Order matters due to foreign key constraints
            
            // 1. Delete cafe word usage (references cafe_sessions)
            _ = try? await supabase
                .from("cafe_word_usage")
                .delete()
                .eq("cafe_session_id", value: userId)
                .execute()
            
            // 2. Delete cafe sessions
            _ = try? await supabase
                .from("cafe_sessions")
                .delete()
                .eq("user_id", value: userId)
                .execute()
            
            // 3. Delete vocabulary progress (café word usage tracking)
            _ = try? await supabase
                .from("vocabulary_progress")
                .delete()
                .eq("user_id", value: userId)
                .execute()
            
            // 4. Delete card reviews
            _ = try? await supabase
                .from("card_reviews")
                .delete()
                .eq("user_id", value: userId)
                .execute()
            
            // 5. Delete user deck progress
            _ = try? await supabase
                .from("user_deck_progress")
                .delete()
                .eq("user_id", value: userId)
                .execute()
            
            // 6. Delete tutor memory
            _ = try? await supabase
                .from("tutor_memory")
                .delete()
                .eq("user_id", value: userId)
                .execute()
            
            // 7. Delete user preferences
            _ = try? await supabase
                .from("user_tutor_preferences")
                .delete()
                .eq("user_id", value: userId)
                .execute()
            
            // 8. Delete profile
            _ = try? await supabase
                .from("profiles")
                .delete()
                .eq("id", value: userId)
                .execute()
            
            print("🔐 User data deleted from database")
            
            // Delete the auth user record via privileged Edge Function
            do {
                _ = try await supabase.functions.invoke(
                    "delete-user",
                    options: FunctionInvokeOptions(method: .post)
                ) as EmptyResponse
                print("🔐 Auth user deleted via Edge Function")
            } catch {
                print("⚠️ Edge Function failed; proceeding with sign out: \(error)")
                // Deliberately fall through — table data is already gone; worst case is orphaned auth row
            }
            
            try await supabase.auth.signOut()
            
            await MainActor.run {
                authState = .signedOut
            }
            
            print("🔐 Account deletion completed")
            
        } catch {
            print("⚠️ Failed to delete account: \(error)")
            throw LayRunaAuthError.unknown(error.localizedDescription)
        }
    }
    
    /// Sync user profile to Supabase profiles table
    private func syncUserProfile(_ user: LayRunaUser) async {
        do {
            // Upsert profile (create if not exists, update if exists)
            try await supabase
                .from("profiles")
                .upsert([
                    "id": user.id.uuidString,
                    "email": user.email ?? "",
                    "display_name": user.displayName ?? "",
                    "avatar_url": user.avatarURL ?? "",
                    "updated_at": ISO8601DateFormatter().string(from: Date())
                ])
                .execute()
            
            print("🔐 Profile synced to database")
        } catch {
            print("⚠️ Failed to sync profile: \(error)")
            // Non-fatal, continue anyway
        }
    }
    
    // MARK: - Helpers
    
    private func isValidEmail(_ email: String) -> Bool {
        let emailRegex = #"^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#
        return email.range(of: emailRegex, options: .regularExpression) != nil
    }
    
    private func mapAuthError(_ error: AuthError) -> LayRunaAuthError {
        let message = error.localizedDescription.lowercased()
        
        if message.contains("invalid login") || message.contains("invalid credentials") {
            return .invalidCredentials
        } else if message.contains("already registered") || message.contains("already in use") {
            return .emailAlreadyInUse
        } else if message.contains("network") || message.contains("connection") {
            return .networkError
        } else {
            return .unknown(error.localizedDescription)
        }
    }
    
    private func clearLocalUserData() async {
        await MainActor.run {
            TutorMemoryService.shared.resetLocalStorageForSignOut()
        }
        
        // Clear install markers (so fresh install detection works correctly next time)
        KeychainHelper.clearInstallMarkers()
        
        let defaults = UserDefaults.standard
        
        // Clear progress and user data
        defaults.removeObject(forKey: "hasCompletedPlacement")
        defaults.removeObject(forKey: "LayRuna_has_reset_tracking_after_placement")
        defaults.removeObject(forKey: "hasAccount")
        defaults.removeObject(forKey: "user_display_name")
        defaults.removeObject(forKey: "LayRuna_user_name")
        defaults.removeObject(forKey: "LayRuna_cafe_word_progress")
        defaults.removeObject(forKey: "authenticated_user_id")
        defaults.removeObject(forKey: "LayRuna_custom_phrase_cards")
        
        // Clear custom phrases from memory and load guest (so next profile doesn't see previous user's phrases)
        Task { @MainActor in
            CustomPhraseStore.shared.clearAndLoadGuest()
        }
        
        // Clear placement data
        defaults.removeObject(forKey: "placementLevelCode")
        defaults.removeObject(forKey: "placementLevel")
        defaults.removeObject(forKey: "selectedPlacementLevel")
        
        // Clear XP & Streak
        defaults.removeObject(forKey: "LayRuna_total_xp")
        defaults.removeObject(forKey: "LayRuna_streak_days")
        defaults.removeObject(forKey: "LayRuna_last_activity")
        defaults.removeObject(forKey: "LayRuna_last_streak_date")
        
        // Clear language preferences (FIXED: per-user settings)
        defaults.removeObject(forKey: "targetLanguageCode")
        defaults.removeObject(forKey: "targetLanguageName")
        defaults.removeObject(forKey: "targetLanguageDbCode")
        defaults.removeObject(forKey: "baseLanguageCode")
        defaults.removeObject(forKey: "baseLanguageName")
        defaults.removeObject(forKey: "baseLanguageDbCode")
        defaults.removeObject(forKey: "selectedTargetLanguage")
        
        // Clear ALL prefixed keys (card memory, layer progress, café, etc.)
        let allKeys = defaults.dictionaryRepresentation().keys
        for key in allKeys {
            if key.hasPrefix("card_memory_") ||
               key.hasPrefix("layer_progress_") ||
               key.hasPrefix("layer_cardIndex_") ||
               key.hasPrefix("cafe_session_") ||
               key.hasPrefix("cafe_completed_") ||
               key.hasPrefix("deck_") {
                defaults.removeObject(forKey: key)
            }
        }
        
        // Clear user session
        UserSession.shared.clearAuthData()
        
        // Clear progress cache
        ProgressService.shared.clearCache()
        
        print("🔐 Local user data cleared completely")
    }
    
    // MARK: - Apple Sign In Helpers
    
    private func randomNonceString(length: Int = 32) -> String {
        precondition(length > 0)
        var randomBytes = [UInt8](repeating: 0, count: length)
        let errorCode = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        if errorCode != errSecSuccess {
            print("❌ SecRandomCopyBytes failed (OSStatus \(errorCode)) - using fallback nonce")
            // Fallback: time-based string so Apple Sign In fails gracefully instead of crashing
            return UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(length).description
        }
        
        let charset: [Character] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        let nonce = randomBytes.map { byte in
            charset[Int(byte) % charset.count]
        }
        return String(nonce)
    }
    
    private func sha256(_ input: String) -> String {
        let inputData = Data(input.utf8)
        let hashedData = SHA256.hash(data: inputData)
        let hashString = hashedData.compactMap {
            String(format: "%02x", $0)
        }.joined()
        return hashString
    }
}

// MARK: - JSON Value Extension

extension AnyJSON {
    var stringValue: String? {
        switch self {
        case .string(let value):
            return value
        default:
            return nil
        }
    }
}
