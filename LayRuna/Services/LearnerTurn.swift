//
//  LearnerTurn.swift
//  LayRuna
//
//  One spoken answer from the learner, for the practice screens (drills, games, placement).
//  Wraps AudioEngine's hands-free listening: the turn ends by itself on silence, and a tap can end
//  it early with `end()`. Plus the one short message every screen shows when the core voice or
//  speech services fail (spec #6 — honest pause and retry, no fallback voice).
//

import Foundation

@MainActor
final class LearnerTurn {
    static let shared = LearnerTurn()

    private var continuation: CheckedContinuation<Utterance, Error>?
    private var turnID = 0
    private var speechStarted = false

    private init() {}

    /// True while the mic is open for a turn.
    var isActive: Bool { continuation != nil }

    /// Opens the mic and returns the learner's turn once they stop talking. Throws
    /// `SpeechError.nothingHeard` if they don't start speaking within `waitForSpeech` seconds or the
    /// turn is ended with nothing said; `AudioEngineError.microphoneDenied` if the mic is off.
    func listen(waitForSpeech: TimeInterval = 8) async throws -> Utterance {
        cancel()
        turnID += 1
        let id = turnID
        speechStarted = false
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<Utterance, Error>) in
            continuation = c
            Task {
                do {
                    try await AudioEngine.shared.startListening(
                        handsFree: true,
                        onSpeechStart: {
                            guard self.turnID == id else { return }
                            self.speechStarted = true
                        },
                        onUtterance: { u in
                            guard self.turnID == id else { return }
                            self.complete(.success(u))
                        }
                    )
                    // Ended (tap / cancel) while the permission prompt was up: close the mic again.
                    if turnID != id || continuation == nil { AudioEngine.shared.stopListening(); return }
                } catch {
                    if turnID == id { complete(.failure(error)) }
                    return
                }
                try? await Task.sleep(nanoseconds: UInt64(waitForSpeech * 1_000_000_000))
                if turnID == id, continuation != nil, !speechStarted {
                    complete(.failure(SpeechError.nothingHeard))
                }
            }
        }
    }

    /// Tap-to-finish: ends the turn now and delivers what was said so far.
    func end() {
        guard continuation != nil else { return }
        AudioEngine.shared.finishTurn()       // delivers synchronously if anything was said
        if continuation != nil { complete(.failure(SpeechError.nothingHeard)) }
    }

    /// Closes the mic without delivering a turn (screen closed).
    func cancel() {
        guard continuation != nil else { return }
        complete(.failure(CancellationError()))
    }

    private func complete(_ result: Result<Utterance, Error>) {
        guard let c = continuation else { return }
        continuation = nil
        AudioEngine.shared.stopListening()
        c.resume(with: result)
    }

    // MARK: - Messages

    /// Short localized message for a failure from AudioEngine, SpeechService or VoiceService.
    static func message(for error: Error) -> String {
        switch error {
        case SpeechError.nothingHeard: return "voice.didnt_catch".localized
        case AudioEngineError.microphoneDenied: return "tutor.need_microphone_permission".localized
        default: return "voice.connection_lost".localized
        }
    }
}
