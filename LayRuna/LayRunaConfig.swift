// LayRunaConfig.swift
// Central configuration - API keys and environment settings.
// Keys come from GeneratedSecrets.swift (built at compile time from Secrets.xcconfig).
// Do not commit real keys: use Secrets.template.xcconfig → Secrets.xcconfig (gitignored) for local dev.

import Foundation

enum LayRunaConfig {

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

    // MARK: - Anam (optional / legacy — Practice Café uses SceneKit tutors only; edge function may remain for experiments)
    /// **Required for video:** the avatar UUID from [Anam](https://anam.ai) → your project → **Avatars** (must exist for your `ANAM_API_KEY`).
    /// Sample IDs from docs/other accounts will 500 with: `Avatar with id … does not exist`.
    /// Leave **empty** to rely on Supabase secret `ANAM_AVATAR_ID` only (see `ANAM_SOFIA_SETUP.md`).
    /// Must be an `id` from GET /v1/avatars for your Anam key (not a random doc UUID). Default: Sophie (stock).
    static let sofiaAnamAvatarId = "6dbc1e47-7768-403e-878a-94d7fcc3677b"
    static let anamAPIKey = "YOUR_KEY"

    /// Café (Sofia + Anam WebView): **`false`** = use Anam **`talk()`** when the JS session is ready (voice + behavior from your Anam session / persona). ElevenLabs is only a fallback if the stream isn’t ready or failed. **`true`** = always ElevenLabs on the device speaker (workaround if Anam audio is silent on iOS).
    static let cafeForceElevenLabsSpeechOnly = false

    /// Max seconds to wait for Anam `streamToVideoElement` + `ready` before falling back to ElevenLabs for that line. HTML waits up to ~50s for first video frame + peer cushion; keep this comfortably above that.
    static let anamSessionReadyTimeoutSeconds: TimeInterval = 90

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
}
