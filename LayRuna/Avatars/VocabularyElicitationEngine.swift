//
//  VocabularyElicitationEngine.swift
//  LayRuna
//
//  Created for soft launch - January 2026
//  Creates natural bridges from user interests to target vocabulary
//  The magic that makes vocabulary practice feel like real conversation
//

import Foundation

// MARK: - Elicitation Strategy

struct ElicitationStrategy: Identifiable {
    let id = UUID()
    let targetWord: VocabularyWord
    let approach: ElicitationApproach
    let bridgeContext: String           // How to naturally bring it up
    let samplePrompt: String            // Example of what tutor might say
    let userInterestUsed: String?       // Which interest we're leveraging
    let difficulty: Int                 // 1-5, how hard to elicit naturally
    
    init(
        targetWord: VocabularyWord,
        approach: ElicitationApproach,
        bridgeContext: String,
        samplePrompt: String,
        userInterestUsed: String? = nil,
        difficulty: Int = 3
    ) {
        self.targetWord = targetWord
        self.approach = approach
        self.bridgeContext = bridgeContext
        self.samplePrompt = samplePrompt
        self.userInterestUsed = userInterestUsed
        self.difficulty = difficulty
    }
}

enum ElicitationApproach: String, CaseIterable {
    case questionAboutInterest    // "You mentioned you like cooking..."
    case sharePersonalAnecdote    // "I'm getting hungry myself..."
    case situationalSetup         // "Imagine you're at the beach..."
    case directButNatural         // "How do you say X in Spanish?"
    case celebrateThenBridge      // "Great job! Speaking of that..."
    case timeBasedContext         // "It's almost noon, are you hungry?"
    case comparisonQuestion       // "Do you prefer X or Y?"
    case rolePlay                 // "Let's pretend you're ordering food..."
    case culturalConnection       // "In Spain, people often..."
    
    var promptDescription: String {
        switch self {
        case .questionAboutInterest:
            return "Connect through their interests"
        case .sharePersonalAnecdote:
            return "Share a relatable personal moment"
        case .situationalSetup:
            return "Create an imaginary scenario"
        case .directButNatural:
            return "Ask directly but conversationally"
        case .celebrateThenBridge:
            return "Celebrate then pivot naturally"
        case .timeBasedContext:
            return "Use time of day as context"
        case .comparisonQuestion:
            return "Ask a preference question"
        case .rolePlay:
            return "Set up a role-play scenario"
        case .culturalConnection:
            return "Connect to Spanish/Latino culture"
        }
    }
}

// MARK: - Topic Categories for Bridging

enum VocabularyTopic: String, CaseIterable {
    case food           // comida, hambre, cerveza, agua
    case location       // playa, casa, tienda, trabajo
    case time           // hora, mañana, tarde, noche
    case people         // familia, amigo, niño, mujer
    case numbers        // uno, dos, tres...
    case actions        // ir, querer, tener, hacer
    case descriptions   // bueno, grande, caliente
    case questions      // qué, cómo, dónde, cuándo
    case greetings      // hola, adiós, gracias
    case general        // esto, eso, aquí, allí
    
    var relatedInterests: [String] {
        switch self {
        case .food:
            return ["cooking", "food", "restaurant", "eating", "chef", "baking", "cuisine", "recipes"]
        case .location:
            return ["travel", "beach", "hiking", "outdoors", "geography", "vacation", "tourism"]
        case .time:
            return ["schedule", "routine", "work", "planning", "organization"]
        case .people:
            return ["family", "friends", "kids", "children", "social", "parenting"]
        case .numbers:
            return ["math", "finance", "counting", "sports scores", "shopping", "prices"]
        case .actions:
            return ["activities", "hobbies", "sports", "exercise", "goals"]
        case .descriptions:
            return ["art", "design", "aesthetics", "fashion", "beauty"]
        case .questions:
            return ["curiosity", "learning", "journalism", "research"]
        case .greetings:
            return ["social", "networking", "communication"]
        case .general:
            return []
        }
    }
}

// MARK: - Interest-to-Bridge Mapping

struct InterestBridge {
    let interest: String
    let topics: [VocabularyTopic]
    let bridgeTemplates: [String]
    
