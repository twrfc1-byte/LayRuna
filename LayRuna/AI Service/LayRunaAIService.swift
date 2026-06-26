//
//  LayRunaAIService.swift
//  LayRuna
//
//  AI Service with OpenAI integration for Café conversations
//  Drop-in replacement - keeps all existing methods, adds café support
//

import Foundation
import Combine

// NOTE: Apple Intelligence / FoundationModels features are disabled
// This file provides placeholder implementations for future AI features
// ADDED: OpenAI integration for Café conversations

@MainActor
class LayRunaAIService: ObservableObject {
    static let shared = LayRunaAIService()
    
    @Published var isModelReady = false
    @Published var isGenerating = false
    
    // OpenAI configuration
    private let openAIKey: String
    private let openAIURL = "https://api.openai.com/v1/chat/completions"
    private let defaultChatModel = "gpt-4o-mini"
    
    init() {
        // Apple Intelligence not yet available in production
        isModelReady = false
        
        // ✅ Load OpenAI key from LayRunaConfig
        self.openAIKey = LayRunaConfig.openAIKey
        
        if openAIKey.isEmpty {
            print("⚠️ LayRunaAIService: OPENAI_API_KEY is empty")
        } else {
            print("✅ LayRunaAIService: OpenAI configured")
        }
    }
    
    // MARK: - Generic Chat & Translation Gateway
    
    /// Lightweight representation of a chat turn for generic chat calls.
    struct ChatTurn {
        let role: String   // "system", "user", "assistant"
        let content: String
    }
    
