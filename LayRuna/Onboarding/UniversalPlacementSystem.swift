// UNIVERSAL PLACEMENT QUIZ SYSTEM
// Works for ALL language pairs (base language ↔ target language).
//
// APPROACH:
// 1. Store questions in ONE master format (canonical template keys for dictionary lookup)
// 2. At runtime: translate to TARGET language (prompt/audio/passage) and BASE language (instructions/options/questions)
// 3. No hardcoding - fully localized for base and target language.

import Foundation

// MARK: - Difficulty (for adaptive placement: easy → medium → hard)

enum PlacementDifficulty: Int, Comparable {
    case easy = 0
    case medium = 1
    case hard = 2
    static func < (lhs: PlacementDifficulty, rhs: PlacementDifficulty) -> Bool { lhs.rawValue < rhs.rawValue }
}

// MARK: - Master Question Bank (Base / Target Agnostic)

/// Staircase placement: tests full range L1→L5. 4 per level = 20 total. Questions get progressively harder; L1 is recognition-only (max placement L2); L4/L5 include "Say the following:" production tasks.
enum StaircaseLevel: Int, CaseIterable {
    case level1 = 1  // 4 questions — recognition only (listen, translate single words)
    case level2 = 2  // 4 questions — simple grammar, vocab, short reading
    case level3 = 3  // 4 questions — listening/vocab + "Say the following" short phrase + grammar
    case level4 = 4  // 4 questions — grammar (tense), listening, reading inference, "Say the following" sentence
    case level5 = 5  // 4 questions — reading detail, grammar, listening, "Say the following" longer phrase
}

struct MasterPlacementQuestion {
    let id: String
    let type: QuestionType
    let instructionKey: String
    let difficulty: PlacementDifficulty
    /// For staircase assessment: which tier (2–5). Nil = not used in staircase.
    let staircaseLevel: Int?
    
    /// Canonical template (dictionary key). Rendered in TARGET language for prompt/audio/passage.
    let templateContent: String
    /// Canonical template options. Rendered in BASE language (or target for grammar).
    let templateOptions: [String]
    let correctOptionIndex: Int
    /// Canonical template. Rendered in TARGET language for passage, BASE for question.
    let templatePassage: String?
    let templateQuestion: String?
}

// MARK: - Universal Question Generator

