import Foundation

// MARK: - Response model from the evaluate_placement function

struct PlacementAIResult: Decodable {
    let levelCode: String
    let cefrGuess: String?
    let confidence: Double?
    let reasons: [String]?
    let recommendedTopics: [String]?

    enum CodingKeys: String, CodingKey {
        case levelCode = "level_code"
        case cefrGuess = "cefr_guess"
        case confidence
        case reasons
        case recommendedTopics = "recommended_topics"
    }
}

struct PlacementAISpeakingSample: Encodable {
    let prompt: String
    let recognizedText: String
    let clarityScore: Double

    enum CodingKeys: String, CodingKey {
        case prompt
        case recognizedText = "recognized_text"
        case clarityScore = "clarity_score"
    }
}

struct PlacementAIRequest: Encodable {
    let baseLanguageName: String
    let baseLanguageCode: String
    let targetLanguageName: String
    let targetLanguageCode: String
    let initialLevelCode: String
    let speakingSamples: [PlacementAISpeakingSample]

    enum CodingKeys: String, CodingKey {
        case baseLanguageName = "base_language_name"
        case baseLanguageCode = "base_language_code"
        case targetLanguageName = "target_language_name"
        case targetLanguageCode = "target_language_code"
        case initialLevelCode = "initial_level_code"
        case speakingSamples = "speaking_samples"
    }
}

enum AIPlacementServiceError: Error, LocalizedError {
    case missingSupabaseConfig
    case badURL
    case badResponse(status: Int, body: String)

    var errorDescription: String? {
        switch self {
        case .missingSupabaseConfig:
            return "Missing SUPABASE_URL or SUPABASE_ANON_KEY in Info.plist."
        case .badURL:
            return "Invalid evaluate_placement URL."
        case .badResponse(let status, let body):
            return "Placement evaluation failed (\(status)): \(body)"
        }
    }
}

// MARK: - Service

final class AIPlacementService {
    static let shared = AIPlacementService()
    private init() {}

    private var supabaseUrl: String {
        LayRunaConfig.supabaseURL.absoluteString
    }

    private var supabaseAnonKey: String {
        LayRunaConfig.supabaseAnonKey
    }

    /// Calls the Supabase Edge Function `evaluate_placement`
    func evaluatePlacement(
        baseLanguageName: String,
        baseLanguageCode: String,
        targetLanguageName: String,
        targetLanguageCode: String,
        initialLevelCode: String,
        samples: [PlacementAISpeakingSample]
    ) async throws -> PlacementAIResult {

        // Build function URL from SUPABASE_URL, same pattern as AIContentService
        let base = supabaseUrl
        let anonKey = supabaseAnonKey

        guard
            !base.isEmpty,
            !anonKey.isEmpty,
            let url = URL(string: base + "/functions/v1/evaluate_placement")
        else {
            throw AIPlacementServiceError.missingSupabaseConfig
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")

        let payload = PlacementAIRequest(
            baseLanguageName: baseLanguageName,
            baseLanguageCode: baseLanguageCode,
            targetLanguageName: targetLanguageName,
            targetLanguageCode: targetLanguageCode,
            initialLevelCode: initialLevelCode,
            speakingSamples: samples
        )

        let encoder = JSONEncoder()
        let bodyData = try encoder.encode(payload)
        request.httpBody = bodyData

        let (responseData, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let statusCode = http?.statusCode ?? -1

        guard (200..<300).contains(statusCode) else {
            let bodyString = String(data: responseData, encoding: .utf8) ?? "<no body>"
            throw AIPlacementServiceError.badResponse(status: statusCode, body: bodyString)
        }

        let decoded = try JSONDecoder().decode(PlacementAIResult.self, from: responseData)
        return decoded
    }
}

