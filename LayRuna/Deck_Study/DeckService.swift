// DeckService.swift
import Foundation
import Supabase
import Combine

// No @MainActor in this file.
final class DeckService {

    static let shared = DeckService()

    private let supabase: SupabaseClient

    init(client: SupabaseClient = LayRunaSupabaseService.shared.client) {
        self.supabase = client
    }

    var client: SupabaseClient { supabase }

    // MARK: - Deck list with progress

    /// Convenience that uses the current user (authenticated or device fallback).
    func getDecksWithProgress() async throws -> [Deck] {
        let userId = UserSession.shared.userIdForServices
        return try await getDecksWithProgress(userId: userId)
    }

    /// Convenience wrapper that reads nicer at call sites.
    func getDecksWithProgress(for userId: UUID) async throws -> [Deck] {
        try await getDecksWithProgress(userId: userId)
    }

    /// Canonical implementation that actually hits Supabase.
    func getDecksWithProgress(userId: UUID) async throws -> [Deck] {
        let params: [String: String] = [
            "user_id": userId.uuidString
        ]

        let decks: [Deck] = try await supabase
            .rpc("get_decks_with_progress", params: params)
            .execute()
            .value

        // Translate deck titles to user's base language
        return await translateDeckTitles(decks)
    }
    
    // MARK: - Title Translation
    
    /// Translate deck titles based on user's base language. Always applies user-given title (e.g. AI deck name) when set.
    private func translateDeckTitles(_ decks: [Deck]) async -> [Deck] {
        // Get base language (must be done on main actor)
        let baseLanguage = await MainActor.run {
            LocalizationService.shared.currentLanguage
        }
        
        // User-given title (e.g. from AI deck creation) always overrides; translation only for non-English
        if baseLanguage == "en" {
            return decks.map { deck in
                let userTitle = UserDefaults.standard.string(forKey: "deck_title_\(deck.id.uuidString)")
                let displayTitle = userTitle ?? deck.title
                return Deck(
                    id: deck.id,
                    title: displayTitle,
                    totalCards: deck.totalCards,
                    studiedCards: deck.studiedCards,
                    dueCards: deck.dueCards,
                    newCards: deck.newCards,
                    progress: deck.progress,
                    sortOrder: deck.sortOrder,
                    requiredProgress: deck.requiredProgress
                )
            }
        }
        
        // Batch translate all titles for non-English
        let titles = decks.map { $0.title }
        let translations = await DeckTitleTranslationService.shared.translateBatch(titles, to: baseLanguage)
        
        return decks.map { deck in
            let userTitle = UserDefaults.standard.string(forKey: "deck_title_\(deck.id.uuidString)")
            let baseTitle = userTitle ?? deck.title
            let translatedTitle = translations[deck.title] ?? baseTitle
            let displayTitle = userTitle ?? translatedTitle
            return Deck(
                id: deck.id,
                title: displayTitle,
                totalCards: deck.totalCards,
                studiedCards: deck.studiedCards,
                dueCards: deck.dueCards,
                newCards: deck.newCards,
                progress: deck.progress,
                sortOrder: deck.sortOrder,
                requiredProgress: deck.requiredProgress
            )
        }
    }

    // MARK: - Study queue / next cards

    /// Canonical impl – talks to `next_cards_for_deck`.
    func loadCards(
        deckId: UUID,
        userId: UUID,
        limit: Int? = nil
    ) async throws -> [StudyCard] {
        let params: [String: String] = [
            "p_user": userId.uuidString,
            "p_deck": deckId.uuidString,
            "p_limit": String(limit ?? 20)
        ]

        let cards: [StudyCard] = try await supabase
            .rpc("next_cards_for_deck", params: params)
            .execute()
            .value

        return cards
    }

    /// Current-user convenience – uses authenticated or device user from UserSession.
    func loadCards(for deckId: UUID, limit: Int? = nil) async throws -> [StudyCard] {
        let userId = UserSession.shared.userIdForServices
        return try await loadCards(deckId: deckId, userId: userId, limit: limit)
    }

    // ---- Overloads used by some VM call sites ----

    func loadCards(
        for deckId: UUID,
        userId: UUID,
        limit: Int? = nil
    ) async throws -> [StudyCard] {
        try await loadCards(deckId: deckId, userId: userId, limit: limit)
    }

