import SwiftUI

// MARK: - StudyCard UI Components

/// A view that displays a study card in a flashcard format
struct StudyCardView: View {
    let card: StudyCard
    let showAnswer: Bool
    
    var body: some View {
        VStack(spacing: 16) {
            // Front of card (question)
            VStack {
                Text("study.question".localized)
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Text(card.front)
                    .font(.title2)
                    .fontWeight(.medium)
                    .multilineTextAlignment(.center)
            }
            
            if showAnswer {
                Divider()
                
                // Back of card (answer)
                VStack {
                    Text("study.answer".localized)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text(card.back)
                        .font(.title2)
                        .fontWeight(.medium)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.blue)
                }
            }
        }
        .padding(24)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(radius: 4)
    }
}

// MARK: - Preview

#Preview {
    StudyCardView(
        card: StudyCard(
            id: UUID(),
            front: "¿Cómo estás?",
            back: "How are you?",
            deckId: UUID()
        ),
        showAnswer: true
    )
    .padding()
}
