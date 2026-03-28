//
//  StoryGeneratorService.swift
//  LayRuna
//
//  Generates coherent, immersive story segments for the Storytelling game.
//  Uses AI when available (personalized, relevant); falls back to curated stories.
//  Image keys support custom illustrations (e.g. story_beach_friends in Assets).
//

import Foundation

// MARK: - Segment with text + image key for memory/immersion

struct StorySegment: Identifiable {
    let id = UUID()
    let text: String
    /// Asset name suffix when no AI image: load Image("story_\(imageKey)")
    let imageKey: String
    /// Prompt for AI image generation — chain-links scene + vocabulary for memory
    var imagePrompt: String?
    /// Filled when we generate image from imagePrompt (DALL·E)
    var generatedImageData: Data?
    
    init(text: String, imageKey: String, imagePrompt: String? = nil, generatedImageData: Data? = nil) {
        self.text = text
        self.imageKey = imageKey
        self.imagePrompt = imagePrompt
        self.generatedImageData = generatedImageData
    }
    
    func withGeneratedImage(_ data: Data?) -> StorySegment {
        StorySegment(text: text, imageKey: imageKey, imagePrompt: imagePrompt, generatedImageData: data)
    }
}

// MARK: - Story Generator

enum StoryGeneratorService {
    
    /// Asset keys we have (or will add) in Assets — use for showing custom story images.
    private static let storyAssetKeys: Set<String> = [
        "beach_friends_meet", "beach_friends_talk", "beach_food_drink", "beach_sunset",
        "cafe_morning", "cafe_order", "market_buy", "home_evening",
        "history_cultures_meet", "history_words_travel", "history_books", "history_door",
        "fantasy_castle", "fantasy_magic", "fantasy_quest", "fantasy_end",
        "city_friends", "city_spot", "city_meet", "city_night", "scene"
    ]
    
    static func hasAsset(for imageKey: String) -> Bool { storyAssetKeys.contains(imageKey) }
    
    /// Generate 4 story segments: AI if possible, else curated. Relevant, interactive, immersive.
    static func generateStory(
        category: StoryCategory,
        targetWords: [String],
        targetLanguageCode: String,
        baseLanguageName: String
    ) async -> [StorySegment] {
        let memory = TutorMemoryService.shared.memory
        let characterName = memory.studentName?.trimmingCharacters(in: .whitespaces).isEmpty == false
            ? memory.studentName!
            : "Diego"
        let interests = memory.interests.prefix(3).joined(separator: ", ")
        let targetLang = localeName(for: targetLanguageCode)
        
        if let segments = await generateViaAI(
            category: category,
            targetWords: targetWords,
            targetLang: targetLang,
            baseLang: baseLanguageName,
            characterName: characterName,
            interests: interests
        ) {
            return segments
        }
        return curatedSegments(category: category, targetWords: targetWords, characterName: characterName)
    }
    
    /// Language name for AI prompts; works for any supported target language (no hardcoded Spanish/English).
    private static func localeName(for code: String) -> String {
        let key = String(code.prefix(2))
        let map: [String: String] = [
            "es": "Spanish", "fr": "French", "de": "German", "it": "Italian", "pt": "Portuguese",
            "ja": "Japanese", "ko": "Korean", "zh": "Chinese", "ar": "Arabic", "ru": "Russian",
            "hi": "Hindi", "tr": "Turkish", "nl": "Dutch", "pl": "Polish", "sv": "Swedish"
        ]
        return map[key] ?? key
    }
    
    // MARK: - AI generation
    