    func loadCards(
        deckId: UUID,
        for userId: UUID,
        limit: Int? = nil
    ) async throws -> [StudyCard] {
        try await loadCards(deckId: deckId, userId: userId, limit: limit)
    }

    func loadCards(
        for deckId: UUID,
        deckId _: UUID,
        userId: UUID,
        limit: Int? = nil
    ) async throws -> [StudyCard] {
        try await loadCards(deckId: deckId, userId: userId, limit: limit)
    }

    func loadCards(
        for deckId: UUID,
        deckId _: UUID
    ) async throws -> [StudyCard] {
        try await loadCards(for: deckId, limit: nil)
    }

    func loadCards(
        for deckId: UUID,
        deckId _: UUID,
        limit: Int?
    ) async throws -> [StudyCard] {
        try await loadCards(for: deckId, limit: limit)
    }

    // MARK: - "Next card" helper used by StudyViewModel

    /// High-level helper:
    ///  - If we just graded a card → record that review
    ///  - Then pull the next card from `next_cards_for_deck` (limit 1)
    func getNextStudyCard(
        deckId: UUID,
        userId: UUID,
        previousCardId: UUID?,
        quality: Int?
    ) async throws -> StudyCard? {

        // 1) If we have a previous card + quality, store the review
        if let cardId = previousCardId, let q = quality {
            try await recordCardReview(cardId: cardId, userId: userId, quality: q)
        }

        // 2) Ask Supabase for the next card in the queue
        let cards = try await loadCards(deckId: deckId, userId: userId, limit: 1)
        return cards.first
    }

    // MARK: - Legacy method compatibility
    
    /// Legacy method for getting cards - maps to loadCards for compatibility
    func getCards(for deckId: UUID) async throws -> [StudyCard] {
        return try await loadCards(for: deckId, limit: nil)
    }

    // MARK: - Record a review

    /// Convenience that uses the current user and maps isCorrect -> 1 or 5.
    func recordCardReview(cardId: UUID, isCorrect: Bool) async throws {
        let userId = UserSession.shared.userIdForServices
        try await recordCardReview(
            cardId: cardId,
            userId: userId,
            quality: isCorrect ? 5 : 1
        )
    }

    /// Convenience overload using the current user and explicit 1–5 quality.
    func recordCardReview(cardId: UUID, quality: Int) async throws {
        let userId = UserSession.shared.userIdForServices
        try await recordCardReview(cardId: cardId, userId: userId, quality: quality)
    }

    /// Canonical impl that hits the `record_card_review` RPC.
    func recordCardReview(
        cardId: UUID,
        userId: UUID,
        quality: Int
    ) async throws {
        let params: [String: String] = [
            "p_user": userId.uuidString,
            "p_card": cardId.uuidString,
            "p_quality": String(quality)
        ]

        _ = try await supabase
            .rpc("record_card_review", params: params)
            .execute()
    }
    
    // MARK: - Reset Deck Progress
    
    /// Resets all card reviews for a deck, allowing the user to redo it
    func resetDeckProgress(deckId: UUID) async throws {
        let userId = UserSession.shared.userIdForServices
        try await resetDeckProgress(deckId: deckId, userId: userId)
    }
    
    /// Resets all card reviews for a specific user and deck
    func resetDeckProgress(deckId: UUID, userId: UUID) async throws {
        let params: [String: String] = [
            "p_user": userId.uuidString,
            "p_deck": deckId.uuidString
        ]
        
        _ = try await supabase
            .rpc("reset_deck_progress", params: params)
            .execute()
    }
    
    /// Get ALL cards in a deck (ignoring spaced repetition)
    /// Use this for "redo deck" functionality
    func getAllCards(for deckId: UUID, limit: Int = 20) async throws -> [StudyCard] {
        let userId = UserSession.shared.userIdForServices
        let params: [String: String] = [
            "p_user": userId.uuidString,
            "p_deck": deckId.uuidString,
            "p_limit": String(limit)
        ]
        
        let cards: [StudyCard] = try await supabase
            .rpc("get_all_deck_cards", params: params)
            .execute()
            .value
        
        return cards
    }
}
