// TutorBrainService.swift
// LayRuna — Client for the shared tutor brain (`ai-tutor` v2 Edge Function).
// Contract: supabase/functions/ai-tutor/CONTRACT.md. Web (web/src/lib/brain.ts) and iOS call the
// same modes so the tutor behaves identically everywhere.

import Foundation
import Supabase

// MARK: - Arbitrary JSON (used to round-trip learner_profiles.profile without losing fields)

nonisolated enum BrainJSON: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: BrainJSON])
    case array([BrainJSON])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let n = try? c.decode(Double.self) { self = .number(n); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([BrainJSON].self) { self = .array(a); return }
        if let o = try? c.decode([String: BrainJSON].self) { self = .object(o); return }
        self = .null
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    var objectValue: [String: BrainJSON]? { if case .object(let o) = self { return o }; return nil }
    var arrayValue: [BrainJSON]? { if case .array(let a) = self { return a }; return nil }
    var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
}

// MARK: - Shared request fields

nonisolated struct BrainCard: Codable, Sendable, Hashable {
    let id: String
    let front: String
    let back: String
}

nonisolated struct BrainTutorRef: Codable, Sendable {
    let id: String
    let name: String
}

nonisolated struct BrainShared: Codable, Sendable {
    let layerCode: String
    let baseLang: String
    let baseLanguageName: String
    let targetLang: String
    let targetLanguageName: String
    let region: String
    let uiLang: String
    let tutor: BrainTutorRef
    let cards: [BrainCard]
}

// MARK: - Lesson models

nonisolated struct BrainPair: Codable, Sendable, Hashable {
    let target: String
    let base: String
}

nonisolated struct BrainPhrase: Codable, Sendable, Hashable {
    let target: String
    let base: String
    let cardId: String?
    let note: String?
}

nonisolated struct BrainTeach: Codable, Sendable {
    let text: String
    let phrases: [BrainPhrase]?
    let culture: String?
    /// Reviewed everyday phrases the deck doesn't cover. Shown, never graded.
    let extras: [BrainPair]?
}

/// One check. `kind` is "choose" (options + correctIndex) or "produce" (expected answers).
nonisolated struct BrainCheck: Codable, Sendable, Equatable {
    var kind: String
    var prompt: String
    var options: [String]?
    var correctIndex: Int?
    var explanation: String?
    var expected: [String]?
    var hint: String?

    var isChoose: Bool { kind == "choose" }
    var isProduce: Bool { kind == "produce" }

    /// A check the client can actually run (guards against malformed server data).
    var isUsable: Bool {
        if isChoose {
            guard let opts = options, let idx = correctIndex else { return false }
            return opts.count >= 2 && idx >= 0 && idx < opts.count
        }
        if isProduce {
            return !(expected ?? []).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.isEmpty
        }
        return false
    }

    /// Best answer to show after the learner misses the check.
    var correctAnswerText: String {
        if isChoose, let opts = options, let idx = correctIndex, idx >= 0, idx < opts.count { return opts[idx] }
        return expected?.first ?? ""
    }
}

nonisolated struct BrainLessonStage: Codable, Sendable {
    let id: String
    let title: String
    let teach: BrainTeach
    let checks: [BrainCheck]
}

nonisolated struct BrainLessonPlan: Codable, Sendable {
    let layerCode: String?
    let title: String
    let immersion: Double?
    let intro: String?
    let stages: [BrainLessonStage]
    let recap: [BrainPair]?
}

nonisolated struct BrainReteach: Codable, Sendable {
    let text: String
    let example: BrainPair?
    let check: BrainCheck?
}

nonisolated struct BrainCheckResult: Codable, Sendable {
    let correct: Bool
    let score: Double?
    let feedback: String?
    let corrected: String?
}

// MARK: - Café models

nonisolated struct BrainCorrection: Codable, Sendable, Hashable {
    let wrong: String?
    let right: String?
    let tip: String?
}

