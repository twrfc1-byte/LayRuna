//
//  TutorIntelligenceService.swift
//  LayRuna
//
//  Created for soft launch - January 2026
//  Central intelligence hub that tracks learning patterns and generates teaching strategies
//

import Foundation
import Combine

// MARK: - Learning Profile Model

struct LearningProfile: Codable {
    var commonMistakes: [MistakePattern] = []
    var learningStyle: LearningStyle = .contextual
    var correctionPreference: CorrectionStyle = .gentle
    var grammarWeaknesses: [String] = []          // "ser/estar", "gender agreement"
    var vocabularyStrengths: [String] = []
    var successfulStrategies: [String] = []       // "cooking analogies work well"
    var failedStrategies: [String] = []           // "direct translation confuses them"
    var averageResponseTime: TimeInterval = 0
    var totalResponses: Int = 0
    var engagementLevel: EngagementLevel = .medium
    var sessionMood: SessionMood = .neutral
    var preferredCorrectionTiming: CorrectionTiming = .immediate
    var spanishConfidenceLevel: ConfidenceLevel = .beginner
    
    // MARK: - Computed Properties
    
    var hasLearningData: Bool {
        return !commonMistakes.isEmpty || 
               !grammarWeaknesses.isEmpty || 
               !successfulStrategies.isEmpty ||
               totalResponses > 0
    }
    
    var topWeakAreas: [String] {
        // Combine grammar weaknesses with frequent mistake categories
        var areas = grammarWeaknesses
        let mistakeCategories = commonMistakes
            .sorted { $0.frequency > $1.frequency }
            .prefix(3)
            .map { $0.category }
        areas.append(contentsOf: mistakeCategories)
        return Array(Set(areas)).prefix(5).map { $0 }
    }
    
    var formattedLearningStyle: String {
        switch learningStyle {
        case .contextual: return "learns best through stories and real-life situations"
        case .analytical: return "prefers grammar rules and structure explained"
        case .repetitive: return "benefits from multiple examples and practice"
        case .immersive: return "thrives with full Spanish immersion"
        }
    }
}

// MARK: - Supporting Types

struct MistakePattern: Codable, Identifiable {
    let id: UUID
    let category: String                // "verb_conjugation", "gender", "ser_estar"
    var examples: [String]              // Actual mistakes made
    var frequency: Int
    var lastOccurrence: Date
    var correctionsTried: [String]      // What correction approaches were used
    
    init(category: String, example: String) {
        self.id = UUID()
        self.category = category
        self.examples = [example]
        self.frequency = 1
        self.lastOccurrence = Date()
        self.correctionsTried = []
    }
}

enum LearningStyle: String, Codable, CaseIterable {
    case contextual    // Learns best through stories/situations
    case analytical    // Wants grammar rules explained
    case repetitive    // Needs multiple examples
    case immersive     // Prefers all-Spanish approach
    
    var description: String {
        switch self {
        case .contextual: return "Contextual (stories & situations)"
        case .analytical: return "Analytical (grammar-focused)"
        case .repetitive: return "Repetitive (practice-heavy)"
        case .immersive: return "Immersive (full Spanish)"
        }
    }
}

enum CorrectionStyle: String, Codable, CaseIterable {
    case gentle        // "That's close! Try..."
    case direct        // "Actually, it's..."
    case socratic      // "What do you think the verb should be?"
    case delayed       // Note it but don't interrupt flow
    
    var promptInstruction: String {
        switch self {
        case .gentle:
            return "Use gentle, encouraging corrections: 'That's so close! Just remember...'"
        case .direct:
            return "Use clear, direct corrections: 'Actually, it's... because...'"
        case .socratic:
            return "Use Socratic questioning: 'Good try! What do you think the verb ending should be?'"
        case .delayed:
            return "Note mistakes but don't interrupt flow. Mention corrections naturally later."
        }
    }
}

enum CorrectionTiming: String, Codable {
    case immediate     // Correct right away
    case afterResponse // Let them finish, then correct
    case endOfSession  // Summarize mistakes at the end
}

enum EngagementLevel: String, Codable {
    case high, medium, low, frustrated
    
    var adaptationHint: String {
        switch self {
        case .high: return "Student is engaged! Can increase Spanish ratio and complexity."
        case .medium: return "Maintain current pace and encouragement level."
        case .low: return "Slow down, ask more questions, use their interests to re-engage."
        case .frustrated: return "SLOW DOWN. Be extra patient. Offer encouragement. Simplify."
        }
    }
}

