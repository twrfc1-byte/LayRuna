import Foundation
import Supabase

/// Singleton manager for Supabase client. Delegates to LayRunaSupabaseService for a single shared client (auth redirect, config).
final class SupabaseClientManager {
    static let shared = SupabaseClientManager()
    
    /// Single shared client; use LayRunaSupabaseService.shared.client directly in new code.
    var client: SupabaseClient { LayRunaSupabaseService.shared.client }
    
    private init() {}
}