    static let library: [InterestBridge] = [
        // COOKING & FOOD
        InterestBridge(
            interest: "cooking",
            topics: [.food, .descriptions, .actions],
            bridgeTemplates: [
                "Speaking of cooking, I'm getting hungry! ¿Tienes hambre?",
                "What's your favorite thing to cook? ¿Te gusta la comida italiana?",
                "I bet you make great food! ¿Cocinas mucho en casa?"
            ]
        ),
        InterestBridge(
            interest: "food",
            topics: [.food, .descriptions],
            bridgeTemplates: [
                "¿Qué tipo de comida te gusta más?",
                "Have you tried any Spanish food? ¿Te gusta la paella?",
                "I could go for some tapas right now! ¿Tienes hambre?"
            ]
        ),
        
        // TRAVEL & OUTDOORS
        InterestBridge(
            interest: "travel",
            topics: [.location, .actions, .questions],
            bridgeTemplates: [
                "Where do you want to travel next? ¿Quieres ir a España?",
                "Have you been to any beaches lately? ¿Te gusta la playa?",
                "Traveling is the best! ¿Adónde vas de vacaciones?"
            ]
        ),
        InterestBridge(
            interest: "beach",
            topics: [.location, .descriptions],
            bridgeTemplates: [
                "I love the beach! ¿Te gusta la playa también?",
                "Is the water warm there? ¿El agua está caliente?",
                "Beach days are the best. ¿Vas a la playa mucho?"
            ]
        ),
        InterestBridge(
            interest: "hiking",
            topics: [.location, .actions, .descriptions],
            bridgeTemplates: [
                "Hiking sounds amazing! ¿Te gustan las montañas?",
                "Do you hike often? ¿Vas de senderismo los fines de semana?",
                "Nature is beautiful. ¿Dónde te gusta caminar?"
            ]
        ),
        
        // FAMILY
        InterestBridge(
            interest: "family",
            topics: [.people, .numbers, .actions],
            bridgeTemplates: [
                "Tell me about your family! ¿Tienes hermanos?",
                "Family is so important. ¿Dónde vive tu familia?",
                "How's everyone at home? ¿Cómo está tu familia?"
            ]
        ),
        InterestBridge(
            interest: "kids",
            topics: [.people, .numbers, .actions],
            bridgeTemplates: [
                "Kids are wonderful! ¿Cuántos hijos tienes?",
                "What do your kids like to do? ¿Qué les gusta a tus niños?",
                "Being a parent is an adventure! ¿Tus hijos hablan español?"
            ]
        ),
        
        // WORK & CAREER
        InterestBridge(
            interest: "work",
            topics: [.actions, .time, .location],
            bridgeTemplates: [
                "How's work going? ¿Te gusta tu trabajo?",
                "What time do you usually start? ¿A qué hora empiezas a trabajar?",
                "Work-life balance is important. ¿Trabajas mucho?"
            ]
        ),
        InterestBridge(
            interest: "software",
            topics: [.actions, .time, .descriptions],
            bridgeTemplates: [
                "Software engineering! ¿Te gusta tu trabajo?",
                "Tech is fascinating. ¿Es difícil tu trabajo?",
                "Do you work from home? ¿Trabajas desde casa?"
            ]
        ),
        
        // HOBBIES & INTERESTS
        InterestBridge(
            interest: "music",
            topics: [.descriptions, .questions, .actions],
            bridgeTemplates: [
                "Music is wonderful! ¿Qué tipo de música te gusta?",
                "Do you play any instruments? ¿Tocas algún instrumento?",
                "Spanish music is beautiful! ¿Te gusta el flamenco?"
            ]
        ),
        InterestBridge(
            interest: "sports",
            topics: [.actions, .numbers, .descriptions],
            bridgeTemplates: [
                "Are you into sports? ¿Qué deporte te gusta?",
                "Do you watch fútbol? In Spain it's huge!",
                "Exercise is great! ¿Haces ejercicio?"
            ]
        ),
        InterestBridge(
            interest: "photography",
            topics: [.location, .descriptions, .actions],
            bridgeTemplates: [
                "Photography is such a cool hobby! ¿Qué te gusta fotografiar?",
                "Where's your favorite place to take photos? ¿Te gustan los paisajes?",
                "Have you captured any good shots lately? ¿Tienes fotos de la playa?"
            ]
        ),
        InterestBridge(
            interest: "reading",
            topics: [.actions, .descriptions, .questions],
            bridgeTemplates: [
                "Reading is wonderful! ¿Qué libros te gustan?",
                "Have you read any Spanish books? ¿Te gusta leer en español?",
                "I love a good book. ¿Lees mucho?"
            ]
        )
    ]
    