enum SessionMood: String, Codable {
    case enthusiastic, neutral, tired, frustrated, confident
}

/// Current inferred state for adaptive prompt/mode (café flow).
enum UserState: String, Codable {
    case neutral
    case frustrated   // Slow down, encourage, simplify
    case bored       // Increase challenge, vary topic
    case accurateButSlow  // Encourage speed, lighter corrections
    
    var promptHint: String {
        switch self {
        case .neutral: return "Maintain natural pace and encouragement."
        case .frustrated: return "Student seems frustrated. SLOW DOWN. Be extra patient, simplify language, offer encouragement. Avoid correcting every small thing."
        case .bored: return "Student may be under-engaged. Vary the topic, add a bit more challenge or humor, ask open questions."
        case .accurateButSlow: return "Student is accurate but slow. Gently encourage quicker responses; keep corrections minimal and positive."
        }
    }
}

enum ConfidenceLevel: String, Codable {
    case beginner, elementary, intermediate, advanced
    
    var spanishRatio: String {
        switch self {
        case .beginner: return "Use 30% Spanish, 70% English. Simple phrases only."
        case .elementary: return "Use 50% Spanish, 50% English. Short sentences."
        case .intermediate: return "Use 70% Spanish, 30% English. Can handle complex sentences."
        case .advanced: return "Use 90%+ Spanish. Only use English for nuance or clarification."
        }
    }
}

// MARK: - Mistake Categories

enum MistakeCategory: String, CaseIterable {
    case serEstar = "ser_estar"
    case genderAgreement = "gender_agreement"
    case verbConjugation = "verb_conjugation"
    case articleUsage = "article_usage"
    case wordOrder = "word_order"
    case accentuation = "accentuation"
    case falseAmigos = "false_friends"
    case prepositions = "prepositions"
    case subjectPronounOveruse = "pronoun_overuse"
    
    var displayName: String {
        switch self {
        case .serEstar: return "Ser vs Estar"
        case .genderAgreement: return "Gender Agreement"
        case .verbConjugation: return "Verb Conjugation"
        case .articleUsage: return "Article Usage"
        case .wordOrder: return "Word Order"
        case .accentuation: return "Accents & Tildes"
        case .falseAmigos: return "False Cognates"
        case .prepositions: return "Prepositions"
        case .subjectPronounOveruse: return "Pronoun Overuse"
        }
    }
    
    var correctionTip: String {
        switch self {
        case .serEstar:
            return "Remember: SER for permanent/identity (soy profesor), ESTAR for temporary/location (estoy cansado)"
        case .genderAgreement:
            return "Nouns have gender! La mesa (feminine), El libro (masculine). Adjectives must match!"
        case .verbConjugation:
            return "Check the verb ending: -o for yo, -as/-es for tú, -a/-e for él/ella"
        case .articleUsage:
            return "Spanish uses articles more than English: 'Me gusta EL café' not 'Me gusta café'"
        case .wordOrder:
            return "Adjectives usually come AFTER nouns in Spanish: 'casa grande' not 'grande casa'"
        case .accentuation:
            return "Watch the accents! They change meaning: 'si' (if) vs 'sí' (yes)"
        case .falseAmigos:
            return "Careful with false cognates! 'Embarazada' means pregnant, not embarrassed!"
        case .prepositions:
            return "'A' for motion toward, 'En' for location, 'De' for origin/possession"
        case .subjectPronounOveruse:
            return "Spanish doesn't need 'yo', 'tú' etc. every sentence - verb endings show the subject!"
        }
    }
}

// MARK: - TutorIntelligenceService

@MainActor
class TutorIntelligenceService: ObservableObject {
    static let shared = TutorIntelligenceService()
    
    @Published var learningProfile = LearningProfile()
    @Published var isAnalyzing = false
    /// Inferred state for adaptive prompt (frustrated / bored / accurate-but-slow / neutral).
    @Published var userState: UserState = .neutral
    
    private let profileKey = "LayRuna_learning_profile"
    private var responseStartTime: Date?
    private var lastUserMessageLength: Int = 0
    
    // MARK: - Initialization
    
    private init() {
        loadProfile()
    }
    
    // MARK: - Persistence
    
