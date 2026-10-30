//
//  ConversationEngine.swift
//  LayRuna — end-game core (docs/END_GAME_SPEC.md §1 #4, #6, #8–9; CONTRACT.md "Phase 3")
//
//  The spoken call between tutor and learner, shared by the new Classroom and Café screens.
//  Screens decide WHAT is said (lesson plan / café turns); the engine handles HOW:
//
//  • Tutor lines: native voice (VoiceService), captioned, live video when on screen.
//  • Learner turns: hands-free — the mic opens when she finishes and closes on silence. Tap-to-talk
//    and typing are always available. Barge-in: when the learner starts talking over her (only where
//    the mic can't hear her own voice), she stops and their words become the next turn.
//  • Honest pause and retry: a voice, speech or brain failure shows "Connection lost —
//    reconnecting…" and retries with backoff until it works or the screen closes. There is never a
//    fallback voice, scripted reply or older lesson.
//

import AVFoundation
import Combine
import Foundation

/// One line on screen (Café captions / Classroom transcript).
struct ConversationCaption: Identifiable, Equatable {
    enum Speaker: Equatable { case tutor, learner }
    let id = UUID()
    let speaker: Speaker
    var text: String
    var translation: String?
    var pronunciation: PronunciationScore?
}

/// What the learner answered with.
struct LearnerAnswer: Equatable {
    /// Spoken words (lexical form) or the typed text — use for matching.
    let text: String
    /// Formatted for captions.
    let display: String
    let pronunciation: PronunciationScore?
    let spoken: Bool
}

@MainActor
final class ConversationEngine: ObservableObject {
    enum Phase: Equatable {
        case idle
        case tutorSpeaking
        case listening          // mic open, waiting for the learner
        case learnerSpeaking    // VAD heard speech
        case thinking           // recognising / waiting on the brain
        case reconnecting(attempt: Int)
    }

    enum Outcome: Equatable {
        case answered(LearnerAnswer)
        /// The learner didn't say anything (or nothing intelligible) — re-prompt kindly.
        case silent
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var captions: [ConversationCaption] = []
    /// Hands-free (default) vs tap-to-talk. Persisted per learner.
    @Published var handsFree: Bool {
        didSet { UserDefaults.standard.set(!handsFree, forKey: Self.tapToTalkKey) }
    }
    /// Short message under the call while reconnecting / when the mic is off.
    @Published private(set) var notice: String?

    /// Locale being spoken by the learner (target language, e.g. "es-ES").
    var locale: String

    private static let tapToTalkKey = "conversation.tapToTalk"
    private var typedContinuation: CheckedContinuation<Outcome, Error>?
    /// A turn the learner started while the tutor was talking (barge-in).
    private var bargeInUtterance: Utterance?
    private var bargeInTask: Task<Void, Never>?
    private var closed = false

    init(locale: String? = nil) {
        self.locale = locale ?? UserSession.shared.targetLanguage.code
        self.handsFree = !UserDefaults.standard.bool(forKey: Self.tapToTalkKey)
    }

    // MARK: - Tutor

    /// Says one tutor line (captioned) and returns when she has finished or was interrupted.
    /// Retries honestly until the voice is back.
    func say(_ text: String, translation: String? = nil, caption: Bool = true, bargeIn: Bool = true) async throws {
        let clean = text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if caption { captions.append(ConversationCaption(speaker: .tutor, text: clean, translation: translation)) }
        try await retrying {
            self.phase = .tutorSpeaking
            if bargeIn, self.canBargeIn { self.startBargeInWatch() }
            defer { self.stopBargeInWatch() }
            try await VoiceService.shared.speak(clean)
        }
        if phase == .tutorSpeaking { phase = .idle }
    }

    /// Starts fetching lines that are about to be said, so they play without a gap.
    func prefetch(_ lines: [String]) {
        for l in lines where !l.isEmpty { VoiceService.shared.prefetch(l) }
    }