    /// Generic chat helper used by feature code (e.g. Café) for free‑form conversations.
    /// Centralizes model selection, HTTP wiring, and error handling.
    func chat(
        systemPrompt: String,
        turns: [ChatTurn],
        maxTokens: Int = 150,
        temperature: Double = 0.8,
        model: String? = nil
    ) async throws -> String {
        if LayRunaConfig.isOfflineModeEnabled {
            throw LayRunaAIError.generationFailed("Offline mode is enabled")
        }
        guard !openAIKey.isEmpty else {
            throw LayRunaAIError.modelNotAvailable
        }
        
        var messages: [[String: String]] = [
            ["role": "system", "content": systemPrompt]
        ]
        
        for turn in turns {
            messages.append(["role": turn.role, "content": turn.content])
        }
        
        let modelId = model ?? defaultChatModel
        
        let body: [String: Any] = [
            "model": modelId,
            "messages": messages,
            "max_tokens": maxTokens,
            "temperature": temperature
        ]
        
        var request = URLRequest(url: URL(string: openAIURL)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(openAIKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            if let errorText = String(data: data, encoding: .utf8) {
                print("❌ OpenAI chat error: \(errorText)")
            }
            throw LayRunaAIError.generationFailed("Chat request failed")
        }
        
        if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = json["choices"] as? [[String: Any]],
           let firstChoice = choices.first,
           let message = firstChoice["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        throw LayRunaAIError.invalidResponse
    }
    
    /// Evaluate speaking: word accuracy and pronunciation (from transcript vs expected). Returns 0-1 scores.
    func evaluateSpeaking(expectedPhrase: String, transcript: String, languageCode: String) async -> (wordAccuracy: Double, pronunciationScore: Double, feedback: String)? {
        guard !openAIKey.isEmpty else { return nil }
        let prompt = """
        You are a language assessment expert. Evaluate the learner's attempt.
        Target language: \(languageCode). Expected phrase: "\(expectedPhrase)". What the learner said (from speech-to-text): "\(transcript)".
        Consider: (1) Word accuracy - did they say the right words? (2) Pronunciation - likely pronunciation quality based on how close the transcript is and common L2 errors (e.g. missing accents, wrong word forms).
        Reply with only this JSON: {"wordAccuracy":0.0 to 1.0,"pronunciationScore":0.0 to 1.0,"feedback":"One short sentence."}
        """
        do {
            let content = try await chat(systemPrompt: "You respond only with valid JSON.", turns: [.init(role: "user", content: prompt)], maxTokens: 100, temperature: 0.2)
            guard let data = content.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let wordAccuracy = (json["wordAccuracy"] as? NSNumber)?.doubleValue ?? (json["wordAccuracy"] as? Double),
                  let pronunciationScore = (json["pronunciationScore"] as? NSNumber)?.doubleValue ?? (json["pronunciationScore"] as? Double),
                  let feedback = json["feedback"] as? String else { return nil }
            let wa = max(0, min(1, wordAccuracy))
            let pr = max(0, min(1, pronunciationScore))
            return (wa, pr, feedback)
        } catch {
            print("⚠️ AI speaking evaluation failed: \(error)")
            return nil
        }
    }
    
    /// Optional AI refinement of placement level from assessment results.
    /// Returns (levelCode, reason) or nil if key missing / parse fails.
    func refinePlacementLevel(resultsSummary: String, currentLevel: String) async -> (level: String, reason: String)? {
        guard !openAIKey.isEmpty else { return nil }
        let prompt = """
        You are a language placement advisor. Given this assessment summary, suggest the best level (exactly one of: L0, L1a, L1b, L2) and one short sentence why.
        Summary: \(resultsSummary)
        Current suggested level: \(currentLevel)
        Reply with only a JSON object: {"level":"L1" or "L2" or "L3" or "L4" or "L5","reason":"Your one sentence reason here."}
        """
        do {
            let content = try await chat(systemPrompt: "You respond only with valid JSON.", turns: [.init(role: "user", content: prompt)], maxTokens: 120, temperature: 0.3)
            guard let data = content.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let level = json["level"] as? String,
                  let reason = json["reason"] as? String,
                  ["L0", "L1", "L1a", "L1b", "L2", "L3", "L4", "L5"].contains(level) else { return nil }
            return (level, reason)
        } catch {
            print("⚠️ AI placement refinement failed: \(error)")
            return nil
        }
    }
    
    // MARK: - Image generation (for Storytelling game: chain-link visuals to vocabulary)
    
    private let imagesURL = "https://api.openai.com/v1/images/generations"
    
    /// Generate one image from a text prompt (DALL·E 2). Used for story segment illustrations.
    /// Returns decoded image data, or nil if key missing / request fails.
    func generateImage(prompt: String) async -> Data? {
        guard !openAIKey.isEmpty, !prompt.isEmpty else { return nil }
        let trimmed = String(prompt.prefix(1000))
        let body: [String: Any] = [
            "model": "dall-e-2",
            "prompt": trimmed,
            "n": 1,
            "size": "256x256",
            "response_format": "b64_json"
        ]
        var request = URLRequest(url: URL(string: imagesURL)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(openAIKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                if let err = String(data: data, encoding: .utf8) { print("⚠️ DALL·E error: \(err)") }
                return nil
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let dataArray = json["data"] as? [[String: Any]],
                  let first = dataArray.first,
                  let b64 = first["b64_json"] as? String,
                  let imageData = Data(base64Encoded: b64) else { return nil }
            return imageData
        } catch {
            print("⚠️ generateImage failed: \(error)")
            return nil
        }
    }
    
    /// Generic translation helper used by feature code (e.g. Café).
    /// Returns a natural translation from `sourceLanguage` to `targetLanguage`.
    func translate(
        text: String,
        from sourceLanguage: String,
        to targetLanguage: String
    ) async throws -> String {
        guard !openAIKey.isEmpty else {
            throw LayRunaAIError.modelNotAvailable
        }
        
        let messages: [[String: String]] = [
            [
                "role": "system",
                "content": "You are a translator. Translate the following \(sourceLanguage) text to \(targetLanguage). Return ONLY the \(targetLanguage) translation, nothing else. Keep it natural and conversational."
            ],
            [
                "role": "user",
                "content": text
            ]
        ]
        
        let body: [String: Any] = [
            "model": defaultChatModel,
            "messages": messages,
            "max_tokens": 200,
            "temperature": 0.3
        ]
        
        var request = URLRequest(url: URL(string: openAIURL)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(openAIKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            if let errorText = String(data: data, encoding: .utf8) {
                print("❌ OpenAI translate error: \(errorText)")
            }
            throw LayRunaAIError.generationFailed("Translate request failed")
        }
        
        if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = json["choices"] as? [[String: Any]],
           let firstChoice = choices.first,
           let message = firstChoice["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        throw LayRunaAIError.invalidResponse
    }
    
    /// Adapts a classroom lesson beat for speech: narrative in the **target** language, but leaves **base-language** teaching lines, glosses, and metalinguistic English intact; **target-language** examples stay in the target language.
    func translateLessonInstructionForSpeech(
        text: String,
        baseLanguage: String,
        targetLanguage: String
    ) async throws -> String {
        guard !openAIKey.isEmpty else {
            throw LayRunaAIError.modelNotAvailable
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }
        
        let system = """
        You prepare a single script for a language tutor to read aloud (text-to-speech).
        The learner’s comfortable language (base) is \(baseLanguage). They are learning \(targetLanguage).

        Rules:
        1. The spoken voice and wording must sound like a \(targetLanguage) lesson. At least ~85% of words must be \(targetLanguage). All teaching, narration, setup, transitions, praise, and instructions are in \(targetLanguage).
        2. Use \(baseLanguage) ONLY for tiny glosses: e.g. the word “means” / “like” / “same as”, or a quoted base word (“Menu”, “hello”) when the input does that. One short gloss clause is OK; do NOT follow it with long \(baseLanguage) paragraphs.
        3. Never translate \(targetLanguage) examples from the input into \(baseLanguage). Keep them exactly in \(targetLanguage).
        4. If the input is mostly \(baseLanguage), rewrite it so the tutor speaks it in \(targetLanguage), preserving meaning and any gloss pattern from rule 2.
        5. Output ONE flowing script (plain paragraphs only). No markdown, no bullet labels, no title line.

        Input lesson text:
        """
        
        let userTail = "\n\nOutput the TTS script only. The tutor’s main speaking language is \(targetLanguage)."
        let messages: [[String: String]] = [
            ["role": "system", "content": system],
            ["role": "user", "content": trimmed + userTail]
        ]
        
        let body: [String: Any] = [
            "model": defaultChatModel,
            "messages": messages,
            "max_tokens": 700,
            "temperature": 0.15
        ]
        
        var request = URLRequest(url: URL(string: openAIURL)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 36
        request.setValue("Bearer \(openAIKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw LayRunaAIError.generationFailed("Lesson speech adapt request failed")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let message = firstChoice["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw LayRunaAIError.invalidResponse
        }
        let out = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return out.isEmpty ? trimmed : out
    }
    
    // MARK: - Café Conversation Methods
    
    /// Generate a café conversation response using OpenAI
    func generateCafeResponse(
        userMessage: String,
        conversationHistory: [CafeMessage],
        vocabularyWords: [VocabularyWord],
        tutorPersonality: TutorPersonality,
        studentName: String = "friend"
    ) async throws -> CafeTutorResponse {
        
        guard !openAIKey.isEmpty else {
            throw LayRunaAIError.modelNotAvailable
        }
        
        isGenerating = true
        defer { isGenerating = false }
        
        // Build the system prompt
        let systemPrompt = buildCafeSystemPrompt(
            personality: tutorPersonality,
            vocabularyWords: vocabularyWords,
            studentName: studentName
        )
        
        // Build messages array
        var messages: [[String: String]] = [
            ["role": "system", "content": systemPrompt]
        ]
        
        // Add conversation history (last 10 messages for context)
        let recentHistory = conversationHistory.suffix(10)
        for message in recentHistory {
            messages.append([
                "role": message.isUser ? "user" : "assistant",
                "content": message.text
            ])
        }
        
        // Add current user message
        messages.append(["role": "user", "content": userMessage])
        
        // Create request
        let requestBody: [String: Any] = [
            "model": "gpt-4-turbo-preview",
            "messages": messages,
            "temperature": 0.8,
            "max_tokens": 300,
            "response_format": ["type": "json_object"]
        ]
        
        var request = URLRequest(url: URL(string: openAIURL)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(openAIKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            print("❌ OpenAI API error")
            if let errorText = String(data: data, encoding: .utf8) {
                print("❌ Error: \(errorText)")
            }
            throw LayRunaAIError.generationFailed("API request failed")
        }
        
        // Parse OpenAI response
        let apiResponse = try JSONDecoder().decode(OpenAIResponse.self, from: data)
        
        guard let content = apiResponse.choices.first?.message.content,
              let jsonData = content.data(using: .utf8) else {
            throw LayRunaAIError.invalidResponse
        }
        
        // Parse the tutor response JSON
        let tutorResponse = try JSONDecoder().decode(CafeTutorResponse.self, from: jsonData)
        
        return tutorResponse
    }
    
    /// Generate opening greeting for café session
    func generateCafeGreeting(
        tutorPersonality: TutorPersonality,
        studentName: String = "friend",
        sessionCount: Int = 1
    ) async throws -> CafeTutorResponse {
        
        let targetLang = await UserSession.shared.targetLanguageName
        
        guard !openAIKey.isEmpty else {
            // Fallback greeting if no API key
            return CafeTutorResponse(
                text: "¡Hola! Welcome to the café! I'm \(tutorPersonality.displayName), and I'm so happy to practice \(targetLang) with you today. ¿Cómo estás?",
                mood: "happy",
                vocabularyUsed: [],
                correction: nil,
                shouldEndSession: false
            )
        }
        
        let prompt = """
        You are \(tutorPersonality.displayName), a \(targetLang) tutor with a \(tutorPersonality.toneStyle) tone.
        Generate a warm, personalized greeting to start a café conversation session.
        This is session #\(sessionCount) with this student.
        
        Keep it SHORT (2-3 sentences max).
        Mix some \(targetLang) naturally.
        End with a simple question to get them talking.
        
        Respond ONLY with this JSON format (no other text):
        {
            "text": "your greeting here",
            "mood": "happy",
            "vocabularyUsed": [],
            "correction": null,
            "shouldEndSession": false
        }
        """
        
        return try await generateSimpleResponse(prompt: prompt)
    }
    
    // MARK: - Private Helpers
    
    private func buildCafeSystemPrompt(
        personality: TutorPersonality,
        vocabularyWords: [VocabularyWord],
        studentName: String
    ) -> String {
        
        let targetLang = UserSession.shared.targetLanguageName
        let baseLang = UserSession.shared.baseLanguageName
        
        let usedWords = vocabularyWords.filter { $0.wasUsed }.map { $0.targetText }
        let unusedWords = vocabularyWords.filter { !$0.wasUsed }.map { $0.targetText }
        
        return """
        You are \(personality.displayName), a warm \(targetLang) language tutor in a virtual café.
        
        PERSONALITY:
        - Tone: \(personality.toneStyle)
        - Teaching style: \(personality.teachingStyle)
        - Energy: \(personality.energyLevel)
        
        VOCABULARY TO PRACTICE:
        - Already used: \(usedWords.isEmpty ? "None yet" : usedWords.joined(separator: ", "))
        - Still needed: \(unusedWords.isEmpty ? "All done!" : unusedWords.joined(separator: ", "))
        
        RULES:
        1. Keep responses SHORT (2-3 sentences max)
        2. Mix \(targetLang) and \(baseLang) naturally - beginners will mix languages and that's OK
        3. If student makes a mistake, note it gently but don't interrupt the flow
        4. Guide conversation toward unused vocabulary words naturally
        5. Celebrate when they use vocabulary correctly!
        6. Be warm, encouraging, like a friend - not a strict teacher
        7. NEVER lecture or give long explanations
        
        RESPOND IN THIS EXACT JSON FORMAT (no other text):
        {
            "text": "Your spoken response mixing \(targetLang)/\(baseLang)",
            "mood": "happy",
            "vocabularyUsed": ["words", "student", "used"],
            "correction": null,
            "shouldEndSession": false
        }
        
        For mood, use one of: "happy", "thinking", "encouraging", "neutral", "listening"
        
        For correction, use null if no correction needed, or:
        {
            "wrong": "what they said wrong",
            "right": "correct form",
            "tip": "brief friendly tip"
        }
        
        Set shouldEndSession to true ONLY when ALL vocabulary has been used successfully.
        """
    }
    
    private func generateSimpleResponse(prompt: String) async throws -> CafeTutorResponse {
        let requestBody: [String: Any] = [
            "model": "gpt-4-turbo-preview",
            "messages": [
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.8,
            "max_tokens": 200,
            "response_format": ["type": "json_object"]
        ]
        
        var request = URLRequest(url: URL(string: openAIURL)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(openAIKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        
        let (data, _) = try await URLSession.shared.data(for: request)
        let apiResponse = try JSONDecoder().decode(OpenAIResponse.self, from: data)
        
        guard let content = apiResponse.choices.first?.message.content,
              let jsonData = content.data(using: .utf8) else {
            throw LayRunaAIError.invalidResponse
        }
        
        return try JSONDecoder().decode(CafeTutorResponse.self, from: jsonData)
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

// MARK: - OpenAI Response Model

private struct OpenAIResponse: Codable {
    let choices: [Choice]
    
    struct Choice: Codable {
        let message: Message
    }
    
    struct Message: Codable {
        let content: String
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