    func loadProfile() {
        if let data = UserDefaults.standard.data(forKey: profileKey),
           let decoded = try? JSONDecoder().decode(LearningProfile.self, from: data) {
            learningProfile = decoded
            print("🧠 Loaded learning profile: \(learningProfile.totalResponses) responses tracked")
        } else {
            learningProfile = LearningProfile()
            print("🧠 Starting fresh learning profile")
        }
    }
    
    func saveProfile() {
        if let encoded = try? JSONEncoder().encode(learningProfile) {
            UserDefaults.standard.set(encoded, forKey: profileKey)
            print("💾 Saved learning profile")
        }
    }
    
    func clearProfile() {
        learningProfile = LearningProfile()
        UserDefaults.standard.removeObject(forKey: profileKey)
        print("🗑️ Cleared learning profile")
    }
    
    // MARK: - Response Timing
    
    func markResponseStart() {
        responseStartTime = Date()
    }
    
    func markResponseEnd() {
        guard let startTime = responseStartTime else { return }
        let elapsed = Date().timeIntervalSince(startTime)
        updateAverageResponseTime(elapsed)
        updateEngagementFromResponseTime(elapsed)
        updateUserStateFromSignals(responseTime: elapsed, lastMessageLength: lastUserMessageLength)
        responseStartTime = nil
    }
    
    /// Call when the user sends a message (for state detection).
    func recordUserMessage(length: Int) {
        lastUserMessageLength = length
    }
    
    private func updateAverageResponseTime(_ newTime: TimeInterval) {
        let total = learningProfile.averageResponseTime * Double(learningProfile.totalResponses) + newTime
        learningProfile.totalResponses += 1
        learningProfile.averageResponseTime = total / Double(learningProfile.totalResponses)
        saveProfile()
    }
    
    private func updateEngagementFromResponseTime(_ time: TimeInterval) {
        if time < 8.0 { learningProfile.engagementLevel = .high }
        else if time < 15.0 { learningProfile.engagementLevel = .medium }
        else { learningProfile.engagementLevel = .low }
    }
    
    private func updateUserStateFromSignals(responseTime: TimeInterval, lastMessageLength: Int) {
        if lastMessageLength < 10 && responseTime > 12 { userState = .frustrated; return }
        if lastMessageLength < 15 && responseTime > 8 && learningProfile.engagementLevel == .low { userState = .bored; return }
        if lastMessageLength > 40 && responseTime > 10 { userState = .accurateButSlow; return }
        userState = .neutral
    }
    
    // MARK: - Engagement Detection
    
    func detectEngagementLevel(responseTime: TimeInterval, messageLength: Int, containsQuestion: Bool) -> EngagementLevel {
        var score = 0
        
        // Response time scoring
        if responseTime < 5.0 { score += 2 }
        else if responseTime < 10.0 { score += 1 }
        else if responseTime > 20.0 { score -= 2 }
        
        // Message length scoring
        if messageLength > 50 { score += 2 }
        else if messageLength > 20 { score += 1 }
        else if messageLength < 5 { score -= 1 }
        
        // Question engagement
        if containsQuestion { score += 1 }
        
        // Determine level
        if score >= 4 { return .high }
        else if score >= 2 { return .medium }
        else if score >= 0 { return .low }
        else { return .frustrated }
    }
    
    func updateEngagement(_ level: EngagementLevel) {
        learningProfile.engagementLevel = level
        saveProfile()
    }
    
    // MARK: - Mistake Analysis
    
    /// Analyze user text for potential mistakes
    func analyzeMistake(_ userText: String, tutorResponse: String? = nil) -> MistakePattern? {
        let lowercased = userText.lowercased()
        
        // Check for ser/estar confusion
        if let serEstarMistake = detectSerEstarMistake(lowercased) {
            recordMistake(serEstarMistake)
            return serEstarMistake
        }
        
        // Check for gender agreement issues
        if let genderMistake = detectGenderMistake(lowercased) {
            recordMistake(genderMistake)
            return genderMistake
        }
        
        // Check for pronoun overuse
        if let pronounMistake = detectPronounOveruse(lowercased) {
            recordMistake(pronounMistake)
            return pronounMistake
        }
        
        return nil
    }
    
    private func detectSerEstarMistake(_ text: String) -> MistakePattern? {
        // Common ser/estar mistakes
        let estarWithSer = ["soy cansado", "soy feliz", "soy aqui", "soy aquí", "soy enfermo"]
        let serWithEstar = ["estoy profesor", "estoy alto", "estoy de españa", "estoy americano"]
        
        for pattern in estarWithSer {
            if text.contains(pattern) {
                return MistakePattern(category: MistakeCategory.serEstar.rawValue, example: pattern)
            }
        }
        
        for pattern in serWithEstar {
            if text.contains(pattern) {
                return MistakePattern(category: MistakeCategory.serEstar.rawValue, example: pattern)
            }
        }
        
        return nil
    }
    
