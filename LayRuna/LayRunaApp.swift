import SwiftUI
import Combine
import Supabase

@main
struct LayRunaApp: App {
    
    @StateObject private var appSession = AppSession()
    @StateObject private var userSession = UserSession.shared
    @StateObject private var deepLinkHandler = DeepLinkHandler.shared
    
    // ✅ LOCALIZATION: Observe localization service for UI updates
    // Note: This also initializes the singleton, which loads cached language on startup
    @StateObject private var localization = LocalizationService.shared
    
    init() {
        LayRunaConfig.logConfigStatus()
        initializeLocalization()
    }
    
    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(appSession)
                .environmentObject(userSession)
                .environmentObject(deepLinkHandler)
                .environmentObject(localization)
                .onOpenURL { url in
                    deepLinkHandler.handle(url: url)
                }
                .sheet(isPresented: $deepLinkHandler.showPasswordReset) {
                    ResetPasswordSheet()
                        .environmentObject(deepLinkHandler)
                }
        }
    }
    
    // ✅ LOCALIZATION FIX: Load saved UI language preference SYNCHRONOUSLY
    private func initializeLocalization() {
        let savedLanguage = UserDefaults.standard.string(forKey: "baseLanguageDbCode")
            ?? UserDefaults.standard.string(forKey: "LayRuna_ui_language")
            ?? "en"
        
        // Call synchronously - no Task/await needed since setLanguage() is synchronous
        LocalizationService.shared.setLanguage(savedLanguage)
        print("🌍 App initialized with UI language: \(savedLanguage)")
    }
}

// MARK: - Deep Link Handler

@MainActor
final class DeepLinkHandler: ObservableObject {
    static let shared = DeepLinkHandler()
    
    @Published var showPasswordReset = false
    @Published var resetToken: String?
    @Published var isProcessingLink = false
    
    private init() {}
    
    func handle(url: URL) {
        print("🔗 Deep link received: \(url)")
        print("🔗 Scheme: \(url.scheme ?? "nil"), Host: \(url.host ?? "nil"), Path: \(url.path)")
        if let fragment = url.fragment {
            print("🔗 Fragment keys: \(parseFragment(fragment).keys.joined(separator: ", "))")
        }
        
        // Handle different URL schemes (case-insensitive)
        guard let scheme = url.scheme?.lowercased() else { return }
        
        if scheme == "layruna" {
            handleLayRunaScheme(url: url)
        } else if scheme == "https" {
            handleWebLink(url: url)
        }
    }
    
    private func handleLayRunaScheme(url: URL) {
        let host = url.host?.lowercased() ?? ""
        
        // 🔧 FIX: Also check fragment/query for type=recovery (Supabase format)
        let fragment = url.fragment ?? ""
        let params = parseFragment(fragment)
        let isRecovery = params["type"] == "recovery" || host == "reset-password" || host == "recovery"
        
        if isRecovery {
            processResetURL(url: url)
        } else if host == "auth-callback" {
            // Check if this auth-callback is actually a recovery redirect
            if params["type"] == "recovery" {
                processResetURL(url: url)
            } else {
                handleAuthCallback(url: url)
            }
        } else {
            print("🔗 Unknown deep link host: \(host)")
        }
    }
    
    private func processResetURL(url: URL) {
        isProcessingLink = true
        
        Task {
            do {
                // Let Supabase exchange the tokens and establish a session
                try await LayRunaSupabaseService.shared.client.auth.session(from: url)
                print("🔗 Session established from reset link")
                
                // 🔧 FIX: Brief delay to let authStateChanges fire .passwordRecovery event
                try? await Task.sleep(nanoseconds: 500_000_000)
                
                await MainActor.run {
                    isProcessingLink = false
                    // Show the reset sheet (may already be shown by passwordRecovery event)
                    if !showPasswordReset {
                        showPasswordReset = true
                    }
                }
            } catch {
                print("🔗 Failed to establish session from reset link: \(error)")
                
                // 🔧 FIX: Try to handle the URL manually by extracting tokens
                // and using verifyOTP if available
                await MainActor.run {
                    extractTokensManually(from: url)
                    isProcessingLink = false
                    
                    // Still show the sheet - the session might have been established
                    // via the authStateChanges listener even if session(from:) threw
                    showPasswordReset = true
                }
            }
        }
    }
    
    private func extractTokensManually(from url: URL) {
        // Check query parameters
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let queryItems = components.queryItems {
            for item in queryItems {
                if item.name == "access_token" || item.name == "token" {
                    resetToken = item.value
                }
            }
        }
        
        // Check fragment (Supabase often puts tokens there)
        if let fragment = url.fragment {
            let params = parseFragment(fragment)
            if let accessToken = params["access_token"] {
                resetToken = accessToken
            }
        }
    }
    
    private func handleWebLink(url: URL) {
        if url.path.contains("reset-password") || url.path.contains("recovery") {
            processResetURL(url: url)
        }
    }
    
    private func handleAuthCallback(url: URL) {
        print("🔗 Auth callback received: \(url)")
        
        Task {
            do {
                try await LayRunaSupabaseService.shared.client.auth.session(from: url)
                print("🔗 Auth callback handled successfully")
            } catch {
                print("🔗 Auth callback error: \(error)")
            }
        }
    }
    
    private func parseFragment(_ fragment: String) -> [String: String] {
        var params: [String: String] = [:]
        let pairs = fragment.split(separator: "&")
        for pair in pairs {
            let keyValue = pair.split(separator: "=", maxSplits: 1)
            if keyValue.count == 2 {
                let key = String(keyValue[0])
                let value = String(keyValue[1]).removingPercentEncoding ?? String(keyValue[1])
                params[key] = value
            }
        }
        return params
    }
    
    func clearResetState() {
        showPasswordReset = false
        resetToken = nil
    }
}

