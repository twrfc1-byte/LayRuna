import Foundation

import Foundation

struct GenerateDeckResponse: Decodable {
    let success: Bool
    let deck_id: String?
    let cards_created: Int?
    let error: String?
    let warning: String?
}

enum AIDeckError: Error, LocalizedError {
    case badURL
    case serverError(String)
    case decodingError
    case unknown

    var errorDescription: String? {
        switch self {
        case .badURL:
            return "Bad generate_deck URL."
        case .serverError(let msg):
            return msg
        case .decodingError:
            return "Failed to read AI deck response."
        case .unknown:
            return "Unknown error generating deck."
        }
    }
}

final class AIDeckService {
    // Your deployed function URL
    private let functionURL = URL(string: "https://hnbhnxbdxrkkprppfwks.functions.supabase.co/generate_deck")

    func generateDeck(
        topic: String,
        baseLang: String,
        targetLang: String,
        cardCount: Int = 20
    ) async throws -> GenerateDeckResponse {
        guard let url = functionURL else {
            throw AIDeckError.badURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "topic": topic,
            "base_lang": baseLang,
            "target_lang": targetLang,
            "card_count": cardCount
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw AIDeckError.unknown
        }

        // If server replied with non-2xx, try to decode error payload
        if !(200...299).contains(http.statusCode) {
            if let resp = try? JSONDecoder().decode(GenerateDeckResponse.self, from: data),
               let errorMsg = resp.error {
                throw AIDeckError.serverError(errorMsg)
            } else {
                throw AIDeckError.serverError("generate_deck failed with status \(http.statusCode)")
            }
        }

        guard let decoded = try? JSONDecoder().decode(GenerateDeckResponse.self, from: data) else {
            throw AIDeckError.decodingError
        }

        if decoded.success == false {
            throw AIDeckError.serverError(decoded.error ?? "generate_deck reported failure.")
        }

        return decoded
    }
}