    private func detectGenderMistake(_ text: String) -> MistakePattern? {
        // Common gender agreement mistakes
        let genderPatterns = [
            "la problema": "el problema (masculine exception)",
            "el agua fria": "el agua fría (but feminine agreement)",
            "un mesa": "una mesa (feminine)",
            "una libro": "un libro (masculine)"
        ]
        
        for (mistake, _) in genderPatterns {
            if text.contains(mistake) {
                return MistakePattern(category: MistakeCategory.genderAgreement.rawValue, example: mistake)
            }
        }
        
        return nil
    }
    
    private func detectPronounOveruse(_ text: String) -> MistakePattern? {
        // Check for excessive use of "yo" when not needed for emphasis
        let words = text.components(separatedBy: .whitespaces)
        let yoCount = words.filter { $0 == "yo" }.count
        let sentenceCount = max(1, text.components(separatedBy: [".", "?", "!"]).count - 1)
        
        if yoCount > sentenceCount && yoCount >= 2 {
            return MistakePattern(category: MistakeCategory.subjectPronounOveruse.rawValue, example: "Excessive use of 'yo'")
        }
        
        return nil
    }
    
    private func recordMistake(_ mistake: MistakePattern) {
        // Check if we already have this category
        if let index = learningProfile.commonMistakes.firstIndex(where: { $0.category == mistake.category }) {
            learningProfile.commonMistakes[index].frequency += 1
            learningProfile.commonMistakes[index].lastOccurrence = Date()
            if !learningProfile.commonMistakes[index].examples.contains(mistake.examples[0]) {
                learningProfile.commonMistakes[index].examples.append(mistake.examples[0])
                // Keep only last 5 examples
                if learningProfile.commonMistakes[index].examples.count > 5 {
                    learningProfile.commonMistakes[index].examples.removeFirst()
                }
            }
        } else {
            learningProfile.commonMistakes.append(mistake)
        }
        
        // Add to grammar weaknesses if frequent
        if mistake.frequency >= 3 && !learningProfile.grammarWeaknesses.contains(mistake.category) {
            learningProfile.grammarWeaknesses.append(mistake.category)
        }
        
        saveProfile()
        print("📝 Recorded mistake: \(mistake.category) (frequency: \(mistake.frequency))")
    }
    
    // MARK: - Strategy Tracking
    
    func recordSuccessfulStrategy(_ strategy: String) {
        guard !learningProfile.successfulStrategies.contains(strategy) else { return }
        learningProfile.successfulStrategies.append(strategy)
        
        // Remove from failed if it was there
        learningProfile.failedStrategies.removeAll { $0 == strategy }
        
        // Keep last 10 strategies
        if learningProfile.successfulStrategies.count > 10 {
            learningProfile.successfulStrategies.removeFirst()
        }
        
        saveProfile()
        print("✅ Recorded successful strategy: \(strategy)")
    }
    
    func recordFailedStrategy(_ strategy: String) {
        guard !learningProfile.failedStrategies.contains(strategy) else { return }
        learningProfile.failedStrategies.append(strategy)
        
        // Remove from successful if it was there
        learningProfile.successfulStrategies.removeAll { $0 == strategy }
        
        // Keep last 10 strategies
        if learningProfile.failedStrategies.count > 10 {
            learningProfile.failedStrategies.removeFirst()
        }
        
        saveProfile()
        print("❌ Recorded failed strategy: \(strategy)")
    }
    
    // MARK: - Correction Style
    
    func getBestCorrectionStyle() -> CorrectionStyle {
        // Based on engagement and mistake patterns
        switch learningProfile.engagementLevel {
        case .frustrated:
            return .delayed  // Don't pile on corrections when frustrated
        case .low:
            return .gentle   // Encourage without being critical
        case .medium:
            return learningProfile.correctionPreference
        case .high:
            return .direct   // Can handle direct feedback when engaged
        }
    }
    
    func setCorrectionPreference(_ style: CorrectionStyle) {
        learningProfile.correctionPreference = style
        saveProfile()
    }
    
    // MARK: - Learning Style Detection
    
