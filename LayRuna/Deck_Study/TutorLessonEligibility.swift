// TutorLessonEligibility.swift
// LayRuna — Tutor Lesson Mode: subscription, mastery, cache keys, seen flags.

import Foundation

enum TutorLessonKind: String {
    case postLayer
    case preLayer
}

enum TutorLessonEligibility {
    
    private static let scriptPrefix = "LayRuna_tutorLesson_script"
    private static let seenPrefix = "LayRuna_tutorLesson_seen"
    
    /// Layer with flashcards from curriculum if the instance is empty.
    static func layerWithVocabulary(_ layer: Layer) -> Layer {
        if !layer.flashcards.isEmpty { return layer }
        if let full = LayerMethodCurriculum.layers[layer.code], !full.flashcards.isEmpty {
            return full
        }
        return layer
    }
    
    static func targetVocabulary(from layer: Layer) -> [String] {
        let L = layerWithVocabulary(layer)
        let terms = L.flashcards.map { $0.targetText.trimmingCharacters(in: .whitespacesAndNewlines) }
        return Array(Set(terms)).filter { !$0.isEmpty }.sorted { $0.count > $1.count }
    }
    
    static func vocabularyPromptLines(from layer: Layer) -> String {
        let L = layerWithVocabulary(layer)
        let lines = L.flashcards.map { "\($0.baseText) → \($0.targetText)" }
        return lines.joined(separator: "\n")
    }
    
    static func firstCurriculumLayerCode() -> String? {
        LayerMethodCurriculum.allLayersSorted.first?.code.lowercased()
    }
    
    /// Post-layer tutor audio: Plus/Pro always; free members get every Layer 1 lesson (1a, 1b, 1c).
    static func isPostLayerSubscriptionAllowed(for layer: Layer) -> Bool {
        if UserSession.shared.canAccess(.premiumContent) { return true }
        return isFreeLessonLayer(layer.code)
    }

    /// Free Classroom lessons: the layer's leading number is 1 ("1a"/"1b"/"1c"; NOT "10a"…"13a").
    /// The paywall (premiumContent) starts at 2a.
    static func isFreeLessonLayer(_ code: String) -> Bool {
        let digits = code.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber }
        return Int(digits) == 1
    }
    
    static func isCurriculumLayer(_ layer: Layer) -> Bool {
        LayerMethodCurriculum.layers[layer.code] != nil
    }
    
    static func scriptCacheKey(kind: TutorLessonKind, layerCode: String, tutorId: String, baseCode: String, targetCode: String) -> String {
        "\(scriptPrefix)_\(kind.rawValue)_\(layerCode.lowercased())_\(tutorId)_\(baseCode)_\(targetCode)"
    }
    
    static func seenCacheKey(kind: TutorLessonKind, layerCode: String, tutorId: String, baseCode: String, targetCode: String) -> String {
        "\(seenPrefix)_\(kind.rawValue)_\(layerCode.lowercased())_\(tutorId)_\(baseCode)_\(targetCode)"
    }
    
    static func cachedScript(kind: TutorLessonKind, layerCode: String, tutorId: String, baseCode: String, targetCode: String) -> String? {
        let key = scriptCacheKey(kind: kind, layerCode: layerCode, tutorId: tutorId, baseCode: baseCode, targetCode: targetCode)
        let s = UserDefaults.standard.string(forKey: key)
        return (s?.isEmpty == false) ? s : nil
    }
    
    static func storeScript(_ script: String, kind: TutorLessonKind, layerCode: String, tutorId: String, baseCode: String, targetCode: String) {
        let key = scriptCacheKey(kind: kind, layerCode: layerCode, tutorId: tutorId, baseCode: baseCode, targetCode: targetCode)
        UserDefaults.standard.set(script, forKey: key)
    }
    
    static func hasSeenLesson(kind: TutorLessonKind, layerCode: String, tutorId: String, baseCode: String, targetCode: String) -> Bool {
        let key = seenCacheKey(kind: kind, layerCode: layerCode, tutorId: tutorId, baseCode: baseCode, targetCode: targetCode)
        return UserDefaults.standard.bool(forKey: key)
    }
    
    /// Call as soon as the lesson UI is shown so it never auto-presents again.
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
    
    /// Previous layer has 90%+ study progress (matches in-group unlock; café is not required between adjacent layers).
    static func previousLayerMasteredForPreLesson(layer: Layer) -> Layer? {
        guard let prev = layer.previousLayer else { return nil }
        let code = prev.code
        let progressExact = UserDefaults.standard.double(forKey: "layer_progress_\(code)")
        let progressLower = UserDefaults.standard.double(forKey: "layer_progress_\(code.lowercased())")
        let progress = max(progressExact, progressLower)
        guard progress >= 0.9 else { return nil }
        return prev
    }
    
    static func shouldShowPreLayerReview(layer: Layer, isPracticeMode: Bool) -> Bool {
        if isPracticeMode { return false }
        if !isCurriculumLayer(layer) { return false }
        guard let prev = previousLayerMasteredForPreLesson(layer: layer) else { return false }
        let prevVocab = layerWithVocabulary(prev)
        if prevVocab.flashcards.isEmpty { return false }
        let tutorId = UserSession.shared.activeTutor.id
        let base = UserSession.shared.baseLanguage.code
        let target = UserSession.shared.targetLanguage.code
        if hasSeenLesson(kind: .preLayer, layerCode: layer.code, tutorId: tutorId, baseCode: base, targetCode: target) {
            return false
        }
        return true
    }

    /// If user returns to an unfinished layer (<90%), show a brief recap before continuing practice.
    static func shouldShowReturnRecapForIncompleteLayer(layer: Layer, isPracticeMode: Bool) -> Bool {
        if isPracticeMode { return false }
        if !isCurriculumLayer(layer) { return false }
        let L = layerWithVocabulary(layer)
        if L.flashcards.isEmpty { return false }

        let pExact = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
        let pLower = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code.lowercased())")
        let progress = max(pExact, pLower)
        guard progress > 0, progress < 0.9 else { return false }

        let tutorId = UserSession.shared.activeTutor.id
        let base = UserSession.shared.baseLanguage.code
        let target = UserSession.shared.targetLanguage.code
        return !hasSeenLesson(kind: .preLayer, layerCode: layer.code, tutorId: tutorId, baseCode: base, targetCode: target)
    }
}
