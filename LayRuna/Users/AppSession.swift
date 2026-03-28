import Foundation
import Combine
import Supabase

final class AppSession: ObservableObject {
    @Published var userId: UUID?

    /// Pull the current session from Supabase and set userId (UUID if possible).
    func syncFromSupabase(client: SupabaseClient) async {
        // Supabase 2.x – session is async and can throw
        let session = try? await client.auth.session

        // user.id may be a UUID or a String depending on SDK version.
        if let uuid = (session?.user.id as? UUID) {
            self.userId = uuid
            return
        }
        if let idStr = (session?.user.id as? String),
           let uuid = UUID(uuidString: idStr) {
            self.userId = uuid
            return
        }

        // If it’s neither (e.g., custom auth IDs), leave nil for now.
        self.userId = nil
    }
}
