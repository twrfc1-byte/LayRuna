// AssistService.swift
// LayRuna — Client for the `ai-tutor` assist modes (end-game spec, phase 2).
// These replace the features that used to call api.openai.com directly with an embedded key:
// study tips, weekly report, storytelling (text + images), placement and translation.
// Contract: supabase/functions/ai-tutor/CONTRACT.md ("Phase 2: assist modes").

import Foundation
import Supabase

// MARK: - Models

nonisolated struct AssistStudyTip: Codable, Sendable {
    let title: String
    let content: String
    let action: String?
    let icon: String
    let color: String
}

nonisolated struct AssistWeeklyStats: Codable, Sendable {
    let wordsStudied: Int
    let lessonsCompleted: Int
    let gamesPlayed: Int
    let cafeSessions: Int
    let streakDays: Int
    let fluencyScore: Int
    let fluencyLevel: String
}

nonisolated struct AssistWeeklyReport: Codable, Sendable {
    let summary: String
    let highlights: [String]
    let focus: [String]
}

nonisolated struct AssistStorySegment: Codable, Sendable {
    let text: String
    let imagePrompt: String?
}

nonisolated struct AssistSpeakingEvaluation: Codable, Sendable {
    let wordAccuracy: Double
    let pronunciationScore: Double
    let feedback: String
}

nonisolated struct AssistScore: Codable, Sendable {
    let correct: Int
    let total: Int
}

nonisolated struct AssistPlacementResults: Codable, Sendable {
    let correct: Int
    let total: Int
    let easy: AssistScore?
    let medium: AssistScore?
    let hard: AssistScore?
}

nonisolated struct AssistPlacement: Codable, Sendable {
    let level: String
    let reason: String
}

/// Single-phrase flashcard translation (`translate` mode): `front` is base language, `back` target.
nonisolated struct AssistPhraseTranslation: Codable, Sendable {
    let front: String
    let back: String
    let note: String?
}

// MARK: - Service

@MainActor
final class AssistService {
    static let shared = AssistService()
    private init() {}

    private let timeout: TimeInterval = 40

    // MARK: Study tips

    private struct StudyTipsRequest: Encodable {
        let mode = "study_tips"
        let context: String
        let uiLang: String
        let languageName: String
    }
    private struct StudyTipsResponse: Decodable { let tips: [AssistStudyTip] }

    func studyTips(context: String, languageName: String) async throws -> [AssistStudyTip] {
        let res: StudyTipsResponse = try await call(StudyTipsRequest(
            context: String(context.prefix(4000)),
            uiLang: TutorBrainService.uiLang,
            languageName: languageName
        ))
        return res.tips
    }

    // MARK: Weekly report

    private struct WeeklyReportRequest: Encodable {
        let mode = "weekly_report"
        let uiLang: String
        let stats: AssistWeeklyStats
    }

    func weeklyReport(stats: AssistWeeklyStats) async throws -> AssistWeeklyReport {
        try await call(WeeklyReportRequest(uiLang: TutorBrainService.uiLang, stats: stats))
    }

    // MARK: Storytelling

    private struct StoryRequest: Encodable {
        let mode = "story"
        let category: String
        let targetLang: String
        let targetLanguageName: String
        let baseLanguageName: String
        let targetWords: [String]
        let characterName: String
        let interests: [String]
    }
    private struct StoryResponse: Decodable { let segments: [AssistStorySegment] }

    func story(
        category: String,
        targetLang: String,
        targetLanguageName: String,
        baseLanguageName: String,
        targetWords: [String],
        characterName: String,
        interests: [String]
    ) async throws -> [AssistStorySegment] {
        let res: StoryResponse = try await call(StoryRequest(
            category: category,
            targetLang: targetLang,
            targetLanguageName: targetLanguageName,
            baseLanguageName: baseLanguageName,
            targetWords: Array(targetWords.prefix(8)),
            characterName: characterName,
            interests: Array(interests.prefix(3))
        ))
        return res.segments
    }

    private struct ImageRequest: Encodable {
        let mode = "image"
        let prompt: String
    }
    private struct ImageResponse: Decodable { let b64: String }

