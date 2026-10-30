import Foundation
import Combine

/// Service for translating flashcard prompts to the user's base language
/// Used when deck content doesn't match user's native language
/// Example: English deck has Spanish prompts, but user speaks Catalan
@MainActor
class CardTranslationService: ObservableObject {
    static let shared = CardTranslationService()
    
    @Published var isTranslating = false
    
    // Cache translations to avoid repeated API calls
    private var cache: [String: String] = [:]
    private let cacheKey = "cardTranslationCache"
    
    private init() {
        loadCache()
        print("🌐 CardTranslationService initialized")
    }
    
    // MARK: - Public API
    
    /// Check if translation is needed for current language pair
    /// Returns true if the deck's prompt language doesn't match user's base language
    func needsTranslation() -> Bool {
        let baseCode = UserSession.shared.baseLanguage.shortCode
        let targetCode = UserSession.shared.targetLanguage.shortCode
        
        // Spanish decks have English prompts - works for EN base users
        // English decks have Spanish prompts - works for ES base users
        // All other combinations need translation
        
        let needsIt: Bool
        if targetCode == "es" {
            // Learning Spanish - deck has English prompts
            needsIt = baseCode != "en"
        } else if targetCode == "en" {
            // Learning English - deck has Spanish prompts
            needsIt = baseCode != "es"
        } else {
            // Other languages (French, German, etc.) - have English prompts
            needsIt = baseCode != "en"
        }
        
        print("🌐 needsTranslation check: baseCode='\(baseCode)', targetCode='\(targetCode)', needs=\(needsIt)")
        return needsIt
    }
    
    /// Get the source language of the prompts for current target language
    func promptSourceLanguage() -> String {
        let targetCode = UserSession.shared.targetLanguage.shortCode
        
        if targetCode == "en" {
            return "Spanish"  // English decks have Spanish prompts
        } else {
            return "English"  // All other decks have English prompts
        }
    }
    
    /// Translate a prompt to user's base language
    func translatePrompt(_ text: String) async -> String {
        // Check cache first
        let cacheKey = "\(UserSession.shared.baseLanguage.shortCode):\(text)"
        if let cached = cache[cacheKey] {
            return cached
        }
        
        // Don't translate if not needed
        guard needsTranslation() else {
            return text
        }
        
        isTranslating = true
        defer { isTranslating = false }
        
        do {
            let translated = try await callServerTranslation(
                text: text,
                from: promptSourceLanguage(),
                to: UserSession.shared.baseLanguage.name
            )
            
            // Cache the result
            cache[cacheKey] = translated
            saveCache()
            
            print("🌐 Translated: '\(text.prefix(20))...' → '\(translated.prefix(20))...'")
            return translated
        } catch {
            print("🌐 Translation error: \(error)")
            return text  // Return original on error
        }
    }
    
    /// Translate multiple prompts efficiently (one server call for everything not cached)
    func translatePrompts(_ texts: [String]) async -> [String: String] {
        let baseCode = UserSession.shared.baseLanguage.shortCode
        var results: [String: String] = [:]
        var missing: [String] = []
        
        for text in texts {
            if let cached = cache["\(baseCode):\(text)"] {
                results[text] = cached
            } else if !needsTranslation() {
                results[text] = text
            } else if !missing.contains(text) {
                missing.append(text)
            }
        }
        guard !missing.isEmpty else { return results }
        
        isTranslating = true
        defer { isTranslating = false }
        
        do {
            let translated = try await AssistService.shared.translate(
                missing,
                from: promptSourceLanguage(),
                to: UserSession.shared.baseLanguage.name
            )
            for (original, value) in zip(missing, translated) {
                let final = value.isEmpty ? original : value
                cache["\(baseCode):\(original)"] = final
                results[original] = final
            }
            saveCache()
        } catch {
            print("🌐 Batch translation error: \(error)")
            for text in missing { results[text] = text }  // Return originals on error
        }
        
        return results
    }
    
    /// Clear translation cache (call when base language changes)
    func clearCache() {
        cache.removeAll()
        UserDefaults.standard.removeObject(forKey: cacheKey)
        print("🌐 Translation cache cleared")
    }
    
    // MARK: - Private
    
    /// Plain translation via the `ai-tutor` edge function (`translate` with `texts`).
    private func callServerTranslation(text: String, from: String, to: String) async throws -> String {
        guard let translated = try await AssistService.shared.translate([text], from: from, to: to).first,
              !translated.isEmpty else {
            throw TranslationError.decodingError
        }
        return translated
    }
    
    private func loadCache() {
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            cache = decoded
        }
    }
    
    private func saveCache() {
        if let encoded = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(encoded, forKey: cacheKey)
        }
    }
}

enum TranslationError: Error {
    case invalidURL
    case apiError
    case decodingError
    case noAPIKey
}
