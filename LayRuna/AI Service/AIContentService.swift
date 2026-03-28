// AIContentService.swift
// LayRuna - AI Content Generation Service
// FIXED: Added user_id to deck generation requests
// FIXED: Proper UUID to String conversion

import Foundation

// MARK: - Response model from the generate_deck function

struct GenerateDeckResult: Decodable {
    let success: Bool
    let deckId: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case success
        case deckId = "deck_id"
        case message
    }
}

enum AIContentServiceError: Error, LocalizedError {
    case missingSupabaseConfig
    case badResponse(status: Int, body: String)
    case noUserId
    case decodingError(String)
    
    var errorDescription: String? {
        switch self {
        case .missingSupabaseConfig:
            return "Supabase configuration is missing"
        case .badResponse(let status, let body):
            return "Server error (\(status)): \(body)"
        case .noUserId:
            return "No user ID available. Please sign in."
        case .decodingError(let message):
            return "Failed to decode response: \(message)"
        }
    }
}

// MARK: - AIContentService

final class AIContentService {

    static let shared = AIContentService()

    private let supabaseUrl: String
    private let supabaseAnonKey: String

    private init() {
        self.supabaseUrl = LayRunaConfig.supabaseURL.absoluteString
        self.supabaseAnonKey = LayRunaConfig.supabaseAnonKey
    }

    /// Calls the Supabase Edge Function `generate_deck`
    /// FIXED: Now includes user_id in request
    func generateDeck(
        topic: String,
        baseLang: String,
        targetLang: String,
        level: String,
        cardCount: Int
    ) async throws -> GenerateDeckResult {

        guard
            !supabaseUrl.isEmpty,
            !supabaseAnonKey.isEmpty,
            let url = URL(string: supabaseUrl + "/functions/v1/generate_deck")
        else {
            print("❌ AIContentService: Missing Supabase config")
            print("   URL: \(supabaseUrl)")
            print("   Key: \(supabaseAnonKey.prefix(10))...")
            throw AIContentServiceError.missingSupabaseConfig
        }
        
        // FIXED: Get user ID and convert to String
        let userId = UserSession.shared.userIdForServices
        let userIdString = userId.uuidString
        
        // UUID is never truly "empty" but check if it's the nil UUID
        guard userId != UUID(uuidString: "00000000-0000-0000-0000-000000000000") else {
            print("❌ AIContentService: No user ID available")
            throw AIContentServiceError.noUserId
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(supabaseAnonKey)", forHTTPHeaderField: "Authorization")
        request.setValue(supabaseAnonKey, forHTTPHeaderField: "apikey")

        // Include user_id and deck_title (user's name for the deck) so backend can store it
        let payload: [String: Any] = [
            "topic": topic,
            "deck_title": topic,
            "base_lang": baseLang,
            "target_lang": targetLang,
            "level": level,
            "card_count": cardCount,
            "user_id": userIdString
        ]
        
        print("🤖 AIContentService: Generating deck...")
        print("   Topic: \(topic)")
        print("   Base: \(baseLang) → Target: \(targetLang)")
        print("   Level: \(level)")
        print("   Cards: \(cardCount)")
        print("   User: \(userIdString.prefix(8))...")

        request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])

        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let statusCode = http?.statusCode ?? -1

        let bodyString = String(data: data, encoding: .utf8) ?? "<no body>"
        
        print("🤖 AIContentService: Response status: \(statusCode)")
        print("   Body: \(bodyString.prefix(500))")

        guard (200..<300).contains(statusCode) else {
            throw AIContentServiceError.badResponse(status: statusCode, body: bodyString)
        }

        do {
            let decoded = try JSONDecoder().decode(GenerateDeckResult.self, from: data)
            
            if decoded.success {
                print("✅ AIContentService: Deck created! ID: \(decoded.deckId ?? "nil")")
            } else {
                print("⚠️ AIContentService: Generation failed: \(decoded.message ?? "unknown")")
            }
            
            return decoded
        } catch {
            print("❌ AIContentService: Decoding error: \(error)")
            throw AIContentServiceError.decodingError(error.localizedDescription)
        }
    }
}