nonisolated struct BrainChatMessage: Codable, Sendable {
    let role: String   // "user" | "assistant"
    let content: String
}

nonisolated struct BrainCafeTurn: Codable, Sendable {
    let reply: String
    let translation: String?
    let corrections: [BrainCorrection]?
    let coachTip: String?
    /// Phase 3: how locals would naturally say it (colloquial / regional), shown as a tip card.
    let localTip: String?
    let suggestions: [String]?
    let stageComplete: Bool?
    let nextStageIndex: Int?
    let sceneOver: Bool?
    let stageTitle: String?
    /// Phase 1: the scene's key phrases (Café completion) and the cumulative ids said so far.
    let keyPhrases: [BrainKeyPhrase]?
    let keySaid: [String]?
}

/// One key phrase of the Café scene (CONTRACT Phase 1: `keyPhrases`).
nonisolated struct BrainKeyPhrase: Codable, Sendable, Hashable {
    let cardId: String
    let target: String
    let base: String?
    let said: Bool?
}

nonisolated struct BrainScenarioStage: Codable, Sendable {
    let id: String
    let title: String
}

nonisolated struct BrainScenario: Codable, Sendable {
    let layerCode: String?
    let kind: String?
    let title: String
    let summary: String?
    let stages: [BrainScenarioStage]
}

// MARK: - Profile update events

nonisolated struct BrainCheckCounts: Codable, Sendable {
    var firstTry: Int = 0
    var afterReteach: Int = 0
    var failed: Int = 0
}

nonisolated struct BrainMistake: Codable, Sendable {
    let expected: String
    let said: String
}

nonisolated struct BrainInputs: Codable, Sendable {
    var spoken: Int = 0
    var typed: Int = 0
}

nonisolated struct BrainSessionEvents: Codable, Sendable {
    var durationSec: Int
    var stagesCompleted: Int
    var stagesTotal: Int
    var checks: BrainCheckCounts?
    var retaughtStages: [String]?
    var mistakes: [BrainMistake]
    var inputs: BrainInputs
    var learnerLines: [String]?
    var reteachHelped: Bool?
}

// MARK: - Learner profile (display model)

nonisolated struct BrainInsight: Identifiable, Sendable, Hashable {
    var id: String
    var text: String
    var lang: String?
    var kind: String
    var edited: Bool

    static let kindsInOrder = ["style", "strength", "struggle", "interest", "pace"]
}

// MARK: - Local answer matching

