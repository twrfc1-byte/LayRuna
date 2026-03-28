
import Foundation

struct ConversationMessage: Identifiable {
    let id = UUID()
    let isUser: Bool  // ⬅️ CHANGED from isFromUser
    let text: String
    let timestamp: Date
    let translation: String?

    init(
        isUser: Bool,
        text: String,
        timestamp: Date = Date(),
        translation: String? = nil
    ) {
        self.isUser = isUser
        self.text = text
        self.timestamp = timestamp
        self.translation = translation
    }
}
