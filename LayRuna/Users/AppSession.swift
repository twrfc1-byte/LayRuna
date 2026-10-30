import Foundation
import Combine
import Supabase

final class AppSession: ObservableObject {
    @Published var userId: UUID?

}
