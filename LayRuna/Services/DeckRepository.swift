//
//  DeckRepository.swift
//  LayRuna
//
//  Single place for deck/card reads from Supabase. Uses LayRunaSupabaseService.shared.client.
//

import Foundation
import Supabase

final class DeckRepository {
    static let shared = DeckRepository()
    private let client = LayRunaSupabaseService.shared.client

    private init() {}

    // MARK: - Deck by layer + language

    struct DeckIdResult: Decodable { let id: UUID }

    /// Fetch deck ID for a curriculum layer and language pair.
    func fetchDeckId(layerCode: String, targetLanguageCode: String, baseLanguageCode: String) async throws -> UUID {
        let result: DeckIdResult = try await client
            .from("decks")
            .select("id")
            .eq("layer_code", value: layerCode)
            .eq("language_code", value: targetLanguageCode)
            .eq("base_language", value: baseLanguageCode)
            .single()
            .execute()
            .value
        return result.id
    }

    /// Fetch all cards for a deck (full CardData).
    func fetchCards(deckId: UUID, orderBySortOrder: Bool = true) async throws -> [CardData] {
        if orderBySortOrder {
            let cards: [CardData] = try await client
                .from("cards")
                .select()
                .eq("deck_id", value: deckId.uuidString)
                .order("sort_order", ascending: true)
                .execute()
                .value
            return cards
        } else {
            let cards: [CardData] = try await client
                .from("cards")
                .select()
                .eq("deck_id", value: deckId.uuidString)
                .execute()
                .value
            return cards
        }
    }

    /// Fetch cards for a curriculum layer (resolves deck by layer + languages, then loads cards).
    func fetchCardsForLayer(layerCode: String, targetLanguageCode: String, baseLanguageCode: String) async throws -> [CardData] {
        let deckId = try await fetchDeckId(layerCode: layerCode, targetLanguageCode: targetLanguageCode, baseLanguageCode: baseLanguageCode)
        return try await fetchCards(deckId: deckId)
    }

    /// Lightweight card result (front, back only) for vocabulary/café use.
    struct CardFrontBack: Decodable {
        let front: String
        let back: String
    }

    /// Fetch only front/back for a deck (e.g. café vocabulary).
    func fetchCardsFrontBack(deckId: UUID) async throws -> [CardFrontBack] {
        let cards: [CardFrontBack] = try await client
            .from("cards")
            .select("front, back")
            .eq("deck_id", value: deckId.uuidString)
            .execute()
            .value
        return cards
    }
}
