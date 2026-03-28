import Foundation

/// Represents a single flashcard for studying
/// Matches your actual Supabase cards table: id, front, back, deck_id
struct StudyCard: Identifiable, Codable {
    let id: UUID
    let front: String
    let back: String
    let deckId: UUID
    
    // These don't exist in your DB, so we provide computed defaults
    var pronunciation: String? { nil }
    var difficulty: Int { 1 }
    
    enum CodingKeys: String, CodingKey {
        case id
        case front
        case back
        case deckId = "deck_id"
    }
    
    init(
        id: UUID = UUID(),
        front: String,
        back: String,
        deckId: UUID
    ) {
        self.id = id
        self.front = front
        self.back = back
        self.deckId = deckId
    }
}
