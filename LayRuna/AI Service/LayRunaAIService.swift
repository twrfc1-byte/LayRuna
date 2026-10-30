//
//  LayRunaAIService.swift
//  LayRuna
//
//  Legacy AI gateway. Since end-game phase 2 it holds no OpenAI key: every call goes through the
//  `ai-tutor` edge function (AssistService). What's left: speaking evaluation (placement)
//  and image generation (Storytelling game).
//

import Foundation
import Combine

@MainActor
class LayRunaAIService: ObservableObject {
    static let shared = LayRunaAIService()
    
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
}

// MARK: - Errors

enum LayRunaAIError: Error, LocalizedError {
    case generationFailed(String)
    
    var errorDescription: String? {
        switch self {
        case .generationFailed(let message):
            return "Generation failed: \(message)"
        }
    }
}