    private static func generateViaAI(
        category: StoryCategory,
        targetWords: [String],
        targetLang: String,
        baseLang: String,
        characterName: String,
        interests: String
    ) async -> [StorySegment]? {
        guard LayRunaConfig.openAIKey.isEmpty == false else { return nil }
        
        let wordList = targetWords.prefix(8).joined(separator: ", ")
        let categoryInstruction: String
        switch category {
        case .history:
            categoryInstruction = "The story MUST be about history and culture: connections between \(baseLang) and \(targetLang), exploration, shared events, or how languages met. No food/cooking focus unless it’s a historical moment."
        case .travel:
            categoryInstruction = "The story MUST be a travel story: airport, hotel, beach, market, new city, or a trip. Scenes and plot must center on traveling, not on the learner’s hobbies."
        case .dailyLife:
            categoryInstruction = "The story MUST be everyday life: morning routine, café, meeting friends, shopping, home, work. You may lightly mention the learner’s interests (e.g. food) only if it fits this setting."
        case .fantasy:
            categoryInstruction = "The story MUST be light fantasy: castle, quest, magic, a small adventure. Keep it simple and evocative. No real-world hobbies as the main theme."
        case .popCulture:
            categoryInstruction = "The story MUST be pop culture: music, film, city life, a concert, a movie reference, or meeting someone at a cool spot. Not centered on food or cooking unless it’s a quick line."
        }
        
        let interestsRule: String
        if interests.isEmpty {
            interestsRule = ""
        } else {
            interestsRule = "- Optional light touch only: you MAY mention the learner’s interests (\(interests)) in at most ONE segment, or not at all. The chosen category must define the story; do not make every story about the same topic (e.g. not every story about paella or food)."
        }
        
        let systemPrompt = """
You are an expert language-learning content writer. Write a SHORT immersive story in \(targetLang) only.

CRITICAL: The story theme and setting MUST match the chosen category. Balance variety: do not repeat the same topic (e.g. paella, cooking) across stories. Each category should feel distinct.

RULES:
- Exactly 4 segments. Each segment is 1-2 sentences (max 25 words per segment).
- Main character: \(characterName). Use their name in the story.
\(interestsRule)
- You MUST use these vocabulary words naturally (at least 6 different ones across the story): \(wordList)
- \(categoryInstruction)

For each segment you must also provide an IMAGE_PROMPT for generating an illustration. The image should:
1) Show the scene literally (who, where, what is happening — e.g. "Three friends meeting at a sunny beach, waving").
2) Chain-link to the vocabulary: visually suggest or highlight the KEY WORD(S) from this segment so the learner remembers the word by linking it to the image. Be explicit (e.g. "with a speech bubble saying 'hola'" or "clearly showing them ordering coffee").
3) Style: simple, clear, friendly illustration suitable for language learning. No text in the image except if it helps the vocabulary link.
Keep each IMAGE_PROMPT to 1-2 sentences in English, under 150 characters.

Output format — use EXACTLY this. No other text before or after:
SEGMENT_1
[first segment text in \(targetLang)]
IMAGE_PROMPT_1
[image prompt in English: scene + vocabulary chain-link]
SEGMENT_2
[second segment text]
IMAGE_PROMPT_2
[image prompt]
SEGMENT_3
[third segment text]
IMAGE_PROMPT_3
[image prompt]
SEGMENT_4
[fourth segment text]
IMAGE_PROMPT_4
[image prompt]
"""
        
        do {
            let response = try await LayRunaAIService.shared.chat(
                systemPrompt: systemPrompt,
                turns: [LayRunaAIService.ChatTurn(role: "user", content: "Generate the story now.")],
                maxTokens: 520,
                temperature: 0.7
            )
            return parseAIStoryResponse(response)
        } catch {
            print("⚠️ StoryGeneratorService: AI failed \(error), using curated.")
            return nil
        }
    }
    
    private static func parseAIStoryResponse(_ raw: String) -> [StorySegment]? {
        let blocks = raw.components(separatedBy: "SEGMENT_")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var segments: [StorySegment] = []
        let defaultKeys = ["beach_friends_meet", "cafe_order", "market_buy", "city_meet", "history_cultures", "fantasy_quest", "scene"]
        for (idx, block) in blocks.enumerated() {
            let lines = block.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !lines.isEmpty else { continue }
            var textLines: [String] = []
            var imageKey = defaultKeys[min(idx, defaultKeys.count - 1)]
            var imagePrompt: String?
            var pastNumber = false
            var promptLines: [String] = []
            var collectingPrompt = false
            for line in lines {
                if line == "1" || line == "2" || line == "3" || line == "4" { pastNumber = true; continue }
                if line.hasPrefix("IMAGE_PROMPT_") { collectingPrompt = true; continue }
                if collectingPrompt {
                    if !line.isEmpty { promptLines.append(line) }
                    continue
                }
                if pastNumber && !line.isEmpty {
                    if line.contains("_") && line.count < 35 && !line.contains(".") {
                        imageKey = line.lowercased().replacingOccurrences(of: " ", with: "_").filter { $0.isLetter || $0.isNumber || $0 == "_" }
                        if imageKey.isEmpty { imageKey = "scene" }
                    } else {
                        textLines.append(line)
                    }
                }
            }
            if !promptLines.isEmpty {
                imagePrompt = promptLines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
                if imagePrompt!.count > 200 { imagePrompt = String(imagePrompt!.prefix(200)) }
            }
            let text = textLines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty {
                segments.append(StorySegment(text: text, imageKey: imageKey.isEmpty ? "scene" : imageKey, imagePrompt: imagePrompt))
            }
        }
        return segments.count >= 3 ? segments : nil
    }
    