    static func findBridge(for interest: String) -> InterestBridge? {
        let normalized = interest.lowercased()
        return library.first { normalized.contains($0.interest) || $0.interest.contains(normalized) }
    }
}

// MARK: - VocabularyElicitationEngine

@MainActor
class VocabularyElicitationEngine {
    
    // MARK: - Main Strategy Generation
    
    /// Generate elicitation strategies for vocabulary words using user's interests
    func generateStrategies(
        for words: [VocabularyWord],
        using memory: TutorMemory,
        learningProfile: LearningProfile
    ) -> [ElicitationStrategy] {
        var strategies: [ElicitationStrategy] = []
        
        let unusedWords = words.filter { !$0.wasUsed }
        
        for word in unusedWords {
            if let strategy = generateBestStrategy(
                for: word,
                interests: memory.interests,
                occupation: memory.occupation,
                location: memory.location,
                learningProfile: learningProfile
            ) {
                strategies.append(strategy)
            }
        }
        
        // Sort by difficulty (easier strategies first)
        return strategies.sorted { $0.difficulty < $1.difficulty }
    }
    
    /// Generate the best strategy for a single word
    func generateBestStrategy(
        for word: VocabularyWord,
        interests: [String],
        occupation: String?,
        location: String?,
        learningProfile: LearningProfile
    ) -> ElicitationStrategy? {
        
        let targetText = word.targetText.lowercased()
        let topic = categorizeWord(targetText)
        
        // Try to find an interest-based bridge first (most natural)
        if let interestStrategy = findInterestBasedStrategy(
            for: word,
            topic: topic,
            interests: interests
        ) {
            return interestStrategy
        }
        
        // Try occupation-based bridge
        if let occupation = occupation,
           let occupationStrategy = generateOccupationBridge(
            for: word,
            occupation: occupation
        ) {
            return occupationStrategy
        }
        
        // Try location-based bridge
        if let location = location,
           let locationStrategy = generateLocationBridge(
            for: word,
            location: location
        ) {
            return locationStrategy
        }
        
        // Fall back to generic strategies
        return generateGenericStrategy(for: word, topic: topic, learningProfile: learningProfile)
    }
    
    // MARK: - Strategy Generation Helpers
    
    private func findInterestBasedStrategy(
        for word: VocabularyWord,
        topic: VocabularyTopic,
        interests: [String]
    ) -> ElicitationStrategy? {
        
        // Find an interest that relates to this word's topic
        for interest in interests {
            if let bridge = InterestBridge.findBridge(for: interest),
               bridge.topics.contains(topic) {
                
                let samplePrompt = bridge.bridgeTemplates.randomElement() ?? ""
                let customPrompt = adaptBridgeToWord(
                    bridge: samplePrompt,
                    word: word,
                    interest: interest
                )
                
                return ElicitationStrategy(
                    targetWord: word,
                    approach: .questionAboutInterest,
                    bridgeContext: "Connect through their interest in \(interest)",
                    samplePrompt: customPrompt,
                    userInterestUsed: interest,
                    difficulty: 2  // Interest-based is easier/more natural
                )
            }
        }
        
        return nil
    }
    
    private func generateOccupationBridge(
        for word: VocabularyWord,
        occupation: String
    ) -> ElicitationStrategy? {
        
        let targetText = word.targetText.lowercased()
        let occupationLower = occupation.lowercased()
        
        // Work-related words
        let workWords = ["trabajo", "trabajar", "oficina", "jefe", "reunión"]
        if workWords.contains(where: { targetText.contains($0) }) {
            return ElicitationStrategy(
                targetWord: word,
                approach: .questionAboutInterest,
                bridgeContext: "Connect to their job as \(occupation)",
                samplePrompt: "Being a \(occupation) must be interesting! ¿Te gusta tu trabajo?",
                userInterestUsed: occupation,
                difficulty: 2
            )
        }
        
        // Time-related for work schedules
        let timeWords = ["hora", "mañana", "tarde", "tiempo"]
        if timeWords.contains(where: { targetText.contains($0) }) {
            return ElicitationStrategy(
                targetWord: word,
                approach: .timeBasedContext,
                bridgeContext: "Ask about their work schedule",
                samplePrompt: "As a \(occupation), ¿a qué hora empiezas a trabajar?",
                userInterestUsed: occupation,
                difficulty: 2
            )
        }
        
        return nil
    }
    
