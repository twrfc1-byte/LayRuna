// TutorLessonScriptService.swift
// LayRuna — GPT-4o lesson scripts (cached in UserDefaults).

import Foundation

@MainActor
enum TutorLessonScriptService {
    
    private static let gpt4o = "gpt-4o"

    private static func layRunaMethodCoreRules(base: LayRunaLanguage, target: LayRunaLanguage) -> String {
        """
        LayRuna method (must follow):
        - Teach as a coherent system, not isolated list items.
        - Explain in \(base.name); say target words naturally in \(target.name) inside context.
        - Use realistic scenarios; prioritize "how would you use this now?" over recall checks.
        - Link current vocabulary to previously mastered layers when natural.
        - Correct gently by embedding the correct form naturally; avoid harsh wording.
        - Keep responses concise and practical (2-4 sentences per turn feel).
        """
    }

    private static func layerSpecificTeachingFlow(for code: String) -> String {
        let prefix = code.lowercased().prefix(1)
        switch prefix {
        case "1":
            return """
            Layer 1 flow:
            - Time-of-day greeting system, not random phrases.
            - Formal/informal contrast with practical context.
            - Teach greeting + natural response pairs.
            """
        case "2":
            return """
            Layer 2 flow:
            - Survival phrases as practical tools.
            - Clarification/help/politeness phrases in real situations.
            - Explicitly connect to Layer 1 greetings.
            """
        case "3":
            return """
            Layer 3 flow:
            - Numbers as tools (prices, floors, quantities, addresses).
            - Context-first examples; then integrated scenario with prior layers.
            """
        default:
            return """
            General flow:
            - Scenario and logic first, then vocabulary.
            - Cumulative, practical, and integrated usage.
            """
        }
    }

    private static func tutorVoiceBrief(for tutorId: String) -> String {
        switch tutorId {
        case "friendly":
            return "Voice style: warm, encouraging, supportive."
        case "direct":
            return "Voice style: precise, structured, no fluff."
        case "playful":
            return "Voice style: energetic, motivating, upbeat."
        case "calm":
            return "Voice style: gentle, elegant, patient."
        case "business":
            return "Voice style: professional, efficient, outcome-focused."
        default:
            return "Voice style: match tutor persona faithfully."
        }
    }
    
