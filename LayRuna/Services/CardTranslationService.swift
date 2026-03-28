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
            let translated = try await callOpenAITranslation(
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
    
    /// Translate multiple prompts efficiently
    func translatePrompts(_ texts: [String]) async -> [String: String] {
        var results: [String: String] = [:]
        
        for text in texts {
            results[text] = await translatePrompt(text)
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
    
    private func callOpenAITranslation(text: String, from: String, to: String) async throws -> String {
        guard let apiKey = Optional(LayRunaConfig.openAIKey),
              !apiKey.isEmpty else {
            print("⚠️ No OpenAI API key for translation")
            throw TranslationError.noAPIKey
        }
        
        let url = URL(string: "https://api.openai.com/v1/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let messages: [[String: String]] = [
            ["role": "system", "content": "You are a translator. Translate the following \(from) text to \(to). Return ONLY the \(to) translation, nothing else. Keep it natural and conversational."],
            ["role": "user", "content": text]
        ]
        
        let body: [String: Any] = [
            "model": "gpt-4o-mini",
            "messages": messages,
            "max_tokens": 200,
            "temperature": 0.3
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: request)
        
        if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = json["choices"] as? [[String: Any]],
           let firstChoice = choices.first,
           let message = firstChoice["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        throw TranslationError.decodingError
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