/// Local, offline word-match for "produce" answers (same normalisation + Levenshtein approach as the
/// Whisper pronunciation scorer). The server's `check_answer` is only called when this is inconclusive.
nonisolated enum BrainAnswerMatcher {
    enum Verdict { case correct, wrong, inconclusive }

    static func normalize(_ text: String) -> String {
        var result = text.lowercased()
        result = result.components(separatedBy: CharacterSet.punctuationCharacters).joined()
        result = result.components(separatedBy: CharacterSet.symbols).joined()
        result = result.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        result = result.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return result.trimmingCharacters(in: .whitespaces)
    }

    /// Splits card-style alternates ("Perdón/Disculpa | Lo siento") into separate answers.
    static func alternates(_ expected: [String]) -> [String] {
        expected
            .flatMap { $0.components(separatedBy: CharacterSet(charactersIn: "/|")) }
            .map { $0.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func levenshtein(_ s1: String, _ s2: String) -> Int {
        let a = Array(s1), b = Array(s2)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = a[i - 1] == b[j - 1] ? prev[j - 1] : min(prev[j - 1], prev[j], cur[j - 1]) + 1
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    /// Best similarity (0–1) of `answer` against any acceptable answer.
    static func bestScore(answer: String, expected: [String]) -> Double {
        let said = normalize(answer)
        guard !said.isEmpty else { return 0 }
        var best = 0.0
        for alt in alternates(expected) {
            let exp = normalize(alt)
            guard !exp.isEmpty else { continue }
            if exp == said || said.contains(exp) { return 1 }
            let charSim = 1.0 - Double(levenshtein(exp, said)) / Double(max(exp.count, said.count, 1))
            let expWords = Set(exp.split(separator: " ").map(String.init))
            let saidWords = Set(said.split(separator: " ").map(String.init))
            let wordRatio = expWords.isEmpty ? 0 : Double(expWords.intersection(saidWords).count) / Double(expWords.count)
            best = max(best, max(charSim, wordRatio * 0.5 + charSim * 0.5))
        }
        return best
    }

    static func verdict(answer: String, expected: [String]) -> Verdict {
        let said = normalize(answer)
        if said.isEmpty { return .wrong }
        let score = bestScore(answer: answer, expected: expected)
        if score >= 0.88 { return .correct }
        // Never mark an answer wrong locally: a native colloquial answer ("¿Me pones una caña?") can
        // share no words with the deck's. Anything that isn't clearly right goes to `check_answer`.
        return .inconclusive
    }
}

// MARK: - Service

@MainActor
final class TutorBrainService {
    static let shared = TutorBrainService()
    private init() {}

    enum BrainError: LocalizedError {
        case notSignedIn
        case http(Int, String)
        case server(String)
        case empty

        var errorDescription: String? {
            switch self {
            case .notSignedIn: return "Not signed in"
            case .http(let code, let body): return "HTTP \(code): \(body.prefix(200))"
            case .server(let msg): return msg
            case .empty: return "Empty response"
            }
        }
    }

    static let uiLanguages = ["en", "es", "ca", "fr", "de", "it", "pt", "ja", "ko", "zh"]
    private let timeout: TimeInterval = 30

    // MARK: Tutor / language helpers

    /// Friendly avatar name for a personality id (same mapping as the Café and web app).
    static func tutorName(for personalityId: String) -> String {
        switch personalityId {
        case "friendly": return "Sofia"
        case "direct": return "George"
        case "playful": return "Kayla"
        case "calm": return "Claudia"
        case "business": return "Fred"
        default: return "Sofia"
        }
    }

    static var activeTutorName: String { tutorName(for: UserSession.shared.activeTutor.id) }

    /// "Spanish (Spain)" → "Spanish" (the region travels separately as `region`).
    private static func plainName(_ name: String) -> String {
        name.replacingOccurrences(of: "\\s*\\(.*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static var uiLang: String {
        let lang = String(LocalizationService.shared.currentLanguage.prefix(2)).lowercased()
        return uiLanguages.contains(lang) ? lang : "en"
    }

    func sharedFields(layerCode: String, cards: [BrainCard]) -> BrainShared {
        let session = UserSession.shared
        let tutorId = session.activeTutor.id
        return BrainShared(
            layerCode: layerCode.lowercased(),
            baseLang: session.baseLanguage.shortCode,
            baseLanguageName: Self.plainName(session.baseLanguage.name),
            targetLang: session.targetLanguage.shortCode,
            targetLanguageName: Self.plainName(session.targetLanguage.name),
            region: session.targetLanguage.code,
            uiLang: Self.uiLang,
            tutor: BrainTutorRef(id: tutorId, name: Self.tutorName(for: tutorId)),
            cards: Array(cards.prefix(40))
        )
    }

    /// The layer's deck (≤ 40 cards) for the current language pair; falls back to the bundled curriculum cards.
    func cardsForLayer(_ layer: Layer) async -> [BrainCard] {
        let session = UserSession.shared
        do {
            let cards = try await DeckRepository.shared.fetchCardsForLayer(
                layerCode: layer.code,
                targetLanguageCode: session.targetLanguage.shortCode,
                baseLanguageCode: session.baseLanguage.shortCode
            )
            if !cards.isEmpty {
                return cards.prefix(40).map { BrainCard(id: $0.id.uuidString, front: $0.front, back: $0.back) }
            }
        } catch {
            print("⚠️ TutorBrain: deck fetch failed for \(layer.code): \(error)")
        }
        let fallback = TutorLessonEligibility.layerWithVocabulary(layer).flashcards
        return fallback.prefix(40).map { BrainCard(id: $0.id.uuidString, front: $0.baseText, back: $0.targetText) }
    }

    // MARK: Modes

    func scenario(layerCode: String) async throws -> BrainScenario {
        struct Body: Encodable { let mode = "scenario"; let layerCode: String; let uiLang: String }
        return try await call(Body(layerCode: layerCode.lowercased(), uiLang: Self.uiLang))
    }

    func lessonPlan(_ shared: BrainShared) async throws -> BrainLessonPlan {
        try await call(ModeBody(mode: "lesson_plan", shared: shared, extra: EmptyExtra()))
    }

    func reteach(_ shared: BrainShared, stageId: String, check: BrainCheck, learnerAnswer: String) async throws -> BrainReteach {
        struct Extra: Encodable { let stageId: String; let check: BrainCheck; let learnerAnswer: String }
        return try await call(ModeBody(
            mode: "lesson_reteach",
            shared: shared,
            extra: Extra(stageId: stageId, check: check, learnerAnswer: learnerAnswer)
        ))
    }

    func checkAnswer(prompt: String, expected: [String], learnerAnswer: String) async throws -> BrainCheckResult {
        struct Body: Encodable {
            let mode = "check_answer"
            let targetLang: String
            let baseLang: String
            let prompt: String
            let expected: [String]
            let learnerAnswer: String
            /// Dialect (e.g. "es-ES"), so local colloquial answers are accepted.
            let region: String
        }
        let s = UserSession.shared
        return try await call(Body(
            targetLang: s.targetLanguage.shortCode,
            baseLang: s.baseLanguage.shortCode,
            prompt: prompt,
            expected: expected,
            learnerAnswer: learnerAnswer,
            region: s.targetLanguage.code
        ))
    }

    /// `keySaid`: card ids of the key phrases already said this session (cumulative; nil = omitted).
    func cafeTurn(_ shared: BrainShared, stageIndex: Int, messages: [BrainChatMessage], usedWords: [String], keySaid: [String]? = nil) async throws -> BrainCafeTurn {
        struct Extra: Encodable { let stageIndex: Int; let messages: [BrainChatMessage]; let usedWords: [String]; let keySaid: [String]? }
        return try await call(ModeBody(
            mode: "cafe_turn",
            shared: shared,
            extra: Extra(stageIndex: stageIndex, messages: Array(messages.suffix(16)), usedWords: usedWords, keySaid: keySaid)
        ))
    }

    /// Fire-and-forget friendly: never throws; returns nil on failure.
    @discardableResult
    func profileUpdate(source: String, layerCode: String, events: BrainSessionEvents) async -> Bool {
        struct Body: Encodable {
            let mode = "profile_update"
            let source: String
            let layerCode: String
            let baseLang: String
            let targetLang: String
            let events: BrainSessionEvents
        }
        struct Response: Decodable { let profile: BrainJSON? }
        let s = UserSession.shared
        do {
            let _: Response = try await call(Body(
                source: source,
                layerCode: layerCode.lowercased(),
                baseLang: s.baseLanguage.shortCode,
                targetLang: s.targetLanguage.shortCode,
                events: events
            ))
            print("🧠 TutorBrain: profile_update(\(source)) ok")
            return true
        } catch {
            print("⚠️ TutorBrain: profile_update(\(source)) failed: \(error)")
            return false
        }
    }

    // MARK: learner_profiles (direct table access, RLS owner policies)

    private struct ProfileRow: Codable {
        let profile: BrainJSON?
    }

    private struct ProfileUpsert: Encodable {
        let user_id: String
        let profile: BrainJSON
        let updated_at: String
    }

    private func currentUserId() async throws -> String {
        do {
            let session = try await LayRunaSupabaseService.shared.client.auth.session
            return session.user.id.uuidString
        } catch {
            throw BrainError.notSignedIn
        }
    }

    /// The raw profile object (empty object when the learner has no row yet).
    func loadLearnerProfile() async throws -> [String: BrainJSON] {
        let uid = try await currentUserId()
        let rows: [ProfileRow] = try await LayRunaSupabaseService.shared.client
            .from("learner_profiles")
            .select("profile")
            .eq("user_id", value: uid)
            .limit(1)
            .execute()
            .value
        return rows.first?.profile?.objectValue ?? [:]
    }

    func saveLearnerProfile(_ profile: [String: BrainJSON]) async throws {
        let uid = try await currentUserId()
        try await LayRunaSupabaseService.shared.client
            .from("learner_profiles")
            .upsert(
                ProfileUpsert(user_id: uid, profile: .object(profile), updated_at: ISO8601DateFormatter().string(from: Date())),
                onConflict: "user_id"
            )
            .execute()
    }

    func resetLearnerProfile() async throws {
        let uid = try await currentUserId()
        try await LayRunaSupabaseService.shared.client
            .from("learner_profiles")
            .delete()
            .eq("user_id", value: uid)
            .execute()
    }

    static func insights(from profile: [String: BrainJSON]) -> [BrainInsight] {
        let raw = profile["insights"]?.arrayValue ?? []
        return raw.enumerated().compactMap { idx, item in
            guard let o = item.objectValue, let text = o["text"]?.stringValue,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return BrainInsight(
                id: o["id"]?.stringValue ?? "i\(idx)",
                text: text,
                lang: o["lang"]?.stringValue,
                kind: o["kind"]?.stringValue ?? "style",
                edited: o["edited"]?.boolValue ?? false
            )
        }
    }

    static func interests(from profile: [String: BrainJSON]) -> [String] {
        (profile["interests"]?.arrayValue ?? []).compactMap { $0.stringValue }
    }

    /// Writes insights back, preserving any extra fields the server stored on each insight.
    static func applying(insights: [BrainInsight], interests: [String], to profile: [String: BrainJSON]) -> [String: BrainJSON] {
        var out = profile
        var originals: [String: [String: BrainJSON]] = [:]
        for item in profile["insights"]?.arrayValue ?? [] {
            if let o = item.objectValue, let id = o["id"]?.stringValue { originals[id] = o }
        }
        out["insights"] = .array(insights.map { ins in
            var o = originals[ins.id] ?? [:]
            o["id"] = .string(ins.id)
            o["text"] = .string(ins.text)
            o["kind"] = .string(ins.kind)
            if let lang = ins.lang { o["lang"] = .string(lang) }
            if ins.edited { o["edited"] = .bool(true) }
            return .object(o)
        })
        out["interests"] = .array(interests.map { .string($0) })
        return out
    }

    // MARK: Transport

    private struct EmptyExtra: Encodable {}

    /// Encodes `mode` + shared fields + mode-specific fields into ONE flat JSON object.
    private struct ModeBody<Extra: Encodable>: Encodable {
        let mode: String
        let shared: BrainShared
        let extra: Extra

        private enum ModeKey: String, CodingKey { case mode }

        func encode(to encoder: Encoder) throws {
            try shared.encode(to: encoder)
            try extra.encode(to: encoder)
            var c = encoder.container(keyedBy: ModeKey.self)
            try c.encode(mode, forKey: .mode)
        }
    }

    private func call<Body: Encodable, Response: Decodable>(_ body: Body) async throws -> Response {
        let token: String
        do {
            token = try await LayRunaSupabaseService.shared.client.auth.session.accessToken
        } catch {
            throw BrainError.notSignedIn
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
            throw BrainError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        guard !data.isEmpty else { throw BrainError.empty }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? String, !err.isEmpty {
            throw BrainError.server(err)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}
