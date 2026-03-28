//
//  CafeTopicEngine.swift
//  LayRuna
//
//  Topic classification and rotation for café conversations. Extracted from LayRunaCafeViewModel.
//

import Foundation

enum CafeTopicEngine {
    static let allTopics: [String] = ["food", "family", "location", "quantity"]
    
    /// Classify the topic of a message (e.g. tutor or user text).
    static func classifyTopic(_ text: String) -> String? {
        let lowerText = text.lowercased()
        if lowerText.contains("comida") || lowerText.contains("comer") ||
           lowerText.contains("food") || lowerText.contains("eat") ||
           lowerText.contains("restaurante") || lowerText.contains("cocin") ||
           lowerText.contains("paella") || lowerText.contains("pizza") ||
           lowerText.contains("hamburgues") || lowerText.contains("beber") ||
           lowerText.contains("agua") || lowerText.contains("water") {
            return "food"
        }
        if lowerText.contains("familia") || lowerText.contains("family") ||
           lowerText.contains("madre") || lowerText.contains("padre") ||
           lowerText.contains("hermano") || lowerText.contains("hijo") ||
           lowerText.contains("niño") || lowerText.contains("marido") ||
           lowerText.contains("mujer") || lowerText.contains("esposa") ||
           lowerText.contains("chico") || lowerText.contains("chica") {
            return "family"
        }
        if lowerText.contains("aquí") || lowerText.contains("allí") ||
           lowerText.contains("here") || lowerText.contains("there") ||
           lowerText.contains("dónde") || lowerText.contains("where") ||
           lowerText.contains("lugar") || lowerText.contains("sitio") {
            return "location"
        }
        if lowerText.contains("cuánto") || lowerText.contains("cuántas") ||
           lowerText.contains("how many") || lowerText.contains("how much") ||
           lowerText.contains("número") || lowerText.contains("total") ||
           lowerText.contains("dos") || lowerText.contains("tres") ||
           lowerText.contains("cinco") {
            return "quantity"
        }
        return nil
    }
    
    /// Classify what topic a vocabulary word belongs to.
    static func classifyTopicForWord(_ word: VocabularyWord) -> String? {
        let targetLower = word.targetText.lowercased()
        let baseLower = word.baseText.lowercased()
        let combined = targetLower + " " + baseLower
        if combined.contains("comida") || combined.contains("food") ||
           combined.contains("beber") || combined.contains("drink") ||
           combined.contains("hamburgues") || combined.contains("pizza") ||
           combined.contains("agua") || combined.contains("water") {
            return "food"
        }
        if combined.contains("familia") || combined.contains("family") ||
           combined.contains("niño") || combined.contains("child") ||
           combined.contains("marido") || combined.contains("husband") ||
           combined.contains("mujer") || combined.contains("wife") ||
           combined.contains("chico") || combined.contains("boy") ||
           combined.contains("chica") || combined.contains("girl") {
            return "family"
        }
        if combined.contains("aquí") || combined.contains("here") ||
           combined.contains("allí") || combined.contains("there") ||
           combined.contains("dónde") || combined.contains("where") {
            return "location"
        }
        if combined.contains("cuánto") || combined.contains("how many") ||
           combined.contains("número") || combined.contains("number") ||
           combined.contains("total") {
            return "quantity"
        }
        return nil
    }
    
    /// Pick the next topic to focus on given vocabulary and what's already been discussed.
    static func pickNextTopic(
        vocabularyWords: [VocabularyWord],
        topicsDiscussedThisSession: Set<String>
    ) -> String? {
        let unusedTopics = allTopics.filter { topic in
            let wordsInTopic = vocabularyWords.filter { word in
                !word.wasUsed && (classifyTopicForWord(word) == topic)
            }
            return wordsInTopic.count > 0
        }
        let freshTopics = unusedTopics.filter { !topicsDiscussedThisSession.contains($0) }
        if !freshTopics.isEmpty { return freshTopics.randomElement() }
        if !unusedTopics.isEmpty { return unusedTopics.randomElement() }
        return nil
    }
    
    /// Example questions for a topic (for AI prompt).
    static func topicExamples(for topic: String) -> String {
        switch topic {
        case "food":
            return """
            - "¿Qué te gusta comer?"
            - "¿Tienes hambre?"
            - "¿Qué quieres beber?"
            """
        case "family":
            return """
            - "¿Tienes hermanos?"
            - "¿Dónde está tu familia?"
            - "¿Esta es tu familia?"
            """
        case "location":
            return """
            - "¿Dónde estás?"
            - "¿Tu familia está aquí o allí?"
            - "¿Dónde vives?"
            """
        case "quantity":
            return """
            - "¿Cuántas personas hay?"
            - "¿Cuántos hermanos tienes?"
            - "¿Cuántas bebidas quieres?"
            """
        default:
            return ""
        }
    }
}
