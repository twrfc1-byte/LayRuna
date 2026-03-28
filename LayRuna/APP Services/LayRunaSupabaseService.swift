// LayRunaSupabaseService.swift
import Foundation
import Supabase
import Combine

/// Global Supabase environment config.
/// Now reads from LayRunaConfig.swift instead of Info.plist.
enum SupabaseEnv {

    /// Base Supabase project URL
    static var url: URL {
        return LayRunaConfig.supabaseURL
    }

    /// Public anon key
    static var anonKey: String {
        return LayRunaConfig.supabaseAnonKey
    }

    /// Base URL for Supabase Edge Functions
    static var functionsBaseURL: URL {
        return LayRunaConfig.supabaseFunctionsURL
    }
}

/// Shared Supabase client for database / RPC calls.
final class LayRunaSupabaseService {
    static let shared = LayRunaSupabaseService()

    let client: SupabaseClient

    private init() {
        // 🔧 FIX: Configure redirect URL so auth.session(from: url) works for password reset
        self.client = SupabaseClient(
            supabaseURL: SupabaseEnv.url,
            supabaseKey: SupabaseEnv.anonKey,
            options: .init(
                auth: .init(
                    redirectToURL: URL(string: "layruna://auth-callback")
                )
            )
        )
    }
}