    // MARK: - Curated fallbacks (coherent, immersive)
    
    private static func curatedSegments(category: StoryCategory, targetWords: [String], characterName: String) -> [StorySegment] {
        let words = Array(targetWords.shuffled().prefix(6))
        let w = { words.indices.contains($0) ? words[$0] : (words.first ?? "—") }
        switch category {
        case .travel:
            return [
                StorySegment(text: "\(characterName) llegó a la playa con sus amigos. Hacía buen tiempo y el mar estaba tranquilo.", imageKey: "beach_friends_meet"),
                StorySegment(text: "Los amigos dijeron: «¡Hola \(characterName)! ¿Qué tal?» \(characterName) respondió: «Muy bien, gracias.»", imageKey: "beach_friends_talk"),
                StorySegment(text: "Compraron algo de comer y bebida. \(characterName) dijo: «Por favor, quiero agua.»", imageKey: "beach_food_drink"),
                StorySegment(text: "Al final del día, \(characterName) y sus amigos estaban contentos. «¡Hasta luego!», dijeron.", imageKey: "beach_sunset")
            ]
        case .dailyLife:
            return [
                StorySegment(text: "Por la mañana \(characterName) se levantó y fue al café. Quería café y algo de desayuno.", imageKey: "cafe_morning"),
                StorySegment(text: "Le dijo al camarero: «Buenos días. Por favor, un café y \(w(0)).» El camarero sonrió.", imageKey: "cafe_order"),
                StorySegment(text: "Después \(characterName) fue al mercado. Compró \(w(1)) y \(w(2)) para la familia.", imageKey: "market_buy"),
                StorySegment(text: "Por la noche, en casa, \(characterName) estaba cansado pero feliz. «Mañana más», dijo.", imageKey: "home_evening")
            ]
        case .history:
            return [
                StorySegment(text: "Hace mucho tiempo, la gente de España y de América empezó a compartir palabras e ideas.", imageKey: "history_cultures_meet"),
                StorySegment(text: "Palabras como «\(w(0))» y «\(w(1))» viajaron de un lugar a otro. Así creció el idioma.", imageKey: "history_words_travel"),
                StorySegment(text: "Hoy en día, el español y el inglés tienen historias conectadas. Es parte de nuestra historia.", imageKey: "history_books"),
                StorySegment(text: "Aprender un idioma es como abrir una puerta al pasado y al futuro. \(characterName) lo sabe.", imageKey: "history_door")
            ]
        case .fantasy:
            return [
                StorySegment(text: "En un reino lejano vivía \(characterName). Cada día buscaba \(w(0)) y \(w(1)).", imageKey: "fantasy_castle"),
                StorySegment(text: "Un día conoció a un personaje mágico que dijo: «\(w(2)) es la clave.» \(characterName) no lo olvidó.", imageKey: "fantasy_magic"),
                StorySegment(text: "Con valor y \(w(3)), \(characterName) encontró lo que buscaba. El reino celebró.", imageKey: "fantasy_quest"),
                StorySegment(text: "Y así \(characterName) aprendió que las mejores historias tienen amigos, esfuerzo y un poco de magia.", imageKey: "fantasy_end")
            ]
        case .popCulture:
            return [
                StorySegment(text: "En la ciudad, \(characterName) y sus amigos hablaban de música y películas. «¡Me encanta \(w(0))!»", imageKey: "city_friends"),
                StorySegment(text: "Fueron a un lugar muy \(w(1)). Todo el mundo decía «\(w(2))» y «\(w(3))».", imageKey: "city_spot"),
                StorySegment(text: "\(characterName) conoció a alguien nuevo. «¿De dónde eres?» «Soy de aquí. ¿Y tú?»", imageKey: "city_meet"),
                StorySegment(text: "Al final fue un día genial. «Hasta la próxima», dijo \(characterName). La ciudad nunca duerme.", imageKey: "city_night")
            ]
        }
    }
}
