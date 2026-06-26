// LayRunaConfig.swift
// Central configuration - API keys and environment settings.
// Keys come from GeneratedSecrets.swift (built at compile time from Secrets.xcconfig).
// Do not commit real keys: use Secrets.template.xcconfig → Secrets.xcconfig (gitignored) for local dev.

import Foundation

enum LayRunaConfig {
    private static let offlineModeEnabledKey = "LayRuna_offline_mode_enabled"

    private static func isPlaceholder(_ value: String) -> Bool {
        value.isEmpty || value.hasPrefix("YOUR_")
    }

    /// Call once at app launch to log config status (no secrets printed). Check Xcode console for "Config:" lines.
    static func logConfigStatus() {
        let raw = GeneratedSecrets.supabaseAnonKey
        let status: String
        if raw.isEmpty {
            status = "missing — add SUPABASE_ANON_KEY in Secrets.xcconfig (see CONFIG.md)"
        } else if isPlaceholder(raw) {
            status = "placeholder — add real key in Secrets.xcconfig"
        } else {
            status = "set (length \(raw.count))"
        }
        print("Config: SUPABASE_ANON_KEY \(status)")
    }

    // MARK: - Supabase
    static var supabaseURL: URL {
        let urlString = GeneratedSecrets.supabaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if urlString.isEmpty || urlString.hasPrefix("YOUR_") {
            return URL(string: "https://hnbhnxbdxrkkprppfwks.supabase.co")!
        }
        return URL(string: urlString) ?? URL(string: "https://hnbhnxbdxrkkprppfwks.supabase.co")!
    }

    static var supabaseAnonKey: String {
        let v = GeneratedSecrets.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if isPlaceholder(v) { return "" }
        return v
    }

    // MARK: - OpenAI
    static var openAIKey: String {
        let v = GeneratedSecrets.openAIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if isPlaceholder(v) { return "" }
        return v
    }

    // MARK: - ElevenLabs
    static var elevenLabsKey: String {
        let v = GeneratedSecrets.elevenLabsKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if isPlaceholder(v) { return "" }
        return v
    }

    // MARK: - Supabase Edge Functions
    static var supabaseFunctionsURL: URL {
        let base = supabaseURL.absoluteString
        let functions = base.replacingOccurrences(of: ".supabase.co", with: ".functions.supabase.co")
        return URL(string: functions) ?? supabaseURL
    }

    /// Returns true if required API keys appear to be configured (non-empty, non-placeholder).
    static var hasConfiguredKeys: Bool {
        !supabaseAnonKey.isEmpty && !openAIKey.isEmpty
    }

    // MARK: - Recovery UX (network/AI failures)
    /// Optional support/help URL for “Get help” in error recovery flows. Set in Info.plist or leave nil to hide the link.
    static var supportURL: URL? {
        URL(string: "https://www.layruna.com/help")
    }

    // MARK: - Legal (Settings About)
    static var privacyPolicyURL: URL { URL(string: "https://LayRuna.app/privacy")! }
    static var termsOfServiceURL: URL { URL(string: "https://LayRuna.app/terms")! }

    // MARK: - Paywall (TestFlight bypass)
    /// When true, subscription/paywall is bypassed (e.g. TestFlight builds). Set via Swift compilation condition TESTFLIGHT_BUILD.
    static var isPaywallBypassedForTestFlight: Bool {
        #if TESTFLIGHT_BUILD
        return true
        #else
        return false
        #endif
    }

    // MARK: - StoreKit
    static let storeKitProductToTier: [String: String] = [
        "com.necole.LayRuna.pro.monthly": "pro",
        "com.necole.LayRuna.pro.yearly": "pro",
        "com.necole.LayRuna.premium.monthly": "premium",
        "com.necole.LayRuna.premium.yearly": "premium"
    ]

    static var storeKitProductIDs: [String] {
        Array(storeKitProductToTier.keys)
    }

    // MARK: - Offline mode
    /// User-forced offline mode toggle (separate from transient network status).
    static var isOfflineModeEnabled: Bool {
        UserDefaults.standard.bool(forKey: offlineModeEnabledKey)
    }

    static func setOfflineModeEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: offlineModeEnabledKey)
    }
}