actor UniversalAssessmentQuestionGenerator {
    
    /// Master question bank — leveled for placement. L1 = recognition only (perfect → L2 max). L3+ include "Say the following:" production. No repetition; each level tests appropriately.
    private static let masterQuestions: [MasterPlacementQuestion] = [
        
        // MARK: - L1 (4) — Recognition only. Listening + single-word translation. Perfect score here → place L2.
        MasterPlacementQuestion(
            id: "q1",
            type: .listening,
            instructionKey: "assessment.instruction_listen",
            difficulty: .easy,
            staircaseLevel: 1,
            templateContent: "Good morning! How are you?",
            templateOptions: [
                "Good morning! How are you?",
                "Good night! Where are you?",
                "Good afternoon! Who are you?",
                "Hello! What are you doing?"
            ],
            correctOptionIndex: 0,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q2",
            type: .vocabulary,
            instructionKey: "assessment.instruction_translate",
            difficulty: .easy,
            staircaseLevel: 1,
            templateContent: "The beach",
            templateOptions: [
                "The mountain",
                "The beach",
                "The city",
                "The forest"
            ],
            correctOptionIndex: 1,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q3",
            type: .listening,
            instructionKey: "assessment.instruction_listen",
            difficulty: .easy,
            staircaseLevel: 1,
            templateContent: "Good afternoon! Who are you?",
            templateOptions: [
                "Good morning! How are you?",
                "Good night! Where are you?",
                "Good afternoon! Who are you?",
                "Hello! What are you doing?"
            ],
            correctOptionIndex: 2,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q4",
            type: .vocabulary,
            instructionKey: "assessment.instruction_translate",
            difficulty: .easy,
            staircaseLevel: 1,
            templateContent: "The city",
            templateOptions: [
                "The mountain",
                "The beach",
                "The city",
                "The forest"
            ],
            correctOptionIndex: 2,
            templatePassage: nil,
            templateQuestion: nil
        ),
        
        // MARK: - L2 (4) — Simple grammar, high-frequency vocab, one short reading.
        MasterPlacementQuestion(
            id: "q5",
            type: .grammar,
            instructionKey: "assessment.instruction_complete",
            difficulty: .medium,
            staircaseLevel: 2,
            templateContent: "I _____ a student.",
            templateOptions: ["is", "am", "are", "be"],
            correctOptionIndex: 1,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q6",
            type: .grammar,
            instructionKey: "assessment.instruction_complete",
            difficulty: .medium,
            staircaseLevel: 2,
            templateContent: "You _____ my friend.",
            templateOptions: ["is", "am", "are", "be"],
            correctOptionIndex: 2,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q7",
            type: .vocabulary,
            instructionKey: "assessment.instruction_translate",
            difficulty: .medium,
            staircaseLevel: 2,
            templateContent: "I'm hungry",
            templateOptions: [
                "I'm tired",
                "I'm thirsty",
                "I'm hungry",
                "I'm cold"
            ],
            correctOptionIndex: 2,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q8",
            type: .reading,
            instructionKey: "assessment.instruction_read",
            difficulty: .medium,
            staircaseLevel: 2,
            templateContent: "",
            templateOptions: [
                "Meat and fish",
                "Fruits and vegetables",
                "Bread and milk",
                "Candy and soda"
            ],
            correctOptionIndex: 1,
            templatePassage: "Maria goes to the supermarket every day. She buys fruits and vegetables for her family.",
            templateQuestion: "What does Maria buy?"
        ),
        
        // MARK: - L3 (4) — Listening (full question), vocab, "Say the following:" short phrase, grammar.
        MasterPlacementQuestion(
            id: "q9",
            type: .listening,
            instructionKey: "assessment.instruction_listen",
            difficulty: .medium,
            staircaseLevel: 3,
            templateContent: "Where is the bathroom?",
            templateOptions: [
                "Where is the restaurant?",
                "Where is the bathroom?",
                "Where is the hotel?",
                "Where is the bank?"
            ],
            correctOptionIndex: 1,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q10",
            type: .vocabulary,
            instructionKey: "assessment.instruction_translate",
            difficulty: .medium,
            staircaseLevel: 3,
            templateContent: "I'm tired",
            templateOptions: [
                "I'm tired",
                "I'm thirsty",
                "I'm hungry",
                "I'm cold"
            ],
            correctOptionIndex: 0,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q11",
            type: .speaking,
            instructionKey: "assessment.instruction_say_following",
            difficulty: .medium,
            staircaseLevel: 3,
            templateContent: "Where is the bathroom?",
            templateOptions: [],
            correctOptionIndex: 0,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q12",
            type: .grammar,
            instructionKey: "assessment.instruction_complete",
            difficulty: .medium,
            staircaseLevel: 3,
            templateContent: "She _____ a doctor.",
            templateOptions: ["is", "am", "are", "be"],
            correctOptionIndex: 0,
            templatePassage: nil,
            templateQuestion: nil
        ),
        
        // MARK: - L4 (4) — Grammar (tense), listening, reading inference, "Say the following:" full sentence.
        MasterPlacementQuestion(
            id: "q13",
            type: .grammar,
            instructionKey: "assessment.instruction_complete",
            difficulty: .hard,
            staircaseLevel: 4,
            templateContent: "They _____ to school.",
            templateOptions: ["goes", "going", "go", "went"],
            correctOptionIndex: 2,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q14",
            type: .listening,
            instructionKey: "assessment.instruction_listen",
            difficulty: .hard,
            staircaseLevel: 4,
            templateContent: "Where is the train station?",
            templateOptions: [
                "Where is the restaurant?",
                "Where is the train station?",
                "Where is the hotel?",
                "Where is the airport?"
            ],
            correctOptionIndex: 1,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q15",
            type: .reading,
            instructionKey: "assessment.instruction_read",
            difficulty: .hard,
            staircaseLevel: 4,
            templateContent: "",
            templateOptions: [
                "Saturdays",
                "Sundays",
                "Mondays",
                "Never"
            ],
            correctOptionIndex: 1,
            templatePassage: "The restaurant opens at eight in the morning and closes at ten at night. On Sundays it is closed.",
            templateQuestion: "When is the restaurant closed?"
        ),
        MasterPlacementQuestion(
            id: "q16",
            type: .speaking,
            instructionKey: "assessment.instruction_say_following",
            difficulty: .hard,
            staircaseLevel: 4,
            templateContent: "I would like a table for two people, please.",
            templateOptions: [],
            correctOptionIndex: 0,
            templatePassage: nil,
            templateQuestion: nil
        ),
        
        // MARK: - L5 (4) — Reading (detail), grammar, listening, "Say the following:" longer phrase.
        MasterPlacementQuestion(
            id: "q17",
            type: .reading,
            instructionKey: "assessment.instruction_read",
            difficulty: .hard,
            staircaseLevel: 5,
            templateContent: "",
            templateOptions: [
                "8 in the morning",
                "10 at night",
                "10 in the morning",
                "8 at night"
            ],
            correctOptionIndex: 1,
            templatePassage: "The restaurant opens at eight in the morning and closes at ten at night. On Sundays it is closed.",
            templateQuestion: "What time does the restaurant close?"
        ),
        MasterPlacementQuestion(
            id: "q18",
            type: .grammar,
            instructionKey: "assessment.instruction_complete",
            difficulty: .hard,
            staircaseLevel: 5,
            templateContent: "We _____ home.",
            templateOptions: ["go", "goes", "going", "went"],
            correctOptionIndex: 0,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q19",
            type: .listening,
            instructionKey: "assessment.instruction_listen",
            difficulty: .hard,
            staircaseLevel: 5,
            templateContent: "Where is the airport?",
            templateOptions: [
                "Where is the restaurant?",
                "Where is the train station?",
                "Where is the hotel?",
                "Where is the airport?"
            ],
            correctOptionIndex: 3,
            templatePassage: nil,
            templateQuestion: nil
        ),
        MasterPlacementQuestion(
            id: "q20",
            type: .speaking,
            instructionKey: "assessment.instruction_say_following",
            difficulty: .hard,
            staircaseLevel: 5,
            templateContent: "Could you tell me where the nearest train station is?",
            templateOptions: [],
            correctOptionIndex: 0,
            templatePassage: nil,
            templateQuestion: nil
        ),
    ]
    
    // MARK: - Universal Question Generation
    
    /// Generate questions for ANY language pair!
    /// Works for German→Japanese, Korean→French, Italian→Catalan, ANYTHING!
    static func generateQuestions(
        baseLanguageCode: String,
        targetLanguageCode: String
    ) async -> [AssessmentQuestion] {
        
        let baseLang = String(baseLanguageCode.prefix(2)).lowercased()
        let targetLang = String(targetLanguageCode.prefix(2)).lowercased()
        
        print("🌍 Placement: base language \(baseLang), target language \(targetLang)")
        
        // Generate in difficulty order: easy first, then medium, then hard (adaptive placement)
        let sortedMasters = masterQuestions.sorted { $0.difficulty < $1.difficulty }
        var questions: [AssessmentQuestion] = []
        
        for master in sortedMasters {
            let question = await generateQuestion(
                from: master,
                baseLang: baseLang,
                targetLang: targetLang
            )
            questions.append(question)
        }
        
        print("✅ Generated \(questions.count) universal questions (easy → medium → hard)")
        return questions
    }
    
    /// Returns a pool of questions grouped by difficulty for adaptive assessment.
    /// More questions in each tier = harder assessment and better level discrimination.
    static func generateQuestionPool(
        baseLanguageCode: String,
        targetLanguageCode: String
    ) async -> (easy: [AssessmentQuestion], medium: [AssessmentQuestion], hard: [AssessmentQuestion]) {
        let baseLang = String(baseLanguageCode.prefix(2)).lowercased()
        let targetLang = String(targetLanguageCode.prefix(2)).lowercased()
        
        var easy: [AssessmentQuestion] = []
        var medium: [AssessmentQuestion] = []
        var hard: [AssessmentQuestion] = []
        
        for master in masterQuestions {
            let q = await generateQuestion(from: master, baseLang: baseLang, targetLang: targetLang)
            switch master.difficulty {
            case .easy: easy.append(q)
            case .medium: medium.append(q)
            case .hard: hard.append(q)
            }
        }
        
        print("✅ Adaptive pool: \(easy.count) easy, \(medium.count) medium, \(hard.count) hard")
        return (easy, medium, hard)
    }
    
    /// Staircase assessment: full range L1→L5. 4 + 4 + 4 + 4 + 4 = 20 questions.
    static func generateStaircaseQuestions(
        baseLanguageCode: String,
        targetLanguageCode: String
    ) async -> [AssessmentQuestion] {
        let baseLang = String(baseLanguageCode.prefix(2)).lowercased()
        let targetLang = String(targetLanguageCode.prefix(2)).lowercased()
        
        let withLevel = masterQuestions.compactMap { m -> (MasterPlacementQuestion, Int)? in
            guard let l = m.staircaseLevel else { return nil }
            return (m, l)
        }
        let byLevel = Dictionary(grouping: withLevel, by: { $0.1 })
        let l1 = (byLevel[1] ?? []).map(\.0).shuffled().prefix(4)
        let l2 = (byLevel[2] ?? []).map(\.0).shuffled().prefix(4)
        let l3 = (byLevel[3] ?? []).map(\.0).shuffled().prefix(4)
        let l4 = (byLevel[4] ?? []).map(\.0).shuffled().prefix(4)
        let l5 = (byLevel[5] ?? []).map(\.0).shuffled().prefix(4)
        
        var ordered: [MasterPlacementQuestion] = []
        ordered.append(contentsOf: l1)
        ordered.append(contentsOf: l2)
        ordered.append(contentsOf: l3)
        ordered.append(contentsOf: l4)
        ordered.append(contentsOf: l5)
        
        var questions: [AssessmentQuestion] = []
        for master in ordered {
            let q = await generateQuestion(from: master, baseLang: baseLang, targetLang: targetLang)
            questions.append(q)
        }
        print("✅ Staircase: 20 questions (4 L1 + 4 L2 + 4 L3 + 4 L4 + 4 L5) — full range to level 5")
        return questions
    }
    
    // MARK: - Individual Question Generation
    
    private static func generateQuestion(
        from master: MasterPlacementQuestion,
        baseLang: String,
        targetLang: String
    ) async -> AssessmentQuestion {
        
        // Instruction: always in base language (via LocalizationService)
        let instruction = await LocalizationService.shared.localizedWithFallback(master.instructionKey)
        
        // Content (prompt/audio): target language (the language being learned)
        let translatedContent = translate(master.templateContent, to: targetLang)
        
        // Options: base language for listening/vocabulary/reading (user chooses in their language)
        // Target language for grammar (fill-in blank with target-language word)
        let optionLanguage: String
        if master.type == .grammar {
            optionLanguage = targetLang
        } else {
            optionLanguage = baseLang
        }
        
        let translatedOptions = translateAll(master.templateOptions, to: optionLanguage)
        
        // Passage in target language; comprehension question in base language
        let translatedPassage = master.templatePassage != nil
            ? translate(master.templatePassage!, to: targetLang)
            : nil
        let translatedQuestion = master.templateQuestion != nil
            ? translate(master.templateQuestion!, to: baseLang)
            : nil
        
        // Build answer options
        let options = translatedOptions.enumerated().map { index, text in
            AnswerOption(
                id: String(UnicodeScalar(97 + index)!), // a, b, c, d
                text: text
            )
        }
        
        // For listening: ensure correct option matches the audio (template content). Fix index if mismatched.
        var effectiveCorrectIndex = master.correctOptionIndex
        if master.type == .listening, !master.templateOptions.isEmpty {
            let audioContent = master.templateContent
            if master.correctOptionIndex < master.templateOptions.count,
               master.templateOptions[master.correctOptionIndex] != audioContent,
               let matchIndex = master.templateOptions.firstIndex(where: { $0 == audioContent }) {
                effectiveCorrectIndex = matchIndex
                print("⚠️ Placement: listening question \(master.id) correctOptionIndex fixed to \(matchIndex) so audio matches correct answer")
            }
        }
        let correctAnswer = String(UnicodeScalar(97 + effectiveCorrectIndex)!)
        
        // Create question based on type
        switch master.type {
        case .listening:
            return AssessmentQuestion(
                id: master.id,
                type: .listening,
                instruction: instruction,
                audioText: translatedContent,
                options: options,
                correctAnswer: correctAnswer,
                difficulty: master.difficulty
            )
            
        case .vocabulary, .grammar:
            return AssessmentQuestion(
                id: master.id,
                type: master.type,
                instruction: instruction,
                prompt: translatedContent,
                options: options,
                correctAnswer: correctAnswer,
                difficulty: master.difficulty
            )
            
        case .reading:
            return AssessmentQuestion(
                id: master.id,
                type: .reading,
                instruction: instruction,
                passage: translatedPassage,
                question: translatedQuestion,
                options: options,
                correctAnswer: correctAnswer,
                difficulty: master.difficulty
            )
            
        case .speaking:
            let translation = translate(master.templateContent, to: baseLang)  // hint in base language
            return AssessmentQuestion(
                id: master.id,
                type: .speaking,
                instruction: instruction,
                prompt: translatedContent,
                translation: translation,
                difficulty: master.difficulty
            )
        }
    }
    
    // MARK: - Translation (Template → Base / Target)
    
    /// Translate canonical template key to the given language (base or target).
    private static func translate(_ text: String, to languageCode: String) -> String {
        if let translated = translationDictionary[text]?[languageCode] {
            return translated
        }
        print("⚠️ No translation for template '\(text)' in \(languageCode), using canonical form")
        return text
    }
    
    /// Translate array of strings
    private static func translateAll(_ texts: [String], to languageCode: String) -> [String] {
        var translated: [String] = []
        for text in texts {
            translated.append(translate(text, to: languageCode))
        }
        return translated
    }
    
    // MARK: - Translation Dictionary (Canonical Key → Base/Target)
    
    /// Canonical keys to base/target language. Covers multiple languages (es, fr, de, it, pt, ca, ja, ko, zh, en).
    /// Covers: es, ca, fr, de, it, pt, ja, ko, zh
    private static let translationDictionary: [String: [String: String]] = [
        // Greetings
        "Good morning! How are you?": [
            "es": "¡Buenos días! ¿Cómo estás?",
            "ca": "Bon dia! Com estàs?",
            "fr": "Bonjour! Comment allez-vous?",
            "de": "Guten Morgen! Wie geht es dir?",
            "it": "Buongiorno! Come stai?",
            "pt": "Bom dia! Como você está?",
            "ja": "おはようございます！お元気ですか？",
            "ko": "좋은 아침입니다! 어떻게 지내세요?",
            "zh": "早上好！你好吗？"
        ],
        "Good night! Where are you?": [
            "es": "¡Buenas noches! ¿Dónde estás?",
            "ca": "Bona nit! On ets?",
            "fr": "Bonne nuit! Où êtes-vous?",
            "de": "Gute Nacht! Wo bist du?",
            "it": "Buona notte! Dove sei?",
            "pt": "Boa noite! Onde você está?",
            "ja": "こんばんは！どこにいますか？",
            "ko": "안녕하세요! 어디에 있어요?",
            "zh": "晚安！你在哪里？"
        ],
        "Good afternoon! Who are you?": [
            "es": "¡Buenas tardes! ¿Quién eres?",
            "ca": "Bona tarda! Qui ets?",
            "fr": "Bon après-midi! Qui êtes-vous?",
            "de": "Guten Tag! Wer bist du?",
            "it": "Buon pomeriggio! Chi sei?",
            "pt": "Boa tarde! Quem é você?",
            "ja": "こんにちは！あなたは誰ですか？",
            "ko": "안녕하세요! 누구세요?",
            "zh": "下午好！你是谁？"
        ],
        "Hello! What are you doing?": [
            "es": "¡Hola! ¿Qué haces?",
            "ca": "Hola! Què fas?",
            "fr": "Salut! Que faites-vous?",
            "de": "Hallo! Was machst du?",
            "it": "Ciao! Cosa stai facendo?",
            "pt": "Olá! O que você está fazendo?",
            "ja": "こんにちは！何をしていますか？",
            "ko": "안녕하세요! 무엇을 하고 있어요?",
            "zh": "你好！你在做什么？"
        ],
        
        // Places
        "The beach": [
            "es": "La playa",
            "ca": "La platja",
            "fr": "La plage",
            "de": "Der Strand",
            "it": "La spiaggia",
            "pt": "A praia",
            "ja": "ビーチ",
            "ko": "해변",
            "zh": "海滩"
        ],
        "The mountain": [
            "es": "La montaña",
            "ca": "La muntanya",
            "fr": "La montagne",
            "de": "Der Berg",
            "it": "La montagna",
            "pt": "A montanha",
            "ja": "山",
            "ko": "산",
            "zh": "山"
        ],
        "The city": [
            "es": "La ciudad",
            "ca": "La ciutat",
            "fr": "La ville",
            "de": "Die Stadt",
            "it": "La città",
            "pt": "A cidade",
            "ja": "都市",
            "ko": "도시",
            "zh": "城市"
        ],
        "The forest": [
            "es": "El bosque",
            "ca": "El bosc",
            "fr": "La forêt",
            "de": "Der Wald",
            "it": "La foresta",
            "pt": "A floresta",
            "ja": "森",
            "ko": "숲",
            "zh": "森林"
        ],
        
        // Grammar
        "I _____ a student.": [
            "es": "Yo _____ estudiante.",
            "ca": "Jo _____ estudiant.",
            "fr": "Je _____ étudiant.",
            "de": "Ich _____ Student.",
            "it": "Io _____ studente.",
            "pt": "Eu _____ estudante.",
            "ja": "私は学生_____。",
            "ko": "나는 학생_____.",
            "zh": "我_____学生。"
        ],
        "is": [
            "es": "es",
            "ca": "és",
            "fr": "est",
            "de": "ist",
            "it": "è",
            "pt": "é",
            "ja": "です",
            "ko": "이에요",
            "zh": "是"
        ],
        "am": [
            "es": "soy",
            "ca": "sóc",
            "fr": "suis",
            "de": "bin",
            "it": "sono",
            "pt": "sou",
            "ja": "です",
            "ko": "이에요",
            "zh": "是"
        ],
        "are": [
            "es": "eres/están",
            "ca": "ets/són",
            "fr": "êtes/sont",
            "de": "bist/sind",
            "it": "sei/sono",
            "pt": "é/são",
            "ja": "です",
            "ko": "이에요",
            "zh": "是"
        ],
        "be": [
            "es": "ser/estar",
            "ca": "ser/estar",
            "fr": "être",
            "de": "sein",
            "it": "essere",
            "pt": "ser/estar",
            "ja": "である",
            "ko": "이다",
            "zh": "是"
        ],
        "You _____ my friend.": [
            "es": "Tú _____ mi amigo.",
            "ca": "Tu _____ el meu amic.",
            "fr": "Tu _____ mon ami.",
            "de": "Du _____ mein Freund.",
            "it": "Tu _____ mio amico.",
            "pt": "Você _____ meu amigo.",
            "ja": "あなたは私の友達_____。",
            "ko": "너는 내 친구_____.",
            "zh": "你是我的朋友_____。"
        ],
        "She _____ a doctor.": [
            "es": "Ella _____ doctora.",
            "ca": "Ella _____ metge.",
            "fr": "Elle _____ médecin.",
            "de": "Sie _____ Ärztin.",
            "it": "Lei _____ dottoressa.",
            "pt": "Ela _____ médica.",
            "ja": "彼女は医者_____。",
            "ko": "그녀는 의사_____.",
            "zh": "她是医生_____。"
        ],
        "We _____ home.": [
            "es": "Nosotros _____ a casa.",
            "ca": "Nosaltres _____ a casa.",
            "fr": "Nous _____ à la maison.",
            "de": "Wir _____ nach Hause.",
            "it": "Noi _____ a casa.",
            "pt": "Nós _____ para casa.",
            "ja": "私たちは家に_____。",
            "ko": "우리는 집에_____.",
            "zh": "我们_____家。"
        ],
        
        // Feelings
        "I'm hungry": [
            "es": "Tengo hambre",
            "ca": "Tinc gana",
            "fr": "J'ai faim",
            "de": "Ich habe Hunger",
            "it": "Ho fame",
            "pt": "Estou com fome",
            "ja": "お腹が空いています",
            "ko": "배고파요",
            "zh": "我饿了"
        ],
        "I'm tired": [
            "es": "Estoy cansado",
            "ca": "Estic cansat",
            "fr": "Je suis fatigué",
            "de": "Ich bin müde",
            "it": "Sono stanco",
            "pt": "Estou cansado",
            "ja": "疲れています",
            "ko": "피곤해요",
            "zh": "我累了"
        ],
        "I'm thirsty": [
            "es": "Tengo sed",
            "ca": "Tinc set",
            "fr": "J'ai soif",
            "de": "Ich habe Durst",
            "it": "Ho sete",
            "pt": "Estou com sede",
            "ja": "喉が渇いています",
            "ko": "목말라요",
            "zh": "我渴了"
        ],
        "I'm cold": [
            "es": "Tengo frío",
            "ca": "Tinc fred",
            "fr": "J'ai froid",
            "de": "Mir ist kalt",
            "it": "Ho freddo",
            "pt": "Estou com frio",
            "ja": "寒いです",
            "ko": "추워요",
            "zh": "我冷"
        ],
        
        // Questions
        "Where is the bathroom?": [
            "es": "¿Dónde está el baño?",
            "ca": "On és el bany?",
            "fr": "Où sont les toilettes?",
            "de": "Wo ist die Toilette?",
            "it": "Dov'è il bagno?",
            "pt": "Onde fica o banheiro?",
            "ja": "トイレはどこですか？",
            "ko": "화장실이 어디에 있어요?",
            "zh": "厕所在哪里？"
        ],
        "Where is the restaurant?": [
            "es": "¿Dónde está el restaurante?",
            "ca": "On és el restaurant?",
            "fr": "Où est le restaurant?",
            "de": "Wo ist das Restaurant?",
            "it": "Dov'è il ristorante?",
            "pt": "Onde fica o restaurante?",
            "ja": "レストランはどこですか？",
            "ko": "식당이 어디에 있어요?",
            "zh": "餐厅在哪里？"
        ],
        "Where is the hotel?": [
            "es": "¿Dónde está el hotel?",
            "ca": "On és l'hotel?",
            "fr": "Où est l'hôtel?",
            "de": "Wo ist das Hotel?",
            "it": "Dov'è l'hotel?",
            "pt": "Onde fica o hotel?",
            "ja": "ホテルはどこですか？",
            "ko": "호텔이 어디에 있어요?",
            "zh": "酒店在哪里？"
        ],
        "Where is the bank?": [
            "es": "¿Dónde está el banco?",
            "ca": "On és el banc?",
            "fr": "Où est la banque?",
            "de": "Wo ist die Bank?",
            "it": "Dov'è la banca?",
            "pt": "Onde fica o banco?",
            "ja": "銀行はどこですか？",
            "ko": "은행이 어디에 있어요?",
            "zh": "银行在哪里？"
        ],
        "Where is the train station?": [
            "es": "¿Dónde está la estación de tren?",
            "ca": "On és l'estació de tren?",
            "fr": "Où est la gare?",
            "de": "Wo ist der Bahnhof?",
            "it": "Dov'è la stazione?",
            "pt": "Onde fica a estação de trem?",
            "ja": "駅はどこですか？",
            "ko": "기차역이 어디에 있어요?",
            "zh": "火车站在哪里？"
        ],
        "Where is the airport?": [
            "es": "¿Dónde está el aeropuerto?",
            "ca": "On és l'aeroport?",
            "fr": "Où est l'aéroport?",
            "de": "Wo ist der Flughafen?",
            "it": "Dov'è l'aeroporto?",
            "pt": "Onde fica o aeroporto?",
            "ja": "空港はどこですか？",
            "ko": "공항이 어디에 있어요?",
            "zh": "机场在哪里？"
        ],
        
        // More phrases...
        "They _____ to school.": [
            "es": "Ellos _____ a la escuela.",
            "ca": "Ells _____ a l'escola.",
            "fr": "Ils _____ à l'école.",
            "de": "Sie _____ zur Schule.",
            "it": "Loro _____ a scuola.",
            "pt": "Eles _____ para a escola.",
            "ja": "彼らは学校に_____。",
            "ko": "그들은 학교에_____.",
            "zh": "他们_____学校。"
        ],
        "goes": [
            "es": "va",
            "ca": "va",
            "fr": "va",
            "de": "geht",
            "it": "va",
            "pt": "vai",
            "ja": "行きます",
            "ko": "갑니다",
            "zh": "去"
        ],
        "going": [
            "es": "yendo",
            "ca": "anant",
            "fr": "allant",
            "de": "gehend",
            "it": "andando",
            "pt": "indo",
            "ja": "行っている",
            "ko": "가는",
            "zh": "去"
        ],
        "go": [
            "es": "van",
            "ca": "van",
            "fr": "vont",
            "de": "gehen",
            "it": "vanno",
            "pt": "vão",
            "ja": "行く",
            "ko": "가다",
            "zh": "去"
        ],
        "went": [
            "es": "fueron",
            "ca": "van anar",
            "fr": "sont allés",
            "de": "gingen",
            "it": "sono andati",
            "pt": "foram",
            "ja": "行った",
            "ko": "갔다",
            "zh": "去了"
        ],
        
        // Reading passages
        "Maria goes to the supermarket every day. She buys fruits and vegetables for her family.": [
            "es": "María va al supermercado todos los días. Ella compra frutas y verduras para su familia.",
            "ca": "La Maria va al supermercat cada dia. Compra fruites i verdures per a la seva família.",
            "fr": "Maria va au supermarché tous les jours. Elle achète des fruits et des légumes pour sa famille.",
            "de": "Maria geht jeden Tag zum Supermarkt. Sie kauft Obst und Gemüse für ihre Familie.",
            "it": "Maria va al supermercato ogni giorno. Compra frutta e verdura per la sua famiglia.",
            "pt": "Maria vai ao supermercado todos os dias. Ela compra frutas e vegetais para sua família.",
            "ja": "マリアは毎日スーパーマーケットに行きます。彼女は家族のために果物と野菜を買います。",
            "ko": "마리아는 매일 슈퍼마켓에 갑니다. 그녀는 가족을 위해 과일과 야채를 삽니다.",
            "zh": "玛丽亚每天去超市。她为家人买水果和蔬菜。"
        ],
        "What does Maria buy?": [
            "es": "¿Qué compra María?",
            "ca": "Què compra la Maria?",
            "fr": "Qu'achète Maria?",
            "de": "Was kauft Maria?",
            "it": "Cosa compra Maria?",
            "pt": "O que Maria compra?",
            "ja": "マリアは何を買いますか？",
            "ko": "마리아는 무엇을 사나요?",
            "zh": "玛丽亚买什么？"
        ],
        "Meat and fish": [
            "es": "Carne y pescado",
            "ca": "Carn i peix",
            "fr": "Viande et poisson",
            "de": "Fleisch und Fisch",
            "it": "Carne e pesce",
            "pt": "Carne e peixe",
            "ja": "肉と魚",
            "ko": "고기와 생선",
            "zh": "肉和鱼"
        ],
        "Fruits and vegetables": [
            "es": "Frutas y verduras",
            "ca": "Fruites i verdures",
            "fr": "Fruits et légumes",
            "de": "Obst und Gemüse",
            "it": "Frutta e verdura",
            "pt": "Frutas e vegetais",
            "ja": "果物と野菜",
            "ko": "과일과 야채",
            "zh": "水果和蔬菜"
        ],
        "Bread and milk": [
            "es": "Pan y leche",
            "ca": "Pa i llet",
            "fr": "Pain et lait",
            "de": "Brot und Milch",
            "it": "Pane e latte",
            "pt": "Pão e leite",
            "ja": "パンと牛乳",
            "ko": "빵과 우유",
            "zh": "面包和牛奶"
        ],
        "Candy and soda": [
            "es": "Dulces y refrescos",
            "ca": "Llaminadures i refrescos",
            "fr": "Bonbons et soda",
            "de": "Süßigkeiten und Limonade",
            "it": "Caramelle e bibite",
            "pt": "Doces e refrigerante",
            "ja": "お菓子とソーダ",
            "ko": "사탕과 탄산음료",
            "zh": "糖果和汽水"
        ],
        
        // Days
        "Saturdays": [
            "es": "Los sábados",
            "ca": "Els dissabtes",
            "fr": "Les samedis",
            "de": "Samstags",
            "it": "I sabati",
            "pt": "Aos sábados",
            "ja": "土曜日",
            "ko": "토요일",
            "zh": "星期六"
        ],
        "Sundays": [
            "es": "Los domingos",
            "ca": "Els diumenges",
            "fr": "Les dimanches",
            "de": "Sonntags",
            "it": "Le domeniche",
            "pt": "Aos domingos",
            "ja": "日曜日",
            "ko": "일요일",
            "zh": "星期天"
        ],
        "Mondays": [
            "es": "Los lunes",
            "ca": "Els dilluns",
            "fr": "Les lundis",
            "de": "Montags",
            "it": "I lunedì",
            "pt": "Às segundas-feiras",
            "ja": "月曜日",
            "ko": "월요일",
            "zh": "星期一"
        ],
        "Never": [
            "es": "Nunca",
            "ca": "Mai",
            "fr": "Jamais",
            "de": "Nie",
            "it": "Mai",
            "pt": "Nunca",
            "ja": "決して",
            "ko": "절대",
            "zh": "从不"
        ],
        
        "The restaurant opens at eight in the morning and closes at ten at night. On Sundays it is closed.": [
            "es": "El restaurante abre a las ocho de la mañana y cierra a las diez de la noche. Los domingos está cerrado.",
            "ca": "El restaurant obre a les vuit del matí i tanca a les deu de la nit. Els diumenges està tancat.",
            "fr": "Le restaurant ouvre à huit heures du matin et ferme à dix heures du soir. Le dimanche, il est fermé.",
            "de": "Das Restaurant öffnet um acht Uhr morgens und schließt um zehn Uhr abends. Sonntags ist es geschlossen.",
            "it": "Il ristorante apre alle otto del mattino e chiude alle dieci di sera. La domenica è chiuso.",
            "pt": "O restaurante abre às oito da manhã e fecha às dez da noite. Aos domingos está fechado.",
            "ja": "レストランは朝8時に開き、夜10時に閉まります。日曜日は休みです。",
            "ko": "식당은 아침 8시에 열고 밤 10시에 닫습니다. 일요일은 휴무입니다.",
            "zh": "餐厅早上八点开门，晚上十点关门。星期天关门。"
        ],
        "When is the restaurant closed?": [
            "es": "¿Cuándo está cerrado el restaurante?",
            "ca": "Quan està tancat el restaurant?",
            "fr": "Quand le restaurant est-il fermé?",
            "de": "Wann ist das Restaurant geschlossen?",
            "it": "Quando è chiuso il ristorante?",
            "pt": "Quando o restaurante está fechado?",
            "ja": "レストランはいつ休みですか？",
            "ko": "식당은 언제 닫나요?",
            "zh": "餐厅什么时候关门？"
        ],
        "What time does the restaurant close?": [
            "es": "¿A qué hora cierra el restaurante?",
            "ca": "A quina hora tanca el restaurant?",
            "fr": "À quelle heure le restaurant ferme-t-il?",
            "de": "Um wie viel Uhr schließt das Restaurant?",
            "it": "A che ora chiude il ristorante?",
            "pt": "A que horas o restaurante fecha?",
            "ja": "レストランは何時に閉まりますか？",
            "ko": "식당은 몇 시에 닫나요?",
            "zh": "餐厅几点关门？"
        ],
        "8 in the morning": [
            "es": "Las 8 de la mañana",
            "ca": "Les 8 del matí",
            "fr": "8 heures du matin",
            "de": "8 Uhr morgens",
            "it": "Le 8 del mattino",
            "pt": "8 da manhã",
            "ja": "朝8時",
            "ko": "오전 8시",
            "zh": "早上8点"
        ],
        "10 at night": [
            "es": "Las 10 de la noche",
            "ca": "Les 10 de la nit",
            "fr": "10 heures du soir",
            "de": "22 Uhr abends",
            "it": "Le 10 di sera",
            "pt": "10 da noite",
            "ja": "夜10時",
            "ko": "밤 10시",
            "zh": "晚上10点"
        ],
        "10 in the morning": [
            "es": "Las 10 de la mañana",
            "ca": "Les 10 del matí",
            "fr": "10 heures du matin",
            "de": "10 Uhr morgens",
            "it": "Le 10 del mattino",
            "pt": "10 da manhã",
            "ja": "朝10時",
            "ko": "오전 10시",
            "zh": "早上10点"
        ],
        "8 at night": [
            "es": "Las 8 de la noche",
            "ca": "Les 8 de la nit",
            "fr": "20 heures",
            "de": "20 Uhr abends",
            "it": "Le 8 di sera",
            "pt": "8 da noite",
            "ja": "夜8時",
            "ko": "밤 8시",
            "zh": "晚上8点"
        ],
        "Could you tell me where the nearest train station is?": [
            "es": "¿Podría decirme dónde está la estación de tren más cercana?",
            "ca": "Em podria dir on és l'estació de tren més propera?",
            "fr": "Pourriez-vous me dire où se trouve la gare la plus proche?",
            "de": "Könnten Sie mir sagen, wo der nächste Bahnhof ist?",
            "it": "Potrebbe dirmi dove si trova la stazione più vicina?",
            "pt": "Poderia me dizer onde fica a estação de trem mais próxima?",
            "ja": "最寄りの駅はどこか教えていただけますか？",
            "ko": "가장 가까운 기차역이 어디인지 알려주실 수 있나요?",
            "zh": "请问最近的火车站在哪里？"
        ],
        
        "I would like a table for two people, please.": [
            "es": "Me gustaría una mesa para dos personas, por favor.",
            "ca": "Voldria una taula per a dues persones, si us plau.",
            "fr": "Je voudrais une table pour deux personnes, s'il vous plaît.",
            "de": "Ich hätte gerne einen Tisch für zwei Personen, bitte.",
            "it": "Vorrei un tavolo per due persone, per favore.",
            "pt": "Gostaria de uma mesa para duas pessoas, por favor.",
            "ja": "2人用のテーブルをお願いします。",
            "ko": "2명을 위한 테이블을 부탁합니다.",
            "zh": "我想要一张两人桌，谢谢。"
        ],
        
        // Objects
        "The house": [
            "es": "La casa",
            "ca": "La casa",
            "fr": "La maison",
            "de": "Das Haus",
            "it": "La casa",
            "pt": "A casa",
            "ja": "家",
            "ko": "집",
            "zh": "房子"
        ],
        "The school": [
            "es": "La escuela",
            "ca": "L'escola",
            "fr": "L'école",
            "de": "Die Schule",
            "it": "La scuola",
            "pt": "A escola",
            "ja": "学校",
            "ko": "학교",
            "zh": "学校"
        ],
        "The office": [
            "es": "La oficina",
            "ca": "L'oficina",
            "fr": "Le bureau",
            "de": "Das Büro",
            "it": "L'ufficio",
            "pt": "O escritório",
            "ja": "オフィス",
            "ko": "사무실",
            "zh": "办公室"
        ],
        "The car": [
            "es": "El coche",
            "ca": "El cotxe",
            "fr": "La voiture",
            "de": "Das Auto",
            "it": "La macchina",
            "pt": "O carro",
            "ja": "車",
            "ko": "차",
            "zh": "汽车"
        ],
    ]
}
