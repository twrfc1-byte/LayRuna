//
//  DeckTitleTranslationService.swift
//  LayRuna
//
//  Translates deck titles on-the-fly based on user's base language
//  Caches translations to avoid repeated API calls
//

import Foundation

final class DeckTitleTranslationService {
    
    static let shared = DeckTitleTranslationService()
    
    // Cache: [languageCode: [englishTitle: translatedTitle]]
    private var cache: [String: [String: String]] = [:]
    
    // Pending translations to avoid duplicate requests
    private var pending: [String: Task<String, Error>] = [:]
    
    private init() {
        loadCacheFromDisk()
    }
    
    // MARK: - Public API
    
    /// Translate a deck title to the user's base language
    /// Returns original title immediately if already in English or cached
    func translate(_ title: String, to languageCode: String) async -> String {
        // If target language is English, return as-is
        if languageCode == "en" {
            return title
        }
        
        // Check cache
        if let cached = cache[languageCode]?[title] {
            return cached
        }
        
        // Check if already translating this title
        let cacheKey = "\(languageCode)-\(title)"
        if let pendingTask = pending[cacheKey] {
            do {
                return try await pendingTask.value
            } catch {
                print("⚠️ Translation failed: \(error)")
                return title // Fallback to English
            }
        }
        
        // Start new translation
        let task = Task<String, Error> {
            try await translateViaChatGPT(title, to: languageCode)
        }
        
        pending[cacheKey] = task
        
        do {
            let translated = try await task.value
            
            // Cache the result
            if cache[languageCode] == nil {
                cache[languageCode] = [:]
            }
            cache[languageCode]?[title] = translated
            
            // Remove from pending
            pending.removeValue(forKey: cacheKey)
            
            // Save cache to disk
            saveCacheToDisk()
            
            return translated
            
        } catch {
            print("⚠️ Translation failed for '\(title)': \(error)")
            pending.removeValue(forKey: cacheKey)
            return title // Fallback to English
        }
    }
    
    /// Batch translate multiple titles (more efficient)
    func translateBatch(_ titles: [String], to languageCode: String) async -> [String: String] {
        guard languageCode != "en" else {
            return Dictionary(uniqueKeysWithValues: titles.map { ($0, $0) })
        }
        
        var results: [String: String] = [:]
        var titlesToTranslate: [String] = []
        
        // Check cache first
        for title in titles {
            if let cached = cache[languageCode]?[title] {
                results[title] = cached
            } else {
                titlesToTranslate.append(title)
            }
        }
        
        // If everything was cached, return
        if titlesToTranslate.isEmpty {
            return results
        }
        
        // Translate remaining titles in batch
        do {
            let batchTranslated = try await translateBatchViaChatGPT(titlesToTranslate, to: languageCode)
            
            // Cache results
            if cache[languageCode] == nil {
                cache[languageCode] = [:]
            }
            
            for (original, translated) in batchTranslated {
                cache[languageCode]?[original] = translated
                results[original] = translated
            }
            
            saveCacheToDisk()
            
        } catch {
            print("⚠️ Batch translation failed: \(error)")
            // Fallback: use original titles
            for title in titlesToTranslate {
                results[title] = title
            }
        }
        
        return results
    }
    
    // MARK: - ChatGPT Translation
    
    private func translateViaChatGPT(_ text: String, to languageCode: String) async throws -> String {
        let languageName = languageNameFor(code: languageCode)
        
        let prompt = """
        Translate this deck title from English to \(languageName).
        Return ONLY the translated text, no quotes, no explanation.
        
        Title: \(text)
        """
        
        let response = try await callChatGPT(prompt: prompt)
        return response.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func translateBatchViaChatGPT(_ titles: [String], to languageCode: String) async throws -> [String: String] {
        let languageName = languageNameFor(code: languageCode)
        
        let numberedTitles = titles.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        
        let prompt = """
        Translate these deck titles from English to \(languageName).
        Return ONLY the translations in the same numbered format, one per line.
        
        \(numberedTitles)
        """
        
        let response = try await callChatGPT(prompt: prompt)
        
        // Parse numbered response
        var results: [String: String] = [:]
        let lines = response.components(separatedBy: .newlines)
        
        for (index, title) in titles.enumerated() {
            if index < lines.count {
                let line = lines[index]
                // Remove number prefix like "1. "
                let translated = line.replacingOccurrences(of: "^\(index + 1)\\. ", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                results[title] = translated.isEmpty ? title : translated
            } else {
                results[title] = title
            }
        }
        
        return results
    }
    
    private func callChatGPT(prompt: String) async throws -> String {
        // Read API key from Info.plist
        guard let apiKey = Optional(LayRunaConfig.openAIKey),
              !apiKey.isEmpty else {
            print("❌ OpenAI API key not found in Info.plist")
            throw DeckTitleTranslationError.missingAPIKey
        }
        
        let url = URL(string: "https://api.openai.com/v1/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "model": "gpt-4o-mini", // Cheaper model for simple translations
            "messages": [
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.3,
            "max_tokens": 100
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, _) = try await URLSession.shared.data(for: request)
        
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let choices = json?["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw DeckTitleTranslationError.invalidResponse
        }
        
        return content
    }
    
    // MARK: - Disk Cache
    
    private var cacheURL: URL {
        let paths = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("deck_title_translations.json")
    }
    
    private func loadCacheFromDisk() {
        guard let data = try? Data(contentsOf: cacheURL),
              let loaded = try? JSONDecoder().decode([String: [String: String]].self, from: data) else {
            return
        }
        cache = loaded
        print("📦 Loaded \(cache.values.flatMap { $0 }.count) cached deck title translations")
    }
    
    private func saveCacheToDisk() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: cacheURL)
    }
    
    // MARK: - Helper
    
    private func languageNameFor(code: String) -> String {
        switch code {
        case "es": return "Spanish"
        case "ca": return "Catalan"
        case "fr": return "French"
        case "de": return "German"
        case "it": return "Italian"
        case "pt": return "Portuguese"
        case "ja": return "Japanese"
        case "ko": return "Korean"
        case "zh": return "Chinese (Simplified)"
        default: return "English"
        }
    }
}

// MARK: - Errors

enum DeckTitleTranslationError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    
    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "OpenAI API key not found"
        case .invalidResponse:
            return "Invalid response from OpenAI API"
        }
    }
}