    func updateLearningStyleFromBehavior(
        asksGrammarQuestions: Bool,
        prefersExamples: Bool,
        wantsFullSpanish: Bool,
        needsRepetition: Bool
    ) {
        if asksGrammarQuestions {
            learningProfile.learningStyle = .analytical
        } else if wantsFullSpanish {
            learningProfile.learningStyle = .immersive
        } else if needsRepetition {
            learningProfile.learningStyle = .repetitive
        } else {
            learningProfile.learningStyle = .contextual
        }
        saveProfile()
    }
    
    // MARK: - Confidence Level
    
    func updateConfidenceLevel(from sessionPerformance: Double) {
        // 0.0 = struggling, 1.0 = perfect
        if sessionPerformance >= 0.85 {
            // Potentially promote to next level
            switch learningProfile.spanishConfidenceLevel {
            case .beginner: learningProfile.spanishConfidenceLevel = .elementary
            case .elementary: learningProfile.spanishConfidenceLevel = .intermediate
            case .intermediate: learningProfile.spanishConfidenceLevel = .advanced
            case .advanced: break
            }
        } else if sessionPerformance < 0.4 {
            // Potentially demote
            switch learningProfile.spanishConfidenceLevel {
            case .beginner: break
            case .elementary: learningProfile.spanishConfidenceLevel = .beginner
            case .intermediate: learningProfile.spanishConfidenceLevel = .elementary
            case .advanced: learningProfile.spanishConfidenceLevel = .intermediate
            }
        }
        saveProfile()
    }
    
    /// NEW: Real-time fluency detection from user responses
    /// Instantly recognizes when a user is way above their current level
    /// and adjusts difficulty on the fly
    func assessFluencyFromResponse(text: String, responseTime: TimeInterval) {
        let words = text.split(separator: " ")
        let wordCount = words.count
        
        // More sophisticated fluency indicators
        var fluencyScore = 0
        var indicators: [String] = []
        
        // 1. SENTENCE COMPLEXITY (0-3 points)
        if wordCount >= 12 {
            fluencyScore += 3
            indicators.append("Complex sentence (12+ words)")
        } else if wordCount >= 8 {
            fluencyScore += 2
            indicators.append("Medium sentence (8+ words)")
        } else if wordCount >= 5 {
            fluencyScore += 1
            indicators.append("Simple sentence (5+ words)")
        }
        
        // 2. GRAMMAR INDICATORS (0-2 points)
        let hasConjunctions = text.contains("and") || text.contains("but") || text.contains("because") || 
                              text.contains("so") || text.contains("although") || text.contains("however")
        if hasConjunctions {
            fluencyScore += 1
            indicators.append("Uses conjunctions")
        }
        
        let hasPunctuation = text.contains("?") || text.contains("!") || text.contains(",")
        if hasPunctuation {
            fluencyScore += 1
            indicators.append("Proper punctuation")
        }
        
        // 3. VOCABULARY SOPHISTICATION (0-2 points)
        let avgWordLength = words.map { $0.count }.reduce(0, +) / max(1, words.count)
        if avgWordLength >= 6 {
            fluencyScore += 2
            indicators.append("Advanced vocabulary (avg 6+ chars)")
        } else if avgWordLength >= 5 {
            fluencyScore += 1
            indicators.append("Intermediate vocabulary")
        }
        
        // 4. RESPONSE SPEED (0-2 points) - Only if sentence is substantial
        if wordCount >= 5 {
            if responseTime < 3.0 {
                fluencyScore += 2
                indicators.append("Very fast response (< 3s)")
            } else if responseTime < 5.0 {
                fluencyScore += 1
                indicators.append("Quick response (< 5s)")
            }
        }
        
        // 5. SENTENCE VARIETY (0-1 point)
        let hasQuestion = text.contains("?")
        let hasExclamation = text.contains("!")
        if hasQuestion || hasExclamation {
            fluencyScore += 1
            indicators.append("Varied sentence types")
        }
        
        // Track responses for pattern detection
        learningProfile.totalResponses += 1
        
        let maxScore = 10
        print("🧠 FLUENCY ASSESSMENT: \(fluencyScore)/\(maxScore)")
        print("   📊 Indicators: \(indicators.joined(separator: ", "))")
        print("   📝 Text: \"\(text.prefix(50))...\"")
        
        // INTELLIGENT LEVEL ADJUSTMENT
        // Score 8-10/10 = Native or near-native, instant jump
        if fluencyScore >= 8 {
            let oldLevel = learningProfile.spanishConfidenceLevel
            switch learningProfile.spanishConfidenceLevel {
            case .beginner:
                learningProfile.spanishConfidenceLevel = .intermediate // Skip elementary!
                print("🚀 NATIVE FLUENCY DETECTED: Beginner → Intermediate")
            case .elementary:
                learningProfile.spanishConfidenceLevel = .advanced
                print("🚀 NATIVE FLUENCY DETECTED: Elementary → Advanced")
            case .intermediate:
                learningProfile.spanishConfidenceLevel = .advanced
                print("🚀 NATIVE FLUENCY DETECTED: Intermediate → Advanced")
            case .advanced:
                print("✅ Already at Advanced level")
            }
            
            if oldLevel != learningProfile.spanishConfidenceLevel {
                learningProfile.successfulStrategies.append("Native-level fluency detected (\(fluencyScore)/\(maxScore))")
                saveProfile()
            }
        }
        // Score 6-7/10 = Above current level, gradual increase
        else if fluencyScore >= 6 && learningProfile.totalResponses >= 3 {
            let oldLevel = learningProfile.spanishConfidenceLevel
            switch learningProfile.spanishConfidenceLevel {
            case .beginner:
                learningProfile.spanishConfidenceLevel = .elementary
                print("📈 Above beginner level: Beginner → Elementary")
            case .elementary:
                learningProfile.spanishConfidenceLevel = .intermediate
                print("📈 Above elementary level: Elementary → Intermediate")
            case .intermediate:
                learningProfile.spanishConfidenceLevel = .advanced
                print("📈 Above intermediate level: Intermediate → Advanced")
            case .advanced:
                print("✅ Already at Advanced level")
            }
            
            if oldLevel != learningProfile.spanishConfidenceLevel {
                learningProfile.successfulStrategies.append("Progressing well (\(fluencyScore)/\(maxScore))")
                saveProfile()
            }
        }
        // Score 4-5/10 = At appropriate level
        else if fluencyScore >= 4 {
            print("✅ Appropriate level for \(learningProfile.spanishConfidenceLevel.rawValue)")
        }
        // Score 0-3/10 = May be struggling, but don't demote too quickly
        else {
            print("⚠️ May need more support (\(fluencyScore)/\(maxScore))")
        }
    }
    
