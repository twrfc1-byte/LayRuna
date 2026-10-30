// TutorLessonEligibility.swift
// LayRuna — Classroom lesson rules: curriculum vocabulary, when the post-layer lesson shows, seen flags.

import Foundation

enum TutorLessonKind: String {
    case postLayer
    case preLayer
}

enum TutorLessonEligibility {
    
    private static let seenPrefix = "LayRuna_tutorLesson_seen"
    
    /// Layer with flashcards from curriculum if the instance is empty.
    static func layerWithVocabulary(_ layer: Layer) -> Layer {
        if !layer.flashcards.isEmpty { return layer }
        if let full = LayerMethodCurriculum.layers[layer.code], !full.flashcards.isEmpty {
            return full
        }
        return layer
    }
    
    static func isCurriculumLayer(_ layer: Layer) -> Bool {
        LayerMethodCurriculum.layers[layer.code] != nil
    }
    
    static func seenCacheKey(kind: TutorLessonKind, layerCode: String, tutorId: String, baseCode: String, targetCode: String) -> String {
        "\(seenPrefix)_\(kind.rawValue)_\(layerCode.lowercased())_\(tutorId)_\(baseCode)_\(targetCode)"
    }
    
    /// Records that the lesson was shown (called when the call screen opens).
    static func markLessonSeen(kind: TutorLessonKind, layerCode: String, tutorId: String, baseCode: String, targetCode: String) {
        let key = seenCacheKey(kind: kind, layerCode: layerCode, tutorId: tutorId, baseCode: baseCode, targetCode: targetCode)
        UserDefaults.standard.set(true, forKey: key)
    }
    
    static func shouldShowPostLayerLesson(
        layer: Layer,
        sessionScore: Int,
        isPracticeMode: Bool
    ) -> Bool {
        if isPracticeMode { return false }
        if !isCurriculumLayer(layer) { return false }
        let L = layerWithVocabulary(layer)
        if L.flashcards.isEmpty { return false }
        guard sessionScore >= 90 else { return false }
        // Lesson → Deck → Café: the lesson normally comes before the deck, so don't repeat it
        // after the deck when it's already done (grandfathered decks still get it here).
        if LocalProgressStore.lessonCompleted(layer.code) { return false }
        // Always show post-layer lesson after a passing run so flow stays consistent:
        // complete deck -> lesson -> cafe practice.
        return true
    }
}
