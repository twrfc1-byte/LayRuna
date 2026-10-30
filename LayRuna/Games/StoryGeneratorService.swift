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
        let interests = Array(memory.interests.prefix(3))
        let targetLang = localeName(for: targetLanguageCode)
        
        if let segments = await generateViaAI(
            category: category,
            targetWords: targetWords,
            targetLanguageCode: String(targetLanguageCode.prefix(2)),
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
    
    /// Story text + image prompts from the `ai-tutor` edge function (`story`; prompt in brain/assist.ts).
    private static func generateViaAI(
        category: StoryCategory,
        targetWords: [String],
        targetLanguageCode: String,
        targetLang: String,
        baseLang: String,
        characterName: String,
        interests: [String]
    ) async -> [StorySegment]? {
        do {
            let generated = try await AssistService.shared.story(
                category: category.rawValue,
                targetLang: targetLanguageCode,
                targetLanguageName: targetLang,
                baseLanguageName: baseLang,
                targetWords: Array(targetWords.prefix(8)),
                characterName: characterName,
                interests: interests
            )
            let defaultKeys = ["beach_friends_meet", "cafe_order", "market_buy", "city_meet", "history_cultures", "fantasy_quest", "scene"]
            let segments = generated.enumerated().compactMap { idx, segment -> StorySegment? in
                let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                let prompt = segment.imagePrompt?.trimmingCharacters(in: .whitespacesAndNewlines)
                return StorySegment(
                    text: text,
                    imageKey: defaultKeys[min(idx, defaultKeys.count - 1)],
                    imagePrompt: (prompt?.isEmpty ?? true) ? nil : String(prompt!.prefix(200))
                )
            }
            return segments.count >= 3 ? segments : nil
        } catch {
            print("⚠️ StoryGeneratorService: AI failed \(error), using curated.")
            return nil
        }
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
