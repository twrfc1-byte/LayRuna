//
//  SpeechService.swift
//  LayRuna — end-game core (docs/END_GAME_SPEC.md §1 #10–11)
//
//  Turns one learner Utterance into text, plus an honest pronunciation score when the plan includes
//  it (Pro/Premium). Azure Speech is used through a short-lived token from the `speech-token` edge
//  function — the Azure key never reaches the app. Until Azure is configured on the server the
//  `ai-tutor` Whisper transcription is used instead (text only, no score).
//
//  Honest by design: what the learner said always comes from an unbiased recognition. A reference
//  text is only used, in a separate parallel request, to score pronunciation.
//

import Foundation
import Supabase

nonisolated struct PronunciationScore: Sendable, Equatable {
    struct Word: Sendable, Equatable {
        let word: String
        let accuracy: Double      // 0–100
        let error: String?        // nil, "Mispronunciation", "Omission", "Insertion"
    }
    let overall: Double           // 0–100 (PronScore)
    let accuracy: Double
    let fluency: Double
    let completeness: Double
    let words: [Word]
    /// Words worth coaching (scored below 60 or flagged).
    var weakWords: [Word] { words.filter { $0.accuracy < 60 || ($0.error != nil && $0.error != "None") } }
}

nonisolated struct SpeechResult: Sendable {
    /// What was said, as spoken words ("quiero un mesa para tres") — use for answer matching.
    let text: String
    /// Formatted for captions ("Quiero un mesa para 3.").
    var display: String
    let pronunciation: PronunciationScore?

    init(text: String, display: String? = nil, pronunciation: PronunciationScore?) {
        self.text = text
        self.display = display ?? text
        self.pronunciation = pronunciation
    }
}

enum SpeechError: LocalizedError {
    case notSignedIn
    case unavailable(String)   // network/server problem — the UI shows "reconnecting" and retries
    case nothingHeard

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Not signed in"
        case .unavailable(let d): return "Speech unavailable: \(d)"
        case .nothingHeard: return "Nothing was heard"
        }
    }
}

@MainActor
final class SpeechService {
    static let shared = SpeechService()

    private struct Token { let token: String; let region: String; let pronunciation: Bool; let expires: Date }
    private var token: Token?
    private var azureConfigured = true

    private init() {}

    /// Recognises one turn. `locale` is the language being spoken (e.g. "es-ES"). `reference`, when
    /// given, is the phrase the learner is practising — used ONLY to score pronunciation.
    func recognize(_ utterance: Utterance, locale: String, reference: String? = nil) async throws -> SpeechResult {
        guard utterance.duration >= 0.3 else { throw SpeechError.nothingHeard }
        if azureConfigured, let t = try await currentToken() {
            guard t.pronunciation, let reference, !reference.isEmpty else {
                return try await azureRecognize(utterance, locale: locale, reference: nil, token: t)
            }
            // Azure biases its transcript towards the reference text when scoring pronunciation
            // (tested: "Quiero un mesa" came back as "Quiero una mesa"). So the words come from a
            // plain, unbiased recognition and only the scores from the scored one.
            async let plain = azureRecognize(utterance, locale: locale, reference: nil, token: t)
            async let scored = try? azureRecognize(utterance, locale: locale, reference: reference, token: t)
            let (text, score) = try await (plain, scored)
            return SpeechResult(text: text.text, display: text.display, pronunciation: score?.pronunciation)
        }
        return try await whisperFallback(utterance, locale: locale)
    }

    // MARK: Azure

    private func currentToken() async throws -> Token? {
        if let t = token, t.expires > Date().addingTimeInterval(30) { return t }
        let (status, obj) = try await post("speech-token", json: [:])
        if status == 503, (obj?["code"] as? String) == "not_configured" {
            azureConfigured = false
            print("ℹ️ SpeechService: Azure not configured on the server — using Whisper")
            return nil
        }
        guard (200..<300).contains(status), let tok = obj?["token"] as? String, let region = obj?["region"] as? String else {
            throw SpeechError.unavailable("speech-token \(status)")
        }
        let ttl = (obj?["expiresInSeconds"] as? Double) ?? 600
        let t = Token(token: tok, region: region, pronunciation: (obj?["pronunciation"] as? Bool) ?? false, expires: Date().addingTimeInterval(ttl - 60))
        token = t
        return t
    }

