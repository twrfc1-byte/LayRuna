import Foundation

/// What remains of the old on-device flashcard-prompt translator: its saved cache, which is cleared
/// whenever the base language changes so no stale translations linger on the device.
@MainActor
final class CardTranslationService {
    static let shared = CardTranslationService()

    private let cacheKey = "cardTranslationCache"

    private init() {}

    /// Clear translation cache (call when base language changes)
    func clearCache() {
        UserDefaults.standard.removeObject(forKey: cacheKey)
        print("🌐 Translation cache cleared")
    }
}
