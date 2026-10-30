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
            try await translateViaServer(title, to: languageCode)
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
            let batchTranslated = try await translateBatchViaServer(titlesToTranslate, to: languageCode)
            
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
    
    // MARK: - Server Translation (`ai-tutor` edge function, `translate` with `texts`)
    
    private func translateViaServer(_ text: String, to languageCode: String) async throws -> String {
        let translated = try await translateBatchViaServer([text], to: languageCode)
        guard let value = translated[text], !value.isEmpty else {
            throw DeckTitleTranslationError.invalidResponse
        }
        return value
    }
    
    private func translateBatchViaServer(_ titles: [String], to languageCode: String) async throws -> [String: String] {
        let languageName = languageNameFor(code: languageCode)
        let translations = try await AssistService.shared.translate(
            titles,
            from: "English",
            to: languageName,
            kind: "deck_title"
        )
        var results: [String: String] = [:]
        for (title, translated) in zip(titles, translations) {
            let trimmed = translated.trimmingCharacters(in: .whitespacesAndNewlines)
            results[title] = trimmed.isEmpty ? title : trimmed
        }
        return results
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
    case invalidResponse
    
    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid translation response"
        }
    }
}