    private func azureRecognize(_ u: Utterance, locale: String, reference: String?, token t: Token) async throws -> SpeechResult {
        var comps = URLComponents(string: "https://\(t.region).stt.speech.microsoft.com/speech/recognition/conversation/cognitiveservices/v1")!
        comps.queryItems = [URLQueryItem(name: "language", value: locale), URLQueryItem(name: "format", value: "detailed")]
        var request = URLRequest(url: comps.url!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("Bearer \(t.token)", forHTTPHeaderField: "Authorization")
        request.setValue("audio/wav; codecs=audio/pcm; samplerate=16000", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let reference, !reference.isEmpty {
            let config: [String: Any] = ["ReferenceText": reference, "GradingSystem": "HundredMark", "Granularity": "Phoneme",
                                         "Dimension": "Comprehensive", "EnableMiscue": true]
            if let data = try? JSONSerialization.data(withJSONObject: config) {
                request.setValue(data.base64EncodedString(), forHTTPHeaderField: "Pronunciation-Assessment")
            }
        }
        request.httpBody = AudioDecoding.wav(pcm16k: u.pcm16k)

        // Azure throttles bursts (429 — the free tier allows ~20 requests a minute, and a scored turn
        // uses two). Wait as long as Azure asks (capped) and try again before reporting an outage.
        var data = Data()
        var response: URLResponse = URLResponse()
        for attempt in 0..<3 {
            do { (data, response) = try await URLSession.shared.data(for: request) } catch { throw SpeechError.unavailable(error.localizedDescription) }
            let http = response as? HTTPURLResponse
            guard http?.statusCode == 429, attempt < 2 else { break }
            let retryAfter = (http?.value(forHTTPHeaderField: "Retry-After")).flatMap(Double.init) ?? Double(attempt + 1)
            print("⏳ SpeechService: Azure busy (429) — retrying in \(min(retryAfter, 4)) s")
            try await Task.sleep(nanoseconds: UInt64(min(max(retryAfter, 0.5), 4) * 1_000_000_000))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { token = nil }
        guard (200..<300).contains(status), let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SpeechError.unavailable("azure \(status)")
        }
        guard (obj["RecognitionStatus"] as? String) == "Success" else {
            if (obj["RecognitionStatus"] as? String) == "NoMatch" || (obj["RecognitionStatus"] as? String) == "InitialSilenceTimeout" {
                throw SpeechError.nothingHeard
            }
            throw SpeechError.unavailable("azure \(obj["RecognitionStatus"] as? String ?? "?")")
        }
        let best = (obj["NBest"] as? [[String: Any]])?.first
        let display = ((best?["Display"] as? String) ?? (obj["DisplayText"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Lexical form spells numbers out as words, without punctuation or casing — best for matching.
        let lexical = ((best?["Lexical"] as? String) ?? display).trimmingCharacters(in: .whitespacesAndNewlines)
        // Silence / noise comes back as "Success" with empty text.
        if lexical.isEmpty, display.isEmpty { throw SpeechError.nothingHeard }
        return SpeechResult(text: lexical.isEmpty ? display : lexical, display: display, pronunciation: reference == nil ? nil : Self.parseScore(best))
    }

    /// Azure returns the scores either flat on the NBest item or nested under "PronunciationAssessment".
    nonisolated static func parseScore(_ best: [String: Any]?) -> PronunciationScore? {
        guard let best else { return nil }
        let pa = (best["PronunciationAssessment"] as? [String: Any]) ?? best
        func num(_ d: [String: Any], _ k: String) -> Double { (d[k] as? Double) ?? (d[k] as? NSNumber)?.doubleValue ?? 0 }
        guard pa["AccuracyScore"] != nil || pa["PronScore"] != nil else { return nil }
        let words: [PronunciationScore.Word] = ((best["Words"] as? [[String: Any]]) ?? []).map { w in
            let wa = (w["PronunciationAssessment"] as? [String: Any]) ?? w
            return .init(word: (w["Word"] as? String) ?? "", accuracy: num(wa, "AccuracyScore"), error: wa["ErrorType"] as? String)
        }
        return PronunciationScore(overall: num(pa, "PronScore"), accuracy: num(pa, "AccuracyScore"),
                                  fluency: num(pa, "FluencyScore"), completeness: num(pa, "CompletenessScore"), words: words)
    }

    // MARK: Whisper fallback (server)

    private func whisperFallback(_ u: Utterance, locale: String) async throws -> SpeechResult {
        let audio = try await Task.detached { try AudioDecoding.m4a(pcm16k: u.pcm16k) }.value
        let boundary = UUID().uuidString
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"turn.m4a\"\r\nContent-Type: audio/m4a\r\n\r\n".data(using: .utf8)!)
        body.append(audio)
        body.append("\r\n".data(using: .utf8)!)
        field("language", String(locale.prefix(2)))
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        var request = try await authorizedRequest("ai-tutor")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request) } catch { throw SpeechError.unavailable(error.localizedDescription) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = obj["text"] as? String else { throw SpeechError.unavailable("transcribe \(status)") }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw SpeechError.nothingHeard }
        return SpeechResult(text: trimmed, pronunciation: nil)
    }

    // MARK: Requests

    private func authorizedRequest(_ function: String) async throws -> URLRequest {
        guard let access = try? await LayRunaSupabaseService.shared.client.auth.session.accessToken else { throw SpeechError.notSignedIn }
        var request = URLRequest(url: LayRunaConfig.supabaseURL.appendingPathComponent("functions/v1/\(function)"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        request.setValue(LayRunaConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        return request
    }

    private func post(_ function: String, json: [String: Any]) async throws -> (Int, [String: Any]?) {
        var request = try await authorizedRequest(function)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: json)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, try? JSONSerialization.jsonObject(with: data) as? [String: Any])
        } catch {
            throw SpeechError.unavailable(error.localizedDescription)
        }
    }
}