    /// Barge-in needs a mic that can't hear the tutor: her voice through AudioEngine with echo
    /// cancellation, or any headphones / Bluetooth. The live video tutor plays through WebKit, which
    /// the echo canceller doesn't cover, so on the phone speaker barge-in is off while she's live.
    private var canBargeIn: Bool {
        guard handsFree else { return false }
        if AudioRouteInfo.usesHeadphones { return true }
        return LiveTutorController.shared.state != .live
    }

    private func startBargeInWatch() {
        bargeInUtterance = nil
        bargeInTask = Task { [weak self] in
            guard let self else { return }
            try? await AudioEngine.shared.startListening(
                handsFree: true,
                onSpeechStart: { [weak self] in
                    guard let self, self.phase == .tutorSpeaking else { return }
                    print("🗣️ Conversation: learner barged in — tutor stops")
                    VoiceService.shared.stop()
                    self.phase = .learnerSpeaking
                },
                onUtterance: { [weak self] u in
                    self?.bargeInUtterance = u
                    AudioEngine.shared.stopListening()
                }
            )
        }
    }

    private func stopBargeInWatch() {
        bargeInTask?.cancel(); bargeInTask = nil
        // Keep the mic open if the learner is mid-sentence — `listen()` picks the turn up.
        if phase != .learnerSpeaking, bargeInUtterance == nil { AudioEngine.shared.stopListening() }
    }

    // MARK: - Learner

    /// One learner turn. Hands-free: the mic opens now and closes on silence. Tap-to-talk: the mic
    /// opens when the screen calls `tapToTalk()`. Typing (`submitTyped`) always works.
    /// `reference`, when given, is the phrase being practised — used ONLY for pronunciation scoring.
    func listen(reference: String? = nil, waitForSpeech: TimeInterval = 10) async throws -> Outcome {
        notice = nil
        // A turn started over the tutor (barge-in) is waiting to be recognised.
        if let u = bargeInUtterance {
            bargeInUtterance = nil
            return try await recognise(u, reference: reference)
        }
        if phase == .learnerSpeaking, AudioEngine.shared.isListening {
            // Still talking over the end of her line — wait for the end of their turn (VAD caps a
            // turn at 20 s).
            let deadline = Date().addingTimeInterval(21)
            while bargeInUtterance == nil, AudioEngine.shared.isListening, Date() < deadline, !closed {
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            if let u = bargeInUtterance {
                bargeInUtterance = nil
                return try await recognise(u, reference: reference)
            }
            AudioEngine.shared.stopListening()
        }
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<Outcome, Error>) in
            typedContinuation = c
            pendingReference = reference
            phase = .listening
            guard handsFree else { return }   // tap-to-talk waits for tapToTalk()
            openMic(reference: reference, waitForSpeech: waitForSpeech)
        }
    }

    private var pendingReference: String?
    /// The learner's last recognised spoken turn (additive, for screens that score a phrase after the
    /// fact — e.g. the Café scores a key phrase in parallel with the brain call).
    private(set) var lastUtterance: Utterance?

    private func openMic(reference: String?, waitForSpeech: TimeInterval) {
        pendingReference = reference
        Task { [weak self] in
            guard let self else { return }
            do {
                let u = try await LearnerTurn.shared.listen(waitForSpeech: waitForSpeech)
                guard self.typedContinuation != nil else { return }
                self.phase = .thinking
                let outcome = try await self.recognise(u, reference: reference)
                self.resumeTurn(.success(outcome))
            } catch SpeechError.nothingHeard {
                self.resumeTurn(.success(.silent))
            } catch is CancellationError {
                // Typed answer or screen closed — the turn is resolved elsewhere.
            } catch {
                if case AudioEngineError.microphoneDenied = error { self.notice = LearnerTurn.message(for: error) }
                self.resumeTurn(.failure(error))
            }
        }
    }

    /// Tap-to-talk: first tap opens the mic, second tap ends the turn.
    func tapToTalk() {
        guard typedContinuation != nil else { return }
        if LearnerTurn.shared.isActive {
            LearnerTurn.shared.end()
        } else {
            openMic(reference: pendingReference, waitForSpeech: 30)
        }
    }

