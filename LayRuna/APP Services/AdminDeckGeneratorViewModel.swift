import Foundation
import Combine

@MainActor
final class AdminDeckGeneratorViewModel: ObservableObject {
    // MARK: - Form fields

    @Published var topic: String = ""
    @Published var baseLang: String = "English"
    @Published var targetLang: String = "Spanish"
    @Published var cardCount: Int = 10

    // MARK: - UI state

    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var successMessage: String?

    // Expanded language list – you can still send any string to the backend
    let languageOptions: [String] = [
        "English",
        "Spanish",
        "Catalan",
        "French",
        "German",
        "Italian",
        "Portuguese",
        "Brazilian Portuguese",
        "Dutch",
        "Swedish",
        "Norwegian",
        "Danish",
        "Finnish",

        "Russian",
        "Polish",
        "Czech",
        "Hungarian",
        "Romanian",
        "Greek",
        "Turkish",

        "Arabic",
        "Hebrew",
        "Persian (Farsi)",
        "Hindi",
        "Urdu",
        "Bengali",
        "Thai",
        "Vietnamese",
        "Indonesian",
        "Malay",
        "Tagalog",

        "Chinese (Simplified)",
        "Chinese (Traditional)",
        "Japanese",
        "Korean"
    ]

    // Use the shared AIContentService which calls the Supabase Edge Function
    private let aiContentService = AIContentService.shared

    // MARK: - Public API

    func generateDeck() {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Please enter a topic for your deck."
            return
        }

        Task {
            await runGeneration()
        }
    }

    // MARK: - Internal

    private func runGeneration() async {
        isLoading = true
        errorMessage = nil
        successMessage = nil

        do {
            // For now we pass a simple "auto" level.
            // You can later expose level in the UI and wire it through.
            let result = try await aiContentService.generateDeck(
                topic: topic,
                baseLang: baseLang,
                targetLang: targetLang,
                level: "auto",
                cardCount: cardCount
            )

            if result.success {
                let idText = result.deckId ?? "unknown"
                let message = result.message ?? "Deck created!"
                successMessage = "\(message) ID: \(idText)"

                // Notify deck list to refresh
                NotificationCenter.default.post(name: .decksDidChange, object: nil)

                // Reset topic so you’re ready for the next one
                topic = ""
            } else {
                errorMessage = result.message ?? "Failed to generate deck."
            }

        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}
