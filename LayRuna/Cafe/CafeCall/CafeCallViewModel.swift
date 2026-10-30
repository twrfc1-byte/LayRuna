//
//  CafeCallViewModel.swift
//  LayRuna — the new Café: call plus live captions (docs/END_GAME_SPEC.md §1 #4, #6, #8, #19, §2 "Café";
//  CONTRACT.md `scenario`, `cafe_turn` (+ keySaid / keyPhrases), `profile_update`, Phase 3 "Café").
//
//  The screen decides WHAT is said (the shared brain's `cafe_turn`); ConversationEngine decides HOW
//  (native voice, captions, hands-free turns, honest pause and retry). There is never a scripted or
//  fallback reply: every brain call goes through `engine.retrying`.
//

import Combine
import Foundation
import SwiftUI

@MainActor
final class CafeCallViewModel: ObservableObject {
    enum Stage: Equatable {
        case loading
        case call
        case recap
        /// A real answer that retrying can't fix (plan / daily limit / sign-in) — shown as-is.
        case blocked(String)
    }

    /// One support card under the captions (small, dismissible).
    struct SupportCards: Equatable {
        var corrections: [BrainCorrection] = []
        var coachTip: String?
        var suggestions: [String] = []
    }

    /// A key phrase the learner said, with its pronunciation (when scored).
    struct PronunciationHighlight: Identifiable, Equatable {
        var id: String { cardId }
        let cardId: String
        let phrase: String
        let score: PronunciationScore
    }

    let engine: ConversationEngine
    let tutorId: String
    let tutorName: String

    @Published private(set) var stage: Stage = .loading
    @Published private(set) var layerCode: String = "1a"
    @Published private(set) var scenarioTitle = ""
    @Published private(set) var stageTitles: [String] = []
    @Published private(set) var stageIndex = 0
    @Published private(set) var completedStages: Set<Int> = []
    @Published private(set) var sceneOver = false
    @Published private(set) var keyPhrases: [BrainKeyPhrase] = []
    @Published private(set) var keySaid: [String] = []
    @Published private(set) var cards = SupportCards()
    @Published var correctionDismissed = false
    @Published var coachTipDismissed = false
    @Published var suggestionsDismissed = true
    /// Waiting on the tutor brain (after the learner's turn).
    @Published private(set) var awaitingReply = false
    /// Two silent turns in a row: the mic stays closed until the learner taps it (or types).
    @Published private(set) var waitingForTap = false
    @Published private(set) var micDenied = false
    @Published private(set) var isComplete = false
    @Published private(set) var correctionsLog: [BrainCorrection] = []
    @Published private(set) var pronunciationHighlights: [PronunciationHighlight] = []
    @Published private(set) var elapsed: TimeInterval = 0

    private let requestedLayer: Layer?
    private var brainCards: [BrainCard] = []
    private var messages: [BrainChatMessage] = []
    /// Target texts of the layer's cards the learner used this session (`usedWords`, bonus words).
    private var usedWordTargets: [String] = []
    private var learnerLines: [String] = []
    private var spokenTurns = 0
    private var typedTurns = 0
    private var silentStreak = 0
    private var startDate = Date()
    private var endDate: Date?
    private var runTask: Task<Void, Never>?
    private var timer: Timer?
    private var finalized = false
    private var closed = false
    /// `messages` with their translations — what a resumed scene shows as captions.
    private var transcript: [CafeResumeState.Message] = []
    /// Finished for good — closed and not showing its recap (a rebuild during the recap keeps it).
    var isClosed: Bool {
        if case .recap = stage { return false }
        return closed
    }

    init(layer: Layer?) {
        self.requestedLayer = layer
        let session = UserSession.shared
        self.engine = ConversationEngine(locale: session.targetLanguage.code)
        self.tutorId = session.activeTutor.id
        self.tutorName = TutorBrainService.tutorName(for: session.activeTutor.id)
    }

    // MARK: - Derived