    private func generateLocationBridge(
        for word: VocabularyWord,
        location: String
    ) -> ElicitationStrategy? {
        
        let targetText = word.targetText.lowercased()
        
        // Location/place words
        let locationWords = ["playa", "montaña", "ciudad", "casa", "aquí", "allí"]
        if locationWords.contains(where: { targetText.contains($0) }) {
            return ElicitationStrategy(
                targetWord: word,
                approach: .questionAboutInterest,
                bridgeContext: "Connect to where they live: \(location)",
                samplePrompt: "Living in \(location)! ¿Hay playas cerca? ¿Te gusta la playa?",
                userInterestUsed: location,
                difficulty: 2
            )
        }
        
        // Weather-related
        let weatherWords = ["caliente", "frío", "sol", "lluvia"]
        if weatherWords.contains(where: { targetText.contains($0) }) {
            return ElicitationStrategy(
                targetWord: word,
                approach: .situationalSetup,
                bridgeContext: "Discuss weather in their location",
                samplePrompt: "How's the weather in \(location)? ¿Hace calor ahora?",
                userInterestUsed: location,
                difficulty: 2
            )
        }
        
        return nil
    }
    
    private func generateGenericStrategy(
        for word: VocabularyWord,
        topic: VocabularyTopic,
        learningProfile: LearningProfile
    ) -> ElicitationStrategy {
        
        let targetText = word.targetText
        let baseText = word.baseText
        
        // Choose approach based on topic and learning style
        let approach: ElicitationApproach
        let samplePrompt: String
        let bridgeContext: String
        
        switch topic {
        case .food:
            approach = .sharePersonalAnecdote
            samplePrompt = "I'm getting a bit hungry! ¿Tienes hambre? Do you like Spanish food?"
            bridgeContext = "Share a relatable feeling about food"
            
        case .location:
            approach = .situationalSetup
            samplePrompt = "Imagine you're planning a trip. ¿Adónde quieres ir?"
            bridgeContext = "Create a travel scenario"
            
        case .time:
            approach = .timeBasedContext
            samplePrompt = "¿Qué hora es? What time do you usually wake up?"
            bridgeContext = "Ask about time and routines"
            
        case .people:
            approach = .questionAboutInterest
            samplePrompt = "Tell me about your family! ¿Tienes hermanos?"
            bridgeContext = "Ask about relationships"
            
        case .numbers:
            approach = .directButNatural
            samplePrompt = "¿Cuántos años tienes? How many... in Spanish?"
            bridgeContext = "Practice counting naturally"
            
        case .actions:
            approach = .rolePlay
            samplePrompt = "¿Qué quieres hacer hoy? What do you want to do?"
            bridgeContext = "Discuss plans and actions"
            
        case .descriptions:
            approach = .comparisonQuestion
            samplePrompt = "¿Prefieres el café caliente o frío?"
            bridgeContext = "Ask for preferences/descriptions"
            
        case .questions:
            approach = .culturalConnection
            samplePrompt = "In Spanish, we ask a lot of questions! ¿Cómo estás?"
            bridgeContext = "Model question words"
            
        case .greetings:
            approach = .culturalConnection
            samplePrompt = "In Spain, people greet everyone! ¡Buenos días!"
            bridgeContext = "Cultural context for greetings"
            
        case .general:
            approach = .directButNatural
            samplePrompt = "How do you say '\(baseText)' in Spanish? ¿Lo sabes?"
            bridgeContext = "Direct but conversational query"
        }
        
        // Adjust difficulty based on learning style
        let difficulty: Int
        switch learningProfile.learningStyle {
        case .immersive: difficulty = 2
        case .contextual: difficulty = 3
        case .analytical: difficulty = 4
        case .repetitive: difficulty = 3
        }
        
        return ElicitationStrategy(
            targetWord: word,
            approach: approach,
            bridgeContext: bridgeContext,
            samplePrompt: samplePrompt,
            userInterestUsed: nil,
            difficulty: difficulty
        )
    }
    
    // MARK: - Word Categorization
    
