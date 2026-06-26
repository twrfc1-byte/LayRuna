// TutorLessonPlanService.swift
// LayRuna — AI-generated structured lessons per layer + deterministic offline fallback.

import Foundation

@MainActor
enum TutorLessonPlanService {
    
    private static let gpt4o = "gpt-4o"
    private static let planVersion = "v4"

    /// Distilled from LayRuna_Tutor_Prompts.docx so lesson generation follows the same pedagogy.
    private static func layRunaMethodCoreRules(base: LayRunaLanguage, target: LayRunaLanguage) -> String {
        """
        LayRuna method (must follow):
        - Teach the layer as a coherent system, not isolated word lists.
        - Explain all instruction in \(base.name). Say target words in \(target.name) naturally inside that explanation.
        - Teach words that belong together in real situations together (greeting + response pairs, phrase clusters).
        - Prefer usage checks over recall checks: ask how to use language in realistic situations.
        - Connect this layer to prior known layers so knowledge compounds.
        - Correct gently by modeling the correct form naturally; do not use harsh error language.
        - Keep tutor turns concise and practical; avoid filler and avoid bullet-list style teaching.
        """
    }

    private static func layerSpecificTeachingFlow(for code: String) -> String {
        let prefix = code.lowercased().prefix(1)
        switch prefix {
        case "1":
            return """
            Layer flow for greetings:
            - Teach time-of-day greetings as a social system (not random phrases).
            - Teach formal vs informal with concrete context contrasts.
            - Teach opener + natural response as pairs.
            - Use role-play checks (pharmacy/cafe/hotel) rather than definition recall.
            """
        case "2":
            return """
            Layer flow for survival phrases:
            - Frame phrases as practical tools for real travel situations.
            - Prioritize attention/get-help/clarification phrases and politeness pairs.
            - Explicitly connect to greetings from Layer 1.
            - Validate with one complete end-to-end scenario.
            """
        case "3":
            return """
            Layer flow for numbers 1-10:
            - Teach numbers as tools for prices, floors, quantities, and addresses.
            - Introduce in small chunks with immediate situational use.
            - Then combine with greetings + survival phrases in one realistic exchange.
            """
        default:
            return """
            General layer flow:
            - Start from scenario and logic first, then vocabulary.
            - Keep examples practical and cumulative with prior layers.
            - Close with integrated usage, not isolated drill.
            """
        }
    }

    private static func tutorVoiceBrief(for tutorId: String) -> String {
        switch tutorId {
        case "friendly":
            return "Tutor voice: Sofia-style warm, encouraging, supportive; high warmth, practical clarity."
        case "direct":
            return "Tutor voice: George/Fred-style structured, concise, high standards, low fluff."
        case "playful":
            return "Tutor voice: Kayla-style energetic, motivating, scenario-rich, upbeat."
        case "calm":
            return "Tutor voice: Claudia-style elegant, patient, gentle confidence, reflective pacing."
        case "business":
            return "Tutor voice: professional, polished, efficient, context tied to work/travel outcomes."
        default:
            return "Tutor voice: match tutor profile exactly with clear, human teaching language."
        }
    }
    
    private static func planCacheKey(
        kind: TutorLessonKind,
        layerCode: String,
        tutorId: String,
        baseCode: String,
        targetCode: String
    ) -> String {
        "LayRuna_tutorLesson_plan_\(planVersion)_\(kind.rawValue)_\(layerCode.lowercased())_\(tutorId)_\(baseCode)_\(targetCode)"
    }
    
    static func cachedPlan(
        kind: TutorLessonKind,
        layerCode: String,
        tutorId: String,
        baseCode: String,
        targetCode: String
    ) -> TutorLessonPlan? {
        let key = planCacheKey(kind: kind, layerCode: layerCode, tutorId: tutorId, baseCode: baseCode, targetCode: targetCode)
        guard let data = UserDefaults.standard.data(forKey: key),
              let plan = try? JSONDecoder().decode(TutorLessonPlan.self, from: data) else { return nil }
        let valid = plan.validatedSegments()
        guard !valid.isEmpty else { return nil }
        return TutorLessonPlan(title: plan.title, segments: valid)
    }
    
