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
    
}

enum CorrectionTiming: String, Codable {
    case immediate     // Correct right away
    case afterResponse // Let them finish, then correct
    case endOfSession  // Summarize mistakes at the end
}

enum EngagementLevel: String, Codable {
    case high, medium, low, frustrated
    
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
    
}

enum ConfidenceLevel: String, Codable {
    case beginner, elementary, intermediate, advanced
    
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
    
}

// MARK: - TutorIntelligenceService

@MainActor
class TutorIntelligenceService: ObservableObject {
    static let shared = TutorIntelligenceService()
    
    @Published var learningProfile = LearningProfile()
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