    // MARK: - Profile Summary for Prompts
    
    func buildProfileSummary() -> String {
        var lines: [String] = []
        
        lines.append("• Learning style: \(learningProfile.formattedLearningStyle)")
        lines.append("• Spanish level: \(learningProfile.spanishConfidenceLevel.rawValue.capitalized)")
        lines.append("• \(learningProfile.spanishConfidenceLevel.spanishRatio)")
        
        if !learningProfile.topWeakAreas.isEmpty {
            let weakDisplay = learningProfile.topWeakAreas
                .compactMap { category -> String? in
                    MistakeCategory(rawValue: category)?.displayName
                }
                .joined(separator: ", ")
            lines.append("• Common struggles: \(weakDisplay)")
        }
        
        lines.append("• Correction style: \(getBestCorrectionStyle().promptInstruction)")
        lines.append("• Current engagement: \(learningProfile.engagementLevel.adaptationHint)")
        
        if !learningProfile.successfulStrategies.isEmpty {
            lines.append("• What works: \(learningProfile.successfulStrategies.prefix(3).joined(separator: ", "))")
        }
        
        if !learningProfile.failedStrategies.isEmpty {
            lines.append("• Avoid: \(learningProfile.failedStrategies.prefix(3).joined(separator: ", "))")
        }
        
        return lines.joined(separator: "\n")
    }
}

// MARK: - Preview Helpers

#if DEBUG
extension LearningProfile {
    static var preview: LearningProfile {
        var profile = LearningProfile()
        profile.commonMistakes = [
            MistakePattern(category: MistakeCategory.serEstar.rawValue, example: "soy cansado"),
            MistakePattern(category: MistakeCategory.genderAgreement.rawValue, example: "la problema")
        ]
        profile.learningStyle = .contextual
        profile.correctionPreference = .gentle
        profile.grammarWeaknesses = ["ser_estar", "verb_conjugation"]
        profile.successfulStrategies = ["Using cooking analogies", "Relating to her kids"]
        profile.failedStrategies = ["Long grammar explanations"]
        profile.spanishConfidenceLevel = .elementary
        profile.engagementLevel = .high
        profile.totalResponses = 47
        return profile
    }
}
#endif
