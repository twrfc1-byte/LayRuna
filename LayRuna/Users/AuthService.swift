import Foundation
import Combine
import Supabase

final class AuthService: ObservableObject {
    @Published var isSignedIn = false
    @Published var errorMessage: String?

    func signIn() async {
        do {
            // Anonymous sign-in (requires provider enabled in dashboard)
            _ = try await LayRunaSupabaseService.shared.client.auth.signInAnonymously()
            isSignedIn = true
        } catch {
            errorMessage = "Auth failed: \(error.localizedDescription)"
            print("Auth error:", error)
        }
    }
}
