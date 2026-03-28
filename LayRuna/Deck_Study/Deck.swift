// Deck.swift
import Foundation

struct Deck: Decodable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let totalCards: Int
    let studiedCards: Int
    let dueCards: Int
    let newCards: Int
    let progress: Double
    
    // Unlock system properties (optional - may not exist in DB)
    let sortOrder: Int
    let requiredProgress: Double
    
    enum CodingKeys: String, CodingKey {
        case id = "deck_id"
        case title = "deck_title"
        case totalCards = "total_cards"
        case studiedCards = "studied_cards"
        case dueCards = "due_cards"
        case newCards = "new_cards"
        case progress
        case sortOrder = "sort_order"
        case requiredProgress = "required_progress"
    }
    
    // Custom decoder with default values for missing fields
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        totalCards = try container.decodeIfPresent(Int.self, forKey: .totalCards) ?? 0
        studiedCards = try container.decodeIfPresent(Int.self, forKey: .studiedCards) ?? 0
        dueCards = try container.decodeIfPresent(Int.self, forKey: .dueCards) ?? 0
        newCards = try container.decodeIfPresent(Int.self, forKey: .newCards) ?? 0
        progress = try container.decodeIfPresent(Double.self, forKey: .progress) ?? 0
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        requiredProgress = try container.decodeIfPresent(Double.self, forKey: .requiredProgress) ?? 0.9
    }
    
    // Manual init for previews and testing
    init(
        id: UUID,
        title: String,
        totalCards: Int = 0,
        studiedCards: Int = 0,
        dueCards: Int = 0,
        newCards: Int = 0,
        progress: Double = 0,
        sortOrder: Int = 0,
        requiredProgress: Double = 0.9
    ) {
        self.id = id
        self.title = title
        self.totalCards = totalCards
        self.studiedCards = studiedCards
        self.dueCards = dueCards
        self.newCards = newCards
        self.progress = progress
        self.sortOrder = sortOrder
        self.requiredProgress = requiredProgress
    }

    var completionPct: Int { Int((progress * 100).rounded()) }
    
    /// Whether this deck meets the unlock threshold (90% by default)
    var isCompleted: Bool {
        progress >= 0.9
    }
    
    /// Progress needed to unlock next deck (default 90%)
    static let unlockThreshold: Double = 0.9
}

// MARK: - Deck with Unlock State

/// Wrapper that includes unlock information based on previous deck
struct DeckWithUnlockState: Identifiable {
    let deck: Deck
    let isUnlocked: Bool
    let previousDeckTitle: String?
    let progressNeeded: Double
    
    var id: UUID { deck.id }
    
    /// How much more progress is needed to unlock (0 if unlocked)
    var remainingProgress: Double {
        return max(0, Deck.unlockThreshold - progressNeeded)
    }
    
    /// Percentage needed to unlock (for display)
    var remainingPercentage: Int {
        Int((remainingProgress * 100).rounded())
    }
}
