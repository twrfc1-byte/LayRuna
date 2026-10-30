//
//  LayRunaAIService.swift
//  LayRuna
//
//  Legacy AI gateway. Since end-game phase 2 it holds no OpenAI key: every call goes through the
//  `ai-tutor` edge function (AssistService / TutorBrainService). Methods are kept so existing
//  callers (Café, classroom lesson) keep compiling.
//

import Foundation
import Combine

// NOTE: Apple Intelligence / FoundationModels features are disabled
// This file provides placeholder implementations for future AI features

@MainActor
class LayRunaAIService: ObservableObject {
    static let shared = LayRunaAIService()
    
    @Published var isModelReady = false
    @Published var isGenerating = false
    
    init() {
        // Apple Intelligence not yet available in production
        isModelReady = false
    }
    
    // MARK: - Generic Chat & Translation Gateway
    
    /// Lightweight representation of a chat turn for generic chat calls.
    struct ChatTurn {
        let role: String   // "system", "user", "assistant"
        let content: String
    }
    
    /// Free-form chat with a caller-supplied system prompt.
    /// No longer available: the server deliberately has no open chat mode (it would be a free GPT
    /// proxy). Always throws, so callers use their local fallbacks; move them to a dedicated
    /// `ai-tutor` mode (e.g. `cafe_turn`, `lesson_plan`) instead.
    func chat(
        systemPrompt: String,
        turns: [ChatTurn],
        maxTokens: Int = 150,
        temperature: Double = 0.8,
        model: String? = nil
    ) async throws -> String {
        throw LayRunaAIError.modelNotAvailable
    }
    
    /// Evaluate speaking: word accuracy and pronunciation (from transcript vs expected). Returns 0-1 scores.
    func evaluateSpeaking(expectedPhrase: String, transcript: String, languageCode: String) async -> (wordAccuracy: Double, pronunciationScore: Double, feedback: String)? {
        do {
            let result = try await AssistService.shared.evaluateSpeaking(
                expectedPhrase: expectedPhrase,
                transcript: transcript,
                languageCode: languageCode
            )
            return (max(0, min(1, result.wordAccuracy)), max(0, min(1, result.pronunciationScore)), result.feedback)
        } catch {
            print("⚠️ AI speaking evaluation failed: \(error)")
            return nil
        }
    }
    
    // MARK: - Image generation (for Storytelling game: chain-link visuals to vocabulary)
    
    /// Generate one image from a text prompt (DALL·E 2 on the server, Pro/Premium).
    /// Returns decoded image data, or nil if the request fails or the plan doesn't include it.
    func generateImage(prompt: String) async -> Data? {
        guard !prompt.isEmpty else { return nil }
        do {
            return try await AssistService.shared.image(prompt: prompt)
        } catch {
            print("⚠️ generateImage failed: \(error)")
            return nil
        }
    }
    
    /// Generic translation helper used by feature code (e.g. Café).
    /// Returns a natural translation from `sourceLanguage` to `targetLanguage` (language names).
    func translate(
        text: String,
        from sourceLanguage: String,
        to targetLanguage: String
    ) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }
        guard let translated = try await AssistService.shared.translate(
            [trimmed],
            from: sourceLanguage,
            to: targetLanguage
        ).first, !translated.isEmpty else {
            throw LayRunaAIError.invalidResponse
        }
        return translated
    }
    
    /// Adapts a classroom lesson beat for speech.
    /// No server mode exists for this (the classroom lesson is moving to `lesson_plan`); always throws
    /// so the caller keeps the original text.
    func translateLessonInstructionForSpeech(
        text: String,
        baseLanguage: String,
        targetLanguage: String
    ) async throws -> String {
        throw LayRunaAIError.modelNotAvailable
    }
    
    // MARK: - Café Conversation Methods
    
    /// Legacy café reply. The Café uses `TutorBrainService.cafeTurn`; always throws.
    func generateCafeResponse(
        userMessage: String,
        conversationHistory: [CafeMessage],
        vocabularyWords: [VocabularyWord],
        tutorPersonality: TutorPersonality,
        studentName: String = "friend"
    ) async throws -> CafeTutorResponse {
        throw LayRunaAIError.modelNotAvailable
    }
    
    /// Legacy opening greeting for a café session (local, no AI).
    func generateCafeGreeting(
        tutorPersonality: TutorPersonality,
        studentName: String = "friend",
        sessionCount: Int = 1
    ) async throws -> CafeTutorResponse {
        let targetLang = UserSession.shared.targetLanguageName
        return CafeTutorResponse(
            text: "¡Hola! Welcome to the café! I'm \(tutorPersonality.displayName), and I'm so happy to practice \(targetLang) with you today. ¿Cómo estás?",
            mood: "happy",
            vocabularyUsed: [],
            correction: nil,
            shouldEndSession: false
        )
    }
    
    // MARK: - Original Apple Intelligence Methods (Unchanged)
    
    func generatePersonalizedDeck(
        topic: String,
        difficulty: String,
        personality: TutorPersonality,
        userLevel: String,
        previousMistakes: [String] = []
    ) async throws -> PersonalizedDeck {
        throw LayRunaAIError.modelNotAvailable
    }
    
    func analyzeUserPerformance(
        correctAnswers: Int,
        totalAnswers: Int,
        averageResponseTime: TimeInterval,
        strugglingConcepts: [String]
    ) async throws -> DifficultyAdjustment {
        throw LayRunaAIError.modelNotAvailable
    }
    
    func generateContextualHint(
        for card: StudyCard,
        userAnswer: String,
        personality: TutorPersonality
    ) async throws -> String {
        throw LayRunaAIError.modelNotAvailable
    }
}

// MARK: - Café Response Models

struct CafeTutorResponse: Codable {
    let text: String
    let mood: String
    let vocabularyUsed: [String]
    let correction: CafeCorrection?
    let shouldEndSession: Bool
    
    /// Convert mood string to TutorMood enum
    var tutorMood: TutorMood {
        switch mood.lowercased() {
        case "happy": return .happy
        case "thinking": return .thinking
        case "encouraging": return .encouraging
        case "listening": return .listening
        default: return .neutral
        }
    }
}


// MARK: - Original Data Models (Unchanged)

struct PersonalizedDeck: Codable {
    var title: String = ""
    var description: String = ""
    var cards: [PersonalizedCard] = []
    var estimatedMinutes: Int = 0
    var difficulty: Int = 1
}

struct PersonalizedCard: Codable {
    var frontText: String = ""
    var backText: String = ""
    var exampleSentence: String = ""
    var memoryAid: String = ""
    var difficulty: Int = 1
}

struct DifficultyAdjustment: Codable {
    var nextLevel: String = "beginner"
    var reinforceConcepts: [String] = []
    var pacingAdjustment: String = "maintain"
    var motivationMessage: String = "Keep going!"
    var confidenceScore: Int = 5
}

enum LayRunaAIError: Error, LocalizedError {
    case modelNotAvailable
    case generationFailed(String)
    case invalidResponse
    
    var errorDescription: String? {
        switch self {
        case .modelNotAvailable:
            return "AI features require API configuration"
        case .generationFailed(let message):
            return "Generation failed: \(message)"
        case .invalidResponse:
            return "Invalid response from AI service"
        }
    }
}

// MARK: - Extensions (Unchanged)

extension StudyCard {
    func toPersonalizedCard() -> PersonalizedCard {
        return PersonalizedCard(
            frontText: self.front,
            backText: self.back,
            exampleSentence: "Example: \(self.front)",
            memoryAid: "Remember: Focus on the key concept",
            difficulty: 5
        )
    }
}