    /// The learner typed (or tapped an option) instead of speaking.
    func submitTyped(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, typedContinuation != nil else { return }
        LearnerTurn.shared.cancel()
        resumeTurn(.success(.answered(LearnerAnswer(text: t, display: t, pronunciation: nil, spoken: false))))
    }

    private func resumeTurn(_ result: Result<Outcome, Error>) {
        guard let c = typedContinuation else { return }
        typedContinuation = nil
        if phase == .listening || phase == .learnerSpeaking { phase = .idle }
        if case .success(.answered(let a)) = result {
            captions.append(ConversationCaption(speaker: .learner, text: a.display, pronunciation: a.pronunciation))
        }
        c.resume(with: result)
    }

    /// Speech → text (+ pronunciation), retried honestly on connection failures.
    private func recognise(_ u: Utterance, reference: String?) async throws -> Outcome {
        phase = .thinking
        lastUtterance = u
        do {
            let r = try await retrying { try await SpeechService.shared.recognize(u, locale: self.locale, reference: reference) }
            let a = LearnerAnswer(text: r.text, display: r.display, pronunciation: r.pronunciation, spoken: true)
            if typedContinuation == nil {   // barge-in path: no open turn to resume
                captions.append(ConversationCaption(speaker: .learner, text: a.display, pronunciation: a.pronunciation))
            }
            return .answered(a)
        } catch SpeechError.nothingHeard {
            return .silent
        }
    }

    // MARK: - Honest pause and retry

    /// Runs `op`; on a connection-type failure shows "reconnecting" and retries with backoff
    /// (1, 2, 4, 8, 8… s) until it works or the screen closes. Other errors are thrown.
    func retrying<T>(_ op: @escaping () async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            if closed { throw CancellationError() }
            do {
                let value = try await op()
                if attempt > 0 { notice = nil; if case .reconnecting = phase { phase = .idle } }
                return value
            } catch {
                guard Self.isRetryable(error), !closed else { throw error }
                attempt += 1
                phase = .reconnecting(attempt: attempt)
                notice = "voice.reconnecting".localized
                print("⏳ Conversation: \(error.localizedDescription) — retry \(attempt)")
                let delay = min(8.0, pow(2.0, Double(attempt - 1)))
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
    }

    nonisolated static func isRetryable(_ error: Error) -> Bool {
        switch error {
        case is CancellationError: return false
        case SpeechError.notSignedIn, VoiceError.notSignedIn, AudioEngineError.microphoneDenied: return false
        case SpeechError.nothingHeard: return false
        case SpeechError.unavailable, VoiceError.unavailable: return true
        case is URLError: return true
        case let e as TutorBrainService.BrainError:
            switch e {
            case .notSignedIn: return false
            // Plan / daily limits are real answers, not outages.
            case .http(let code, _): return !(code == 401 || code == 403 || code == 429 || code == 400)
            case .server, .empty: return true
            }
        default: return true
        }
    }

    // MARK: - Lifecycle

    /// Screen closed: stop talking, close the mic, cancel retries.
    func close() {
        closed = true
        VoiceService.shared.stop()
        LearnerTurn.shared.cancel()
        AudioEngine.shared.stopListening()
        bargeInTask?.cancel()
        if let c = typedContinuation { typedContinuation = nil; c.resume(throwing: CancellationError()) }
        phase = .idle
    }

    func clearCaptions() { captions.removeAll() }

    /// Shows an earlier part of the conversation (resuming a saved session). Additive: nothing is
    /// said or listened to.
    func restoreCaptions(_ restored: [ConversationCaption]) { captions = restored }
}

/// Current audio route, for barge-in decisions.
enum AudioRouteInfo {
    /// Headphones, AirPods, Bluetooth, car… — anything but the phone's own speaker/earpiece.
    static var usesHeadphones: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            $0.portType != .builtInSpeaker && $0.portType != .builtInReceiver
        }
    }
}