    private static func storePlan(
        _ plan: TutorLessonPlan,
        kind: TutorLessonKind,
        layerCode: String,
        tutorId: String,
        baseCode: String,
        targetCode: String
    ) {
        let key = planCacheKey(kind: kind, layerCode: layerCode, tutorId: tutorId, baseCode: baseCode, targetCode: targetCode)
        if let data = try? JSONEncoder().encode(plan) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    
    // MARK: - Public API
    
    /// Deterministic deck-vocabulary lesson (same as offline / AI-failure path). Use when you must show a lesson without waiting on the network.
    static func deterministicFallbackPlan(layer: Layer, preLayer: Bool) -> TutorLessonPlan {
        let base = UserSession.shared.baseLanguage
        let target = UserSession.shared.targetLanguage
        return fallbackClassroomPlan(layer: layer, base: base, target: target, preLayer: preLayer)
    }
    
    static func lessonPlanForPostLayer(completedLayer: Layer) async -> TutorLessonPlan {
        let tutor = UserSession.shared.activeTutor
        let base = UserSession.shared.baseLanguage
        let target = UserSession.shared.targetLanguage
        let layer = TutorLessonEligibility.layerWithVocabulary(completedLayer)
        
        if let cached = cachedPlan(
            kind: .postLayer,
            layerCode: layer.code,
            tutorId: tutor.id,
            baseCode: base.code,
            targetCode: target.code
        ) {
            return cached
        }
        
        let plan: TutorLessonPlan
        if LayRunaConfig.openAIKey.isEmpty || LayRunaConfig.isOfflineModeEnabled {
            plan = fallbackClassroomPlan(layer: layer, base: base, target: target, preLayer: false)
        } else {
            do {
                plan = try await generateClassroomPlanWithAI(layer: layer, base: base, target: target, tutor: tutor, preLayer: false, entryLayerName: nil)
            } catch {
                print("⚠️ TutorLessonPlanService post-layer AI: \(error)")
                plan = fallbackClassroomPlan(layer: layer, base: base, target: target, preLayer: false)
            }
        }
        
        let covered = ensureVocabularyCoverage(plan: plan, layer: layer, base: base, target: target)
        storePlan(covered, kind: .postLayer, layerCode: layer.code, tutorId: tutor.id, baseCode: base.code, targetCode: target.code)
        return covered
    }
    
    static func lessonPlanForPreLayerReview(previousLayer: Layer, entryLayer: Layer) async -> TutorLessonPlan {
        let tutor = UserSession.shared.activeTutor
        let base = UserSession.shared.baseLanguage
        let target = UserSession.shared.targetLanguage
        let prev = TutorLessonEligibility.layerWithVocabulary(previousLayer)
        
        if let cached = cachedPlan(
            kind: .preLayer,
            layerCode: entryLayer.code,
            tutorId: tutor.id,
            baseCode: base.code,
            targetCode: target.code
        ) {
            return cached
        }
        
        let plan: TutorLessonPlan
        if LayRunaConfig.openAIKey.isEmpty || LayRunaConfig.isOfflineModeEnabled {
            plan = fallbackClassroomPlan(layer: prev, base: base, target: target, preLayer: true)
        } else {
            do {
                plan = try await generateClassroomPlanWithAI(layer: prev, base: base, target: target, tutor: tutor, preLayer: true, entryLayerName: entryLayer.name)
            } catch {
                print("⚠️ TutorLessonPlanService pre-layer AI: \(error)")
                plan = fallbackClassroomPlan(layer: prev, base: base, target: target, preLayer: true)
            }
        }
        
        let covered = ensureVocabularyCoverage(plan: plan, layer: prev, base: base, target: target)
        storePlan(covered, kind: .preLayer, layerCode: entryLayer.code, tutorId: tutor.id, baseCode: base.code, targetCode: target.code)
        return covered
    }
    
    // MARK: - AI generation
    
    private static func generateClassroomPlanWithAI(
        layer: Layer,
        base: LayRunaLanguage,
        target: LayRunaLanguage,
        tutor: TutorPersonality,
        preLayer: Bool,
        entryLayerName: String?
    ) async throws -> TutorLessonPlan {
        let vocab = TutorLessonEligibility.vocabularyPromptLines(from: layer)
        let memory = TutorMemoryService.shared.memory
        let nameNote = memory.studentName.map { "Learner name: \($0)." } ?? ""
        
        let system = """
        You design structured classroom-style language lessons as JSON only.
        Output must be a single JSON object (no markdown fences, no commentary) matching this schema:
        {
          "title": "short lesson title in \(base.name)",
          "segments": [ segment, ... ]
        }
        Each segment is either:
        { "id": "unique string", "kind": "instruction", "instructionText": "..." }
        OR
        { "id": "unique string", "kind": "mcq", "prompt": "...", "options": ["full phrase 1","full phrase 2","full phrase 3","full phrase 4"], "correctIndex": 0, "explanation": "...", "thinkSeconds": 28 }
        (You may use the key "choices" instead of "options" if needed; same array of strings.)
        
        Rules:
        - Use \(base.name) for all instructions, prompts, and explanations.
        - Weave \(target.name) words/phrases from the vocabulary list naturally in instruction segments (say them in \(target.name), explain in \(base.name)).
        - Include exactly \(preLayer ? "2" : "3") instruction segments and exactly \(preLayer ? "2" : "4") mcq segments (alternation not required).
        - Instruction segments: \(preLayer ? "80–120" : "100–160") words each — real teaching, examples, memory hooks, not bullet lists.
        - MCQ: test understanding of the layer vocabulary; exactly 4 options as real \(target.name) words/phrases (or short clauses) drawn from the vocabulary — never labels like "Option A" or placeholder text; one clearly correct; thinkSeconds between 22 and 35.
        - Tutor vibe: \(tutor.teachingStyle), energy \(tutor.energyLevel).
        - \(tutorVoiceBrief(for: tutor.id))
        - \(layRunaMethodCoreRules(base: base, target: target))
        - \(layerSpecificTeachingFlow(for: layer.code))
        \(nameNote)
        """
        
        let user: String
        if preLayer, let nextName = entryLayerName {
            user = """
            Context: Quick recap before the learner starts the next unit "\(nextName)".
            Previous layer: \(layer.name) (\(layer.code)).
            Vocabulary (base → target):
            \(vocab)
            Teach as a compact recap lesson: introduce every listed word in context, reinforce system logic, and check use with short scenarios.
            """
        } else {
            user = """
            Post-study lesson for layer: \(layer.name) (\(layer.code)).
            Vocabulary (base → target):
            \(vocab)
            Cover every listed word. Introduce, contextualize, practice, and check usage before closing.
            """
        }
        
        let raw = try await LayRunaAIService.shared.chat(
            systemPrompt: system,
            turns: [LayRunaAIService.ChatTurn(role: "user", content: user)],
            maxTokens: 4096,
            temperature: 0.65,
            model: gpt4o
        )
        
        let cleaned = extractJSONObject(from: raw)
        guard let data = cleaned.data(using: .utf8) else {
            throw LayRunaAIError.invalidResponse
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let decoded = try decoder.decode(TutorLessonPlan.self, from: data)
        let valid = decoded.validatedSegments()
        guard valid.count >= 3 else {
            throw LayRunaAIError.invalidResponse
        }
        return TutorLessonPlan(title: decoded.title, segments: valid)
    }
    
    private static func extractJSONObject(from raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            let lines = s.split(separator: "\n", omittingEmptySubsequences: false)
            if lines.count >= 2 {
                // drop ```json or ``` first line
                let rest = lines.dropFirst()
                if let lastBacktick = rest.lastIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "```" }) {
                    let inner = rest[..<lastBacktick]
                    s = inner.joined(separator: "\n")
                }
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    // MARK: - Fallback (offline / AI failure)
    
    private static func fallbackClassroomPlan(
        layer: Layer,
        base: LayRunaLanguage,
        target: LayRunaLanguage,
        preLayer: Bool
    ) -> TutorLessonPlan {
        let fullLayer = TutorLessonEligibility.layerWithVocabulary(layer)
        let cards = Array(
            fullLayer.flashcards.filter {
                !$0.baseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !$0.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            .prefix(12)
        )
        let layerTitle = LayerMethodCurriculum.localizedLayerName(for: layer.code)
        
        var segments: [TutorLessonSegment] = []
        let idPrefix = UUID().uuidString.prefix(8)
        
        let intro = "tutor.lesson.classroom.fallback_intro".localized(with: [
            "layer": layerTitle,
            "target": target.name,
            "base": base.name
        ])
        segments.append(TutorLessonSegment(
            id: "\(idPrefix)-i1",
            kind: "instruction",
            instructionText: intro,
            prompt: nil,
            options: nil,
            correctIndex: nil,
            explanation: nil,
            thinkSeconds: nil
        ))
        
        let mid = cards.isEmpty
            ? "tutor.lesson.classroom.fallback_mid_empty".localized
            : "tutor.lesson.classroom.fallback_mid".localized(with: [
                "target": target.name,
                "pairs": cards.prefix(6).map { "\($0.baseText) → \($0.targetText)" }.joined(separator: "; ")
            ])
        segments.append(TutorLessonSegment(
            id: "\(idPrefix)-i2",
            kind: "instruction",
            instructionText: mid,
            prompt: nil,
            options: nil,
            correctIndex: nil,
            explanation: nil,
            thinkSeconds: nil
        ))
        
        if !preLayer {
            let outro = "tutor.lesson.classroom.fallback_outro".localized
            segments.append(TutorLessonSegment(
                id: "\(idPrefix)-i3",
                kind: "instruction",
                instructionText: outro,
                prompt: nil,
                options: nil,
                correctIndex: nil,
                explanation: nil,
                thinkSeconds: nil
            ))
        }
        
        // MCQs from flashcards (distractors from siblings)
        let targets = cards.map { $0.targetText }
        for (idx, card) in cards.prefix(preLayer ? 2 : 4).enumerated() {
            let others = targets.filter { $0 != card.targetText }
            var opts = [card.targetText]
            opts.append(contentsOf: others.shuffled().prefix(3))
            while opts.count < 4, let o = others.randomElement(), !opts.contains(o) { opts.append(o) }
            opts = Array(opts.prefix(4)).shuffled()
            guard let correctIdx = opts.firstIndex(of: card.targetText) else { continue }
            
            let prompt = "tutor.lesson.classroom.mcq_prompt_meaning".localized(with: [
                "basePhrase": card.baseText,
                "targetLang": target.name
            ])
            let explanation = "tutor.lesson.classroom.mcq_explain".localized(with: [
                "basePhrase": card.baseText,
                "targetPhrase": card.targetText
            ])
            segments.append(TutorLessonSegment(
                id: "\(idPrefix)-q\(idx)",
                kind: "mcq",
                instructionText: nil,
                prompt: prompt,
                options: opts,
                correctIndex: correctIdx,
                explanation: explanation,
                thinkSeconds: preLayer ? 24 : 28
            ))
        }
        
        let title = "tutor.lesson.classroom.title_format".localized(with: ["layer": layerTitle])
        return TutorLessonPlan(title: title, segments: segments)
    }

    /// Ensures every target-language term from the layer is introduced and appends a final recap beat.
    /// The recap is intentional: before flashcards, the tutor should run each term + meaning + sample usage.
    private static func ensureVocabularyCoverage(
        plan: TutorLessonPlan,
        layer: Layer,
        base: LayRunaLanguage,
        target: LayRunaLanguage
    ) -> TutorLessonPlan {
        let fullLayer = TutorLessonEligibility.layerWithVocabulary(layer)
        let targetTerms = Array(Set(fullLayer.flashcards.map {
            $0.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
        })).filter { !$0.isEmpty }
        guard !targetTerms.isEmpty else { return plan }

        let searchableText = plan.segments.map { seg in
            [
                seg.instructionText ?? "",
                seg.prompt ?? "",
                (seg.options ?? []).joined(separator: " "),
                seg.explanation ?? ""
            ].joined(separator: " ")
        }.joined(separator: " \n ").lowercased()

        let missing = targetTerms.filter { term in
            !searchableText.contains(term.lowercased())
        }

        let vocabPairs: [(target: String, base: String)] = fullLayer.flashcards
            .map { card in
                (
                    card.targetText.trimmingCharacters(in: .whitespacesAndNewlines),
                    card.baseText.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            .filter { !$0.0.isEmpty && !$0.1.isEmpty }

        let recapList = vocabPairs
            .map { "\($0.target) = \($0.base)" }
            .joined(separator: "; ")

        var coverageText = ""
        if !missing.isEmpty {
            let missingPreview = missing.prefix(14).joined(separator: ", ")
            coverageText +=
                "Before the final recap, quickly introduce these \(target.name) terms that were not clearly covered yet: \(missingPreview). "
        }
        coverageText +=
            "Final vocabulary recap before flashcards: Go through each term one by one. " +
            "For every term, say the \(target.name) word, then give the \(base.name) meaning, then give one short practical sentence in \(target.name). " +
            "Keep a steady pace and pause briefly between items. Terms: \(recapList)"

        var segments = plan.segments
        segments.append(TutorLessonSegment(
            id: "\(UUID().uuidString.prefix(8))-coverage",
            kind: "instruction",
            instructionText: coverageText,
            prompt: nil,
            options: nil,
            correctIndex: nil,
            explanation: nil,
            thinkSeconds: nil
        ))
        let normalized = TutorLessonPlan(title: plan.title, segments: segments)
        return TutorLessonPlan(title: normalized.title, segments: normalized.validatedSegments())
    }
}