    static func sanitizePlainText(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "_", with: "")
        // Drop bracketed stage directions only
        while let r = s.range(of: #"\[[^\]]*\]"#, options: .regularExpression) {
            s.removeSubrange(r)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    static func fallbackPostLessonScript(
        layerName: String,
        vocabularyLines: String,
        baseLanguageName: String,
        targetLanguageName: String
    ) -> String {
        let intro = "tutor.lesson.fallback_post_intro".localized
            .replacingOccurrences(of: "{layer}", with: layerName)
            .replacingOccurrences(of: "{base}", with: baseLanguageName)
            .replacingOccurrences(of: "{target}", with: targetLanguageName)
        return "\(intro)\n\n\(vocabularyLines)"
    }
    
    static func fallbackPreLessonScript(
        layerName: String,
        vocabularyLines: String,
        baseLanguageName: String,
        targetLanguageName: String
    ) -> String {
        let intro = "tutor.lesson.fallback_pre_intro".localized
            .replacingOccurrences(of: "{layer}", with: layerName)
            .replacingOccurrences(of: "{base}", with: baseLanguageName)
            .replacingOccurrences(of: "{target}", with: targetLanguageName)
        return "\(intro)\n\n\(vocabularyLines)"
    }
    
    /// `cacheLayerCode` — for post: completed layer; for pre: layer user is entering (cache key).
    static func scriptForPostLayer(completedLayer: Layer) async -> String {
        let tutor = UserSession.shared.activeTutor
        let base = UserSession.shared.baseLanguage
        let target = UserSession.shared.targetLanguage
        let tutorId = tutor.id
        let baseCode = base.code
        let targetCode = target.code
        let layerCode = completedLayer.code
        
        if let cached = TutorLessonEligibility.cachedScript(
            kind: .postLayer,
            layerCode: layerCode,
            tutorId: tutorId,
            baseCode: baseCode,
            targetCode: targetCode
        ) {
            return cached
        }
        
        let memory = TutorMemoryService.shared.memory
        let nameNote = memory.studentName.map { "The learner's name is \($0). Use it naturally once or twice." } ?? "Name unknown; do not invent a name."
        let interestsNote = memory.interests.isEmpty
            ? ""
            : "Known interests: \(memory.interests.prefix(5).joined(separator: ", ")). Tie one brief example to an interest if it fits naturally."
        
        let vocab = TutorLessonEligibility.vocabularyPromptLines(from: completedLayer)
        let system = """
        You write short spoken lesson scripts for a language-learning app tutor.
        Rules:
        - Explain everything in \(base.name) (the learner's base language).
        - Naturally weave in \(target.name) words and phrases from the vocabulary list when you refer to them (say them in \(target.name), explain in \(base.name)).
        - Match this tutor personality: tone \(tutor.toneStyle), teaching style \(tutor.teachingStyle), energy \(tutor.energyLevel).
        - \(tutorVoiceBrief(for: tutor.id))
        - \(layRunaMethodCoreRules(base: base, target: target))
        - \(layerSpecificTeachingFlow(for: completedLayer.code))
        - \(nameNote)
        - \(interestsNote)
        - Length: 180–220 words maximum for this script.
        - Return plain text only: no markdown, no asterisks, no bullet symbols, no stage directions, no parentheses for actions.
        - Sound like natural speech for text-to-speech.
        """
        
        let user = """
        Layer: \(completedLayer.name) (\(completedLayer.code.uppercased()))
        Vocabulary (base → target):
        \(vocab)
        
        Write the post-layer spoken lesson celebrating completion and deepening memory: real-world context, light pronunciation tips, and a memorable hook per idea (not labeled—woven in).
        Cover every listed vocabulary item at least once.
        """
        
        let script: String
        if LayRunaConfig.openAIKey.isEmpty {
            script = fallbackPostLessonScript(
                layerName: completedLayer.name,
                vocabularyLines: vocab,
                baseLanguageName: base.name,
                targetLanguageName: target.name
            )
        } else {
            do {
                let raw = try await LayRunaAIService.shared.chat(
                    systemPrompt: system,
                    turns: [LayRunaAIService.ChatTurn(role: "user", content: user)],
                    maxTokens: 520,
                    temperature: 0.75,
                    model: gpt4o
                )
                let cleaned = sanitizePlainText(raw)
                script = cleaned.isEmpty
                    ? fallbackPostLessonScript(
                        layerName: completedLayer.name,
                        vocabularyLines: vocab,
                        baseLanguageName: base.name,
                        targetLanguageName: target.name
                    )
                    : cleaned
            } catch {
                print("⚠️ TutorLessonScriptService post-layer: \(error)")
                script = fallbackPostLessonScript(
                    layerName: completedLayer.name,
                    vocabularyLines: vocab,
                    baseLanguageName: base.name,
                    targetLanguageName: target.name
                )
            }
        }
        
        TutorLessonEligibility.storeScript(
            script,
            kind: .postLayer,
            layerCode: layerCode,
            tutorId: tutorId,
            baseCode: baseCode,
            targetCode: targetCode
        )
        return script
    }
    
    /// Recap of `previousLayer` when user is about to study `entryLayer`.
    static func scriptForPreLayerReview(previousLayer: Layer, entryLayer: Layer) async -> String {
        let tutor = UserSession.shared.activeTutor
        let base = UserSession.shared.baseLanguage
        let target = UserSession.shared.targetLanguage
        let tutorId = tutor.id
        let baseCode = base.code
        let targetCode = target.code
        let cacheLayerCode = entryLayer.code
        
        if let cached = TutorLessonEligibility.cachedScript(
            kind: .preLayer,
            layerCode: cacheLayerCode,
            tutorId: tutorId,
            baseCode: baseCode,
            targetCode: targetCode
        ) {
            return cached
        }
        
        let memory = TutorMemoryService.shared.memory
        let nameNote = memory.studentName.map { "The learner's name is \($0). Use it naturally once." } ?? "Name unknown; do not invent a name."
        let interestsNote = memory.interests.isEmpty
            ? ""
            : "Known interests: \(memory.interests.prefix(5).joined(separator: ", ")). Mention lightly if it fits."
        
        let vocab = TutorLessonEligibility.vocabularyPromptLines(from: previousLayer)
        let system = """
        You write short spoken recap scripts for a language-learning app tutor.
        Rules:
        - Explain in \(base.name) (the learner's base language).
        - Naturally use \(target.name) for the words and phrases from the list.
        - Tutor personality: tone \(tutor.toneStyle), teaching style \(tutor.teachingStyle), energy \(tutor.energyLevel).
        - \(tutorVoiceBrief(for: tutor.id))
        - \(layRunaMethodCoreRules(base: base, target: target))
        - \(layerSpecificTeachingFlow(for: previousLayer.code))
        - \(nameNote)
        - \(interestsNote)
        - Length: 100–130 words maximum.
        - Plain text only: no markdown, asterisks, or stage directions.
        - This is a 60-second style recap before a new study session.
        """
        
        let user = """
        The learner mastered layer "\(previousLayer.name)" and is about to start "\(entryLayer.name)".
        Vocabulary to recap (base → target):
        \(vocab)
        
        Give a tight recap of the most useful words and phrases from the previous layer only.
        Cover every listed vocabulary item at least once.
        """
        
        let script: String
        if LayRunaConfig.openAIKey.isEmpty {
            script = fallbackPreLessonScript(
                layerName: previousLayer.name,
                vocabularyLines: vocab,
                baseLanguageName: base.name,
                targetLanguageName: target.name
            )
        } else {
            do {
                let raw = try await LayRunaAIService.shared.chat(
                    systemPrompt: system,
                    turns: [LayRunaAIService.ChatTurn(role: "user", content: user)],
                    maxTokens: 320,
                    temperature: 0.7,
                    model: gpt4o
                )
                let cleaned = sanitizePlainText(raw)
                script = cleaned.isEmpty
                    ? fallbackPreLessonScript(
                        layerName: previousLayer.name,
                        vocabularyLines: vocab,
                        baseLanguageName: base.name,
                        targetLanguageName: target.name
                    )
                    : cleaned
            } catch {
                print("⚠️ TutorLessonScriptService pre-layer: \(error)")
                script = fallbackPreLessonScript(
                    layerName: previousLayer.name,
                    vocabularyLines: vocab,
                    baseLanguageName: base.name,
                    targetLanguageName: target.name
                )
            }
        }
        
        TutorLessonEligibility.storeScript(
            script,
            kind: .preLayer,
            layerCode: cacheLayerCode,
            tutorId: tutorId,
            baseCode: baseCode,
            targetCode: targetCode
        )
        return script
    }
}