    private func categorizeWord(_ word: String) -> VocabularyTopic {
        let foodWords = ["comida", "hambre", "cerveza", "agua", "café", "comer", "beber", "bebida", "pizza", "hamburguesa"]
        let locationWords = ["playa", "casa", "tienda", "trabajo", "aquí", "allí", "ciudad", "calle", "hotel"]
        let timeWords = ["hora", "mañana", "tarde", "noche", "hoy", "ayer", "ahora", "después", "antes"]
        let peopleWords = ["familia", "amigo", "niño", "mujer", "hombre", "hermano", "madre", "padre", "hijo"]
        let numberWords = ["uno", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez"]
        let actionWords = ["ir", "querer", "tener", "hacer", "poder", "saber", "venir", "ver", "dar", "hablar"]
        let descriptionWords = ["bueno", "malo", "grande", "pequeño", "caliente", "frío", "nuevo", "viejo"]
        let questionWords = ["qué", "cómo", "dónde", "cuándo", "cuánto", "por qué", "quién"]
        let greetingWords = ["hola", "adiós", "gracias", "por favor", "buenos", "buenas"]
        
        if foodWords.contains(where: { word.contains($0) }) { return .food }
        if locationWords.contains(where: { word.contains($0) }) { return .location }
        if timeWords.contains(where: { word.contains($0) }) { return .time }
        if peopleWords.contains(where: { word.contains($0) }) { return .people }
        if numberWords.contains(where: { word.contains($0) }) { return .numbers }
        if actionWords.contains(where: { word.contains($0) }) { return .actions }
        if descriptionWords.contains(where: { word.contains($0) }) { return .descriptions }
        if questionWords.contains(where: { word.contains($0) }) { return .questions }
        if greetingWords.contains(where: { word.contains($0) }) { return .greetings }
        
        return .general
    }
    
    // MARK: - Bridge Adaptation
    
    private func adaptBridgeToWord(bridge: String, word: VocabularyWord, interest: String) -> String {
        // If the bridge already contains the target word, return as-is
        if bridge.lowercased().contains(word.targetText.lowercased()) {
            return bridge
        }
        
        // Otherwise, try to naturally incorporate the target word
        let targetWord = word.targetText
        let baseWord = word.baseText
        
        // Simple adaptation - add a question or statement with the target word
        return "\(bridge) Do you know how to say '\(baseWord)'? It's '\(targetWord)'!"
    }
    
    // MARK: - Strategy Selection
    
    /// Pick the best strategy from available options, avoiding recently used ones
    func pickBestStrategy(
        from strategies: [ElicitationStrategy],
        avoiding recentlyUsed: [String],
        preferInterestBased: Bool = true
    ) -> ElicitationStrategy? {
        
        // Filter out recently used strategies
        var available = strategies.filter { strategy in
            !recentlyUsed.contains(strategy.targetWord.targetText)
        }
        
        // If all have been used recently, use all strategies
        if available.isEmpty {
            available = strategies
        }
        
        // Prefer interest-based strategies if requested
        if preferInterestBased {
            let interestBased = available.filter { $0.userInterestUsed != nil }
            if let best = interestBased.min(by: { $0.difficulty < $1.difficulty }) {
                return best
            }
        }
        
        // Otherwise pick the easiest/most natural
        return available.min(by: { $0.difficulty < $1.difficulty })
    }
    
    // MARK: - Strategy Summary for Prompts
    
    func buildStrategySummary(for strategies: [ElicitationStrategy]) -> String {
        let unusedStrategies = strategies.filter { !$0.targetWord.wasUsed }
        
        guard !unusedStrategies.isEmpty else {
            return "All target words have been practiced! 🎉"
        }
        
        var lines: [String] = ["vocab.todays_targets".localized]
        
        for (index, strategy) in unusedStrategies.prefix(5).enumerated() {
            let interestNote = strategy.userInterestUsed.map { " (via \($0))" } ?? ""
            lines.append("  \(index + 1). '\(strategy.targetWord.targetText)' (\(strategy.targetWord.baseText))\(interestNote)")
            lines.append("     → \(strategy.samplePrompt)")
        }
        
        if unusedStrategies.count > 5 {
            lines.append("  ... and \(unusedStrategies.count - 5) more words")
        }
        
        return lines.joined(separator: "\n")
    }
}

// MARK: - Preview Helpers

#if DEBUG
extension ElicitationStrategy {
    static var preview: ElicitationStrategy {
        ElicitationStrategy(
            targetWord: VocabularyWord(baseText: "hungry", targetText: "hambre"),
            approach: .questionAboutInterest,
            bridgeContext: "Connect through their interest in cooking",
            samplePrompt: "Speaking of cooking, I'm getting hungry! ¿Tienes hambre?",
            userInterestUsed: "cooking",
            difficulty: 2
        )
    }
}
#endif