    var learnerTurnCount: Int { spokenTurns + typedTurns }
    var stageCount: Int { max(stageTitles.count, stageIndex + 1) }
    var currentStageTitle: String { stageIndex < stageTitles.count ? stageTitles[stageIndex] : "" }
    var keyPhrasesSaid: [BrainKeyPhrase] { keyPhrases.filter { keySaid.contains($0.cardId) } }
    var keyPhrasesMissing: [BrainKeyPhrase] { keyPhrases.filter { !keySaid.contains($0.cardId) } }
    /// Other deck words used (not key phrases): tracked as a bonus (spec #19).
    var bonusWords: [BrainCard] {
        let keyIds = Set(keyPhrases.map(\.cardId))
        return brainCards.filter { usedWordTargets.contains($0.back) && !keyIds.contains($0.id) }
    }
    var stagesDoneCount: Int { sceneOver ? stageCount : completedStages.count }
    var elapsedFormatted: String {
        let s = Int(elapsed)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
    var showsCorrectionCard: Bool { !correctionDismissed && (!cards.corrections.isEmpty) }
    var showsCoachCard: Bool { !coachTipDismissed && cards.coachTip != nil }
    var showsSuggestionsCard: Bool { !suggestionsDismissed && !cards.suggestions.isEmpty }

    // MARK: - Lifecycle

    func start() {
        guard runTask == nil else { return }
        startDate = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        runTask = Task { [weak self] in await self?.run() }
    }

    private func tick() {
        guard endDate == nil else { return }
        elapsed = Date().timeIntervalSince(startDate)
    }

    /// Screen closed (or the recap is shown): stop talking, close the mic, cancel retries.
    func stopCall() {
        // Closing mid-scene keeps it (final save, straight to the server). A complete scene was
        // already removed and is never saved again.
        if !closed, !isComplete { saveResume(immediate: true) }
        closed = true
        if endDate == nil { endDate = Date(); elapsed = endDate!.timeIntervalSince(startDate) }
        timer?.invalidate(); timer = nil
        engine.close()
        runTask?.cancel()
    }

    /// Close button: a recap when the learner took part, else close straight away. Returns true
    /// when the recap is now showing.
    func endCall() -> Bool {
        stopCall()
        finalizeSession()
        guard learnerTurnCount > 0 else { return false }
        stage = .recap
        return true
    }

    // MARK: - Learner actions

    func submitTyped(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        engine.submitTyped(t)
    }

    /// Tapping a suggestion says it as the learner's turn.
    func useSuggestion(_ s: String) {
        guard engine.phase == .listening || engine.phase == .learnerSpeaking else { return }
        suggestionsDismissed = true
        engine.submitTyped(s)
    }

    /// Mic button (tap-to-talk, or re-opening the mic after silence): first tap opens, second ends.
    func micTapped() {
        engine.tapToTalk()
    }

    // MARK: - The call

    private func run() async {
        do {
            let code = (requestedLayer?.code ?? Self.detectCurrentLayer()).lowercased()
            layerCode = code
            let layer = requestedLayer ?? LayerMethodCurriculum.allLayersSorted.first { $0.code.lowercased() == code }
            if let layer { brainCards = await TutorBrainService.shared.cardsForLayer(layer) }
            guard !closed else { return }
            let shared = TutorBrainService.shared.sharedFields(layerCode: code, cards: brainCards)

            if let saved = await LearningSessionStore.shared.load(CafeResumeState.self, kind: .cafe, layerCode: code),
               saved.state.messages.contains(where: { $0.role == "user" }) {
                // Resume where we left off: same captions, stage strip and key phrases.
                let sc = await loadScenario(code)
                guard !closed else { return }
                if let sc {
                    scenarioTitle = sc.title
                    stageTitles = sc.stages.map(\.title)
                }
                restore(saved.state)
                stage = .call
                try await continueResumed(saved.state, updatedAt: saved.updatedAt, shared: shared)
                if isComplete { finish(); return }
            } else {
                // Stage titles (scenario) in parallel with the opening line.
                async let scenario = loadScenario(code)
                let opening = try await engine.retrying {
                    try await TutorBrainService.shared.cafeTurn(shared, stageIndex: 0, messages: [], usedWords: [], keySaid: [])
                }
                if let sc = await scenario {
                    scenarioTitle = sc.title
                    stageTitles = sc.stages.map(\.title)
                }
                guard !closed else { return }
                stage = .call
                try await apply(opening, previousStage: 0)
            }

            while !closed {
                let outcome = try await nextLearnerTurn()
                guard !closed else { return }
                switch outcome {
                case .silent:
                    // Silence after her line: show what they could say. Never auto-send.
                    silentStreak += 1
                    suggestionsDismissed = false
                    continue
                case .answered(let answer):
                    silentStreak = 0
                    waitingForTap = false
                    try await handle(answer, shared: shared)
                    if isComplete { finish(); return }
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard !closed else { return }
            print("⚠️ Café call stopped: \(error)")
            stage = .blocked(Self.message(for: error))
            engine.close()
        }
    }

    private func loadScenario(_ code: String) async -> BrainScenario? {
        // 404 = the layer has no scenario (the brain uses one generic stage) — not an outage.
        try? await engine.retrying { () async throws -> BrainScenario? in
            do { return try await TutorBrainService.shared.scenario(layerCode: code) }
            catch TutorBrainService.BrainError.http(404, _) { return nil }
        }
    }

    /// One learner turn: hands-free by default; after two silent turns (or with the mic off) the
    /// mic waits for a tap. Typing and suggestions always resolve the turn.
    private func nextLearnerTurn() async throws -> ConversationEngine.Outcome {
        let waitForTap = silentStreak >= 2 || micDenied
        waitingForTap = waitForTap && engine.handsFree
        do {
            guard waitForTap, engine.handsFree else { return try await engine.listen() }
            // Open the turn without opening the mic, then restore the learner's own setting
            // (the open turn stays tap-to-talk: mic button / typing / a suggestion resolve it).
            engine.handsFree = false
            async let outcome = engine.listen()
            for _ in 0..<100 where engine.phase != .listening { await Task.yield() }
            engine.handsFree = true
            return try await outcome
        } catch AudioEngineError.microphoneDenied {
            // engine.notice explains it; typing keeps the call going.
            micDenied = true
            return .silent
        }
    }

    private func handle(_ answer: LearnerAnswer, shared: BrainShared) async throws {
        let line = answer.display.trimmingCharacters(in: .whitespacesAndNewlines)
        if answer.spoken { spokenTurns += 1 } else { typedTurns += 1 }
        learnerLines.append(line)
        messages.append(BrainChatMessage(role: "user", content: line))
        transcript.append(.init(role: "user", content: line, translation: nil))
        TutorIntelligenceService.shared.markResponseEnd()
        TutorIntelligenceService.shared.recordUserMessage(length: line.count)
        TutorMemoryService.shared.extractMemoryFromMessage(line)
        trackUsedWords(in: answer.text + " " + answer.display)
        if answer.spoken { scoreKeyPhraseIfSaid(answer) }
        saveResume()
        try await requestReply(shared: shared)
    }

    /// Her reply to the conversation so far (`cafe_turn`).
    private func requestReply(shared: BrainShared) async throws {
        // The previous turn's cards no longer apply.
        cards = SupportCards()
        suggestionsDismissed = true
        awaitingReply = true
        defer { awaitingReply = false }
        let stageBefore = stageIndex
        let history = Array(messages.suffix(16))
        let used = usedWordTargets
        let said = keySaid
        let turn = try await engine.retrying {
            try await TutorBrainService.shared.cafeTurn(shared, stageIndex: stageBefore, messages: history, usedWords: used, keySaid: said)
        }
        awaitingReply = false
        guard !closed else { return }
        TutorIntelligenceService.shared.markResponseStart()
        try await apply(turn, previousStage: stageBefore)
    }

    private func apply(_ turn: BrainCafeTurn, previousStage: Int) async throws {
        if turn.stageComplete == true { completedStages.insert(previousStage) }
        if let next = turn.nextStageIndex, next > previousStage {
            for i in previousStage..<next { completedStages.insert(i) }
        }
        if turn.sceneOver == true {
            sceneOver = true
            for i in 0..<stageCount { completedStages.insert(i) }
        }
        if let next = turn.nextStageIndex, next >= 0 {
            stageIndex = stageTitles.isEmpty ? next : min(next, stageTitles.count - 1)
        }
        if let title = turn.stageTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            if stageIndex < stageTitles.count { stageTitles[stageIndex] = title }
            else if stageIndex == stageTitles.count { stageTitles.append(title) }
        }
        if let kp = turn.keyPhrases, !kp.isEmpty { keyPhrases = kp }
        var said = Set(keySaid)
        for id in turn.keySaid ?? [] { said.insert(id) }
        for p in turn.keyPhrases ?? [] where p.said == true { said.insert(p.cardId) }
        keySaid = keyPhrases.map(\.cardId).filter { said.contains($0) } + said.filter { id in !keyPhrases.contains { $0.cardId == id } }

        let corrections = (turn.corrections ?? []).filter { !($0.right ?? "").isEmpty || !($0.tip ?? "").isEmpty }
        correctionsLog.append(contentsOf: corrections)
        // Coaching when stuck wins; otherwise a "how locals say it" tip when the brain has one.
        let coach = (turn.coachTip?.isEmpty == false ? turn.coachTip : turn.localTip)?.trimmingCharacters(in: .whitespacesAndNewlines)
        cards = SupportCards(
            corrections: corrections,
            coachTip: (coach?.isEmpty == false) ? coach : nil,
            suggestions: Array((turn.suggestions ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(3))
        )
        correctionDismissed = false
        coachTipDismissed = false
        // Suggestions stay tucked away until the learner is silent (or opens them) — beginners can
        // always tap "Ideas" to see them.
        suggestionsDismissed = true

        // Complete = every stage done AND every key phrase said (spec #19).
        isComplete = sceneOver && keyPhrases.allSatisfy { said.contains($0.cardId) }

        let reply = turn.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reply.isEmpty {
            messages.append(BrainChatMessage(role: "assistant", content: reply))
            let tr = turn.translation?.trimmingCharacters(in: .whitespacesAndNewlines)
            transcript.append(.init(role: "assistant", content: reply, translation: (tr?.isEmpty == false) ? tr : nil))
            if !isComplete { saveResume() }
            try await engine.say(reply, translation: (tr?.isEmpty == false) ? tr : nil)
        } else if !isComplete {
            saveResume()
        }
    }

    // MARK: - Words and key phrases

    private func matches(_ said: String, _ target: String) -> Bool {
        BrainAnswerMatcher.alternates([target]).contains { alt in
            let a = BrainAnswerMatcher.normalize(alt)
            guard !a.isEmpty else { return false }
            return " \(said) ".contains(" \(a) ") || (a.count >= 12 && BrainAnswerMatcher.bestScore(answer: said, expected: [alt]) >= 0.85)
        }
    }

    private func trackUsedWords(in text: String) {
        let said = BrainAnswerMatcher.normalize(text)
        guard !said.isEmpty else { return }
        for c in brainCards where !usedWordTargets.contains(c.back) && matches(said, c.back) {
            usedWordTargets.append(c.back)
        }
    }

    /// The learner said a key phrase out loud: score its pronunciation from the same recording, in
    /// parallel with the brain call (so the reply isn't delayed). Free conversation is never scored.
    private func scoreKeyPhraseIfSaid(_ answer: LearnerAnswer) {
        let said = BrainAnswerMatcher.normalize(answer.text)
        guard let utterance = engine.lastUtterance,
              let phrase = keyPhrases.first(where: { p in
                  !pronunciationHighlights.contains { $0.cardId == p.cardId } && matches(said, p.target)
              }) else { return }
        let locale = engine.locale
        Task { [weak self] in
            guard let r = try? await SpeechService.shared.recognize(utterance, locale: locale, reference: phrase.target),
                  let score = r.pronunciation else { return }
            guard let self else { return }
            self.pronunciationHighlights.append(PronunciationHighlight(cardId: phrase.cardId, phrase: phrase.target, score: score))
            if !self.isComplete, !self.closed { self.saveResume() }
        }
    }

    // MARK: - Finish and save

    private func finish() {
        stopCall()
        finalizeSession()
        stage = .recap
    }

    /// Saves the session once: Café completion (only when complete — same unlock writes as before),
    /// vocabulary used, tutor memory and the learner profile (`profile_update`, source "cafe").
    func finalizeSession() {
        guard !finalized else { return }
        finalized = true
        let code = layerCode
        let usedTargets = usedWordTargets
        let usedCards = brainCards.filter { usedTargets.contains($0.back) }
        let successRate = brainCards.isEmpty ? 0 : Double(usedCards.count) / Double(brainCards.count)

        if isComplete {
            // Finished: nothing to resume any more.
            LearningSessionStore.shared.delete(kind: .cafe, layerCode: code)
            // cafe_completed_<layer> (both spellings) + cloud sync → LayerUnlockHelper unlocks the next layer.
            CafeLockHelper.markCafeCompleted(for: code)
            Task {
                // Cloud save + LearningTracker (Goal Station) + fluency recalculation.
                await ProgressService.shared.completeCafeSession(layerCode: code, wordsUsed: usedTargets, successRate: successRate)
            }
        }

        // Vocabulary used (same service as before).
        if UserSession.shared.isAuthenticated, !usedCards.isEmpty {
            let words = usedCards.map { (wordText: $0.back, baseText: $0.front, layerCode: code) }
            let uid = UserSession.shared.userId.uuidString
            Task {
                do { try await VocabularyProgressService.shared.markWordsAsUsed(words: words, userId: uid, sessionId: nil) }
                catch { print("⚠️ Café: vocabulary progress save failed: \(error)") }
            }
        }

        guard learnerTurnCount > 0 else { return }

        // Tutor memory (continuity for the next session).
        let saidCount = keyPhrasesSaid.count, keyTotal = keyPhrases.count
        let summary = "Café \(code.uppercased()): \(scenarioTitle.isEmpty ? "role-play" : scenarioTitle). "
            + "Stages \(stagesDoneCount)/\(stageCount), key phrases \(saidCount)/\(keyTotal), \(usedCards.count) deck words used."
        let mood: String
        if isComplete { mood = "ended_well" }
        else if keyTotal > 0, Double(saidCount) / Double(keyTotal) >= 0.5 { mood = "good_progress" }
        else if learnerTurnCount < 3 { mood = "short_session" }
        else { mood = "steady_progress" }
        let hint = keyPhrasesMissing.isEmpty
            ? "Next time we can build on: \(scenarioTitle.isEmpty ? code.uppercased() : scenarioTitle)."
            : "Practise these key phrases: \(keyPhrasesMissing.prefix(4).map(\.target).joined(separator: ", "))."
        TutorMemoryService.shared.incrementSessionCount()
        TutorMemoryService.shared.setSessionSummary(summary)
        TutorMemoryService.shared.setLastSessionMood(mood)
        TutorMemoryService.shared.setNextTimeHint(hint)

        // Learner profile.
        // Only this sitting (see `profileBaseline`).
        let b = profileBaseline
        let mistakes = correctionsLog.dropFirst(b?.corrections ?? 0).prefix(20).compactMap { c -> BrainMistake? in
            guard let right = c.right, !right.isEmpty else { return nil }
            return BrainMistake(expected: right, said: c.wrong ?? "")
        }
        let events = BrainSessionEvents(
            durationSec: Int(max(elapsed - (b?.elapsed ?? 0), 0)),
            stagesCompleted: max(stagesDoneCount - (b?.stages ?? 0), 0),
            stagesTotal: stageCount,
            checks: nil,
            retaughtStages: nil,
            mistakes: Array(mistakes),
            inputs: BrainInputs(spoken: max(spokenTurns - (b?.spoken ?? 0), 0), typed: max(typedTurns - (b?.typed ?? 0), 0)),
            learnerLines: Array(learnerLines.dropFirst(b?.lines ?? 0).suffix(12)),
            reteachHelped: nil
        )
        Task { await TutorBrainService.shared.profileUpdate(source: "cafe", layerCode: code, events: events) }
    }

    // MARK: - Resume where you left off

    /// What an earlier sitting already reported to `profile_update` (it runs when the Café is left
    /// part-way): a resumed sitting reports only what's new.
    private var profileBaseline: (spoken: Int, typed: Int, lines: Int, corrections: Int, stages: Int, elapsed: TimeInterval)?

    private func restore(_ s: CafeResumeState) {
        if let titles = s.stageTitles {
            for (i, t) in titles.enumerated() where !t.isEmpty {
                if i < stageTitles.count { stageTitles[i] = t } else if i == stageTitles.count { stageTitles.append(t) }
            }
        }
        if scenarioTitle.isEmpty, let t = s.scenarioTitle { scenarioTitle = t }
        let maxStage = stageTitles.isEmpty ? max(s.stageIndex, 0) : stageTitles.count - 1
        stageIndex = min(max(s.stageIndex, 0), maxStage)
        completedStages = Set(s.completedStages ?? Array(0..<stageIndex))
        keyPhrases = s.keyPhrases ?? []
        keySaid = s.keySaid
        usedWordTargets = s.usedWords
        transcript = s.messages
        messages = s.messages.map { BrainChatMessage(role: $0.role, content: $0.content) }
        correctionsLog = s.corrections
        pronunciationHighlights = (s.pronunciationDetail ?? [:]).map { id, p in
            PronunciationHighlight(cardId: id, phrase: p.phrase, score: PronunciationScore(
                overall: p.overall, accuracy: p.accuracy, fluency: p.fluency, completeness: p.completeness,
                words: p.words.map { PronunciationScore.Word(word: $0.word, accuracy: $0.accuracy, error: $0.error) }))
        }
        if let sp = s.spokenTurns { spokenTurns = sp; typedTurns = s.typedTurns ?? 0 }
        else { spokenTurns = s.learnerTurns; typedTurns = 0 }
        learnerLines = s.learnerLines ?? s.messages.filter { $0.role == "user" }.map(\.content)
        // The clock carries on from where it was.
        startDate = Date().addingTimeInterval(-TimeInterval(max(s.elapsedSec, 0)))
        elapsed = TimeInterval(max(s.elapsedSec, 0))
        profileBaseline = (spokenTurns, typedTurns, learnerLines.count, correctionsLog.count, completedStages.count, elapsed)
        engine.restoreCaptions(s.messages.map {
            ConversationCaption(speaker: $0.role == "user" ? .learner : .tutor,
                                text: $0.content.replacingOccurrences(of: "**", with: ""),
                                translation: $0.translation)
        })
        print("🔁 Café: resuming \(layerCode) at stage \(stageIndex + 1), \(learnerTurnCount) turns, \(keySaid.count) key phrases said")
    }

    /// Her last line again (after a "so, where were we…" when it's been a while), or her reply
    /// when the learner had the last word.
    private func continueResumed(_ s: CafeResumeState, updatedAt: Date, shared: BrainShared) async throws {
        guard let last = s.messages.last else { return }
        guard last.role == "assistant" else {
            try await requestReply(shared: shared)
            return
        }
        if Date().timeIntervalSince(updatedAt) > 600 {
            // In character, in the TARGET language (the string from the target language's file).
            let prefix = LocalizationService.shared.localized("resume.where_were_we", language: engine.locale)
            if prefix != "resume.where_were_we" { try await engine.say(prefix) }
            try await engine.say(last.content, translation: last.translation)
        } else {
            try await engine.say(last.content, translation: last.translation, caption: false)
        }
    }

    /// Saves where the scene stands (debounced; immediate on close). Only once the learner has
    /// taken part — opening the Café and leaving isn't a scene to resume.
    private func saveResume(immediate: Bool = false) {
        guard !isComplete, learnerTurnCount > 0, !transcript.isEmpty else { return }
        var s = CafeResumeState()
        s.stageIndex = stageIndex
        s.keySaid = keySaid
        s.usedWords = usedWordTargets
        s.messages = Array(transcript.suffix(16))
        s.corrections = Array(correctionsLog.suffix(20))
        var pron: [String: CafeResumeState.Pronunciation] = [:]
        for h in pronunciationHighlights {
            pron[h.cardId] = .init(phrase: h.phrase, overall: h.score.overall, accuracy: h.score.accuracy,
                                   fluency: h.score.fluency, completeness: h.score.completeness,
                                   words: h.score.words.map { .init(word: $0.word, accuracy: $0.accuracy, error: $0.error) })
        }
        s.pronunciationDetail = pron
        var scores: [String: Double] = [:]
        for h in pronunciationHighlights { scores[BrainAnswerMatcher.normalize(h.phrase)] = h.score.overall }
        s.pronunciation = scores
        let end = endDate ?? Date()
        s.elapsedSec = Int(end.timeIntervalSince(startDate))
        s.learnerTurns = learnerTurnCount
        s.stagesTotal = stageTitles.isEmpty ? nil : stageCount
        s.stageTitles = stageTitles.isEmpty ? nil : stageTitles
        s.completedStages = completedStages.sorted()
        s.keyPhrases = keyPhrases.isEmpty ? nil : keyPhrases
        s.scenarioTitle = scenarioTitle.isEmpty ? nil : scenarioTitle
        s.spokenTurns = spokenTurns
        s.typedTurns = typedTurns
        s.learnerLines = Array(learnerLines.suffix(12))
        LearningSessionStore.shared.save(s, kind: .cafe, layerCode: layerCode, immediate: immediate)
    }

    // MARK: - Helpers

    /// Shown as-is (not retried): plan / daily limits, sign-in, bad request.
    static func message(for error: Error) -> String {
        if let e = error as? TutorBrainService.BrainError {
            switch e {
            case .notSignedIn: return "cafe.call.error_signin".localized
            case .http(let code, let body):
                if code == 401 { return "cafe.call.error_signin".localized }
                if code == 403 { return body.contains("premium") ? "cafe.call.error_premium".localized : "cafe.call.error_pro".localized }
                if code == 429 { return "cafe.call.error_daily_limit".localized }
            default: break
            }
        }
        if case VoiceError.notSignedIn = error { return "cafe.call.error_signin".localized }
        if case SpeechError.notSignedIn = error { return "cafe.call.error_signin".localized }
        return "cafe.call.error_generic".localized
    }

    /// Free Café (no layer given): the learner's current layer — same policy as the previous Café.
    /// The first layer whose Café is open (deck ≥ 90%) but not completed; else the first unlocked
    /// layer not fully done; else the highest unlocked layer (review).
    static func detectCurrentLayer() -> String {
        let all = LayerMethodCurriculum.allLayersSorted
        let placement = UserDefaults.standard.string(forKey: "placementLevelCode") ?? "L0"
        for layer in all where LayerUnlockHelper.isCafeOpen(layerCode: layer.code) && !LocalProgressStore.cafeCompleted(layer.code) {
            if LayerUnlockHelper.isLayerUnlocked(layer, placementLevelCode: placement) { return layer.code }
        }
        for layer in all where LayerUnlockHelper.isLayerUnlocked(layer, placementLevelCode: placement) {
            let code = layer.code
            let progress = max(UserDefaults.standard.double(forKey: "layer_progress_\(code)"),
                               UserDefaults.standard.double(forKey: "layer_progress_\(code.lowercased())"))
            let done = progress >= 0.9 && LocalProgressStore.lessonCompleted(code) && LocalProgressStore.cafeCompleted(code)
            if !done { return code }
        }
        if let last = all.reversed().first(where: { LayerUnlockHelper.isLayerUnlocked($0, placementLevelCode: placement) }) {
            return last.code
        }
        return all.first?.code ?? "1a"
    }

}