    /// One story illustration (DALL·E 2, 256×256, Pro/Premium). Returns PNG data.
    func image(prompt: String) async throws -> Data {
        let res: ImageResponse = try await call(ImageRequest(prompt: String(prompt.prefix(1000))))
        guard let data = Data(base64Encoded: res.b64) else { throw TutorBrainService.BrainError.empty }
        return data
    }

    // MARK: Placement

    private struct EvaluateSpeakingRequest: Encodable {
        let mode = "evaluate_speaking"
        let expectedPhrase: String
        let transcript: String
        let targetLang: String
    }

    func evaluateSpeaking(expectedPhrase: String, transcript: String, languageCode: String) async throws -> AssistSpeakingEvaluation {
        try await call(EvaluateSpeakingRequest(
            expectedPhrase: expectedPhrase,
            transcript: transcript,
            targetLang: languageCode
        ))
    }

    private struct RefinePlacementRequest: Encodable {
        let mode = "refine_placement"
        let currentLevel: String
        let results: AssistPlacementResults
    }

    func refinePlacement(currentLevel: String, results: AssistPlacementResults) async throws -> AssistPlacement {
        try await call(RefinePlacementRequest(currentLevel: currentLevel, results: results))
    }

    // MARK: Translation

    private struct TranslateBatchRequest: Encodable {
        let mode = "translate"
        let texts: [String]
        let sourceLanguageName: String
        let targetLanguageName: String
        let kind: String?
    }
    private struct TranslateBatchResponse: Decodable { let translations: [String] }

    /// Plain translation between two named languages; order preserved. At most 40 texts per call.
    func translate(_ texts: [String], from sourceLanguageName: String, to targetLanguageName: String, kind: String? = nil) async throws -> [String] {
        guard !texts.isEmpty else { return [] }
        var out: [String] = []
        var index = 0
        while index < texts.count {
            let chunk = Array(texts[index..<min(index + 40, texts.count)])
            let res: TranslateBatchResponse = try await call(TranslateBatchRequest(
                texts: chunk,
                sourceLanguageName: sourceLanguageName,
                targetLanguageName: targetLanguageName,
                kind: kind
            ))
            guard res.translations.count == chunk.count else { throw TutorBrainService.BrainError.empty }
            out.append(contentsOf: res.translations)
            index += 40
        }
        return out
    }

    private struct TranslatePhraseRequest: Encodable {
        let mode = "translate"
        let text: String
        let baseLang: String
        let baseLanguageName: String
        let targetLang: String
        let targetLanguageName: String
        let region: String
    }

    /// A learner's own phrase as a flashcard (base `front`, native target `back`), current language pair.
    func translatePhrase(_ text: String) async throws -> AssistPhraseTranslation {
        let session = UserSession.shared
        return try await call(TranslatePhraseRequest(
            text: String(text.prefix(300)),
            baseLang: session.baseLanguage.shortCode,
            baseLanguageName: Self.plainName(session.baseLanguage.name),
            targetLang: session.targetLanguage.shortCode,
            targetLanguageName: Self.plainName(session.targetLanguage.name),
            region: session.targetLanguage.code
        ))
    }

    /// "Spanish (Spain)" → "Spanish" (the region travels separately).
    private static func plainName(_ name: String) -> String {
        name.replacingOccurrences(of: "\\s*\\(.*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: Transport (same as TutorBrainService.call)

    private func call<Body: Encodable, Response: Decodable>(_ body: Body) async throws -> Response {
        if LayRunaConfig.isOfflineModeEnabled {
            throw LayRunaAIError.generationFailed("Offline mode is enabled")
        }
        let token: String
        do {
            token = try await LayRunaSupabaseService.shared.client.auth.session.accessToken
        } catch {
            throw TutorBrainService.BrainError.notSignedIn
        }

        let url = LayRunaConfig.supabaseURL.appendingPathComponent("functions/v1/ai-tutor")
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(LayRunaConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw TutorBrainService.BrainError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        guard !data.isEmpty else { throw TutorBrainService.BrainError.empty }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? String, !err.isEmpty {
            throw TutorBrainService.BrainError.server(err)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}
