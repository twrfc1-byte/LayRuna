//
//  ClassroomCallViewModel.swift
//  LayRuna — the spoken 1-on-1 Classroom lesson ("call plus whiteboard").
//  docs/END_GAME_SPEC.md §2 "Classroom lesson"; supabase/functions/ai-tutor/CONTRACT.md "Phase 3".
//
//  The screen decides WHAT is said (the `lesson_plan`); ConversationEngine decides HOW (voice,
//  hands-free turns, honest pause and retry). Every step's state lives here, so when the engine is
//  reconnecting the whiteboard stays readable and the lesson resumes at the same step.
//
//  Flow: intro → per stage: teach (phrases appear on the whiteboard as she says them, extras,
//  culture card) → checks (choose / produce) → miss: `lesson_reteach` at most twice per check, then
//  she gives the answer and moves on → finish: recap with best pronunciation scores, the same
//  completion + tracking + `profile_update` calls as before.
//

import Foundation
import SwiftUI
import Combine

@MainActor
final class ClassroomCallViewModel: ObservableObject {

    // MARK: - Types

    enum Screen: Equatable {
        case loading
        case lesson
        case finished
        case blocked(BlockReason)
    }

    /// Why the lesson can't run — shown honestly, never replaced by an older lesson.
    nonisolated enum BlockReason: Equatable {
        case dailyLimit     // 429 daily_limit
        case needsPlan      // 403 pro_required / premium_required
        case unavailable    // signed out, no cards, empty plan, 400
    }

    struct StageChip: Identifiable, Equatable {
        let id: String
        let title: String
    }

    struct CheckState: Equatable {
        enum Verdict: Equatable { case correct, wrong, revealed }
        var check: BrainCheck
        var number: Int
        var total: Int
        var selectedOption: Int?
        var learnerAnswer: String?
        var verdict: Verdict?
        var feedback: String?
        var correctAnswer: String?
        var pronunciation: PronunciationScore?
    }

    struct Reteach: Equatable {
        let text: String
        let example: BrainPair?
    }

    struct RecapItem: Identifiable, Equatable {
        var id: String { target }
        let target: String
        let base: String
        /// Best pronunciation score (0–100) the learner got on this phrase, if it was scored.
        let score: Double?
    }

    /// One answer, however it was given.
    private struct Given {
        let text: String
        let display: String
        let spoken: Bool
        let option: Int?
        let pronunciation: PronunciationScore?
    }

    private struct Graded {
        let correct: Bool
        let feedback: String?
        let corrected: String?
    }

    private struct QueuedCheck {
        var check: BrainCheck
        var reteaches: Int
    }

    // MARK: - Published state (the whiteboard)

    @Published private(set) var screen: Screen = .loading
    @Published private(set) var title = ""
    @Published private(set) var stages: [StageChip] = []
    /// Current stage; equals `stages.count` once the lesson is finished.
    @Published private(set) var stageIndex = 0
    @Published private(set) var phrases: [BrainPhrase] = []
    @Published private(set) var extras: [BrainPair] = []
    @Published private(set) var culture: String?
    @Published private(set) var reteach: Reteach?
    @Published private(set) var check: CheckState?
    /// A check is open: options, typing and the mic answer it.
    @Published private(set) var acceptingAnswer = false
    /// Grading (`check_answer`) or fetching a re-explanation (`lesson_reteach`).
    @Published private(set) var working: String?
    /// Hands-free turn went silent twice (or the mic is off): waiting for a tap or typing.
    @Published private(set) var waitingForTap = false
    @Published private(set) var micUnavailable = false
    @Published private(set) var recap: [RecapItem] = []
    @Published var typed = ""
    /// Resumed lesson: stages already done (chips show them done even when not before `stageIndex`).
    @Published private(set) var doneStageIndices: Set<Int> = []
    /// Resumed lesson: the phrases of the stages already done ("Done so far" on the whiteboard).
    @Published private(set) var coveredPhrases: [BrainPhrase] = []

    let engine = ConversationEngine()
    let lesson: TutorLessonViewModel

    // MARK: - Private state

    private var plan: BrainLessonPlan?
    private var shared: BrainShared?
    private var runTask: Task<Void, Never>?
    private var closed = false
    var isClosed: Bool { closed }
    private var pending: Given?
    private var waitContinuation: CheckedContinuation<Void, Never>?

    // Session events for `profile_update`.
    private var startedAt = Date()
    private var counts = BrainCheckCounts()
    private var inputs = BrainInputs()
    private var mistakes: [BrainMistake] = []
    private var retaughtStages: Set<String> = []
    private var stagesCompleted = 0
    private var learnerLines: [String] = []
    private var answeredAny = false
    private var profileSent = false
    /// Best pronunciation score per practised phrase (normalised reference text → 0–100).
    private var bestScores: [String: Double] = [:]

    // Resume where you left off (CONTRACT.md "Resume where you left off").
    private var resumeLoad: Task<(state: LessonResumeState, updatedAt: Date)?, Never>?
    /// Stage ids done in an earlier sitting (skipped this time).
    private var restoredDone: Set<String> = []
    /// What an earlier sitting already reported to `profile_update` (it's sent when a lesson is
    /// left part-way): a resumed sitting reports only what's new, so nothing is counted twice.
    private var profileBaseline: (counts: BrainCheckCounts, inputs: BrainInputs, mistakes: Int, lines: Int,
                                  retaught: Set<String>, stages: Int)?
    private var completedStageIds: [String] = []
    /// Where the lesson stands now: the next stage to run and the checks finished in it.
    private var resumeStageIndex = 0
    private var resumeCheckIndex = 0
    private var elapsedBase: TimeInterval = 0
    private var finishedLesson = false

    init(lesson: TutorLessonViewModel) {
        self.lesson = lesson
    }

    var tutorName: String { TutorBrainService.activeTutorName }

    /// The tutor's latest line — shown as a subtitle under her, so nothing is lost without sound.
    var subtitle: String? {
        engine.captions.last(where: { $0.speaker == .tutor })?.text
    }

    // MARK: - Lifecycle

    func start() {
        guard runTask == nil, !closed else { return }
        lesson.markSeenImmediately()
        startedAt = Date()
        // In parallel with the plan: is there a lesson to pick up where the learner left off?
        let code = lesson.sourceLayer.code
        resumeLoad = Task { await LearningSessionStore.shared.load(LessonResumeState.self, kind: .lesson, layerCode: code) }
        runTask = Task { [weak self] in await self?.run() }
    }

    /// Screen closed (close button, CTA, dismissal): stop talking, close the mic, cancel retries.
    func close() {
        guard !closed else { return }
        // Closing mid-lesson keeps the session (final save, straight to the server).
        if !finishedLesson, plan != nil, answeredAny || !completedStageIds.isEmpty {
            saveResume(immediate: true)
        }
        closed = true
        runTask?.cancel()
        engine.close()
        resumeWait()
        acceptingAnswer = false
        // Same as the previous lesson: an interrupted lesson still teaches the profile what was hard.
        if plan != nil, answeredAny { sendProfileUpdate() }
    }

    // MARK: - Learner actions

    func tapOption(_ index: Int) {
        guard let c = check?.check, c.isChoose, let options = c.options, options.indices.contains(index) else { return }
        deliver(Given(text: options[index], display: options[index], spoken: false, option: index, pronunciation: nil))
    }

    func submitTyped() {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        deliver(Given(text: t, display: t, spoken: false, option: nil, pronunciation: nil))
    }

    /// The mic button: resumes listening after a silent turn, or tap-to-talk (open / end the turn).
    func micTapped() {
        if waitingForTap {
            micUnavailable = false
            resumeWait()
        } else {
            engine.tapToTalk()
        }
    }

    func toggleHandsFree() {
        engine.handsFree.toggle()
        // Switched to hands-free while a tap-to-talk turn is waiting: open the mic now.
        if engine.handsFree, engine.phase == .listening, !AudioEngine.shared.isListening { engine.tapToTalk() }
    }

    /// Tapping a phrase replays it in her voice (not while she's mid-sentence, so lines never overlap).
    func replay(_ target: String) {
        let text = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, canReplay else { return }
        Task { try? await VoiceService.shared.speak(text, kind: .phrase) }
    }

    var canReplay: Bool {
        switch engine.phase {
        case .tutorSpeaking, .thinking, .reconnecting, .learnerSpeaking: return false
        case .listening:
            // The open mic would hear the live video tutor on the phone speaker (WebKit audio isn't
            // echo-cancelled) and take her replay as the learner's answer.
            if AudioEngine.shared.isListening, LiveTutorController.shared.state == .live, !AudioRouteInfo.usesHeadphones { return false }
            return working == nil
        default: return working == nil
        }
    }

    private func deliver(_ g: Given) {
        guard acceptingAnswer, working == nil, !closed else { return }
        pending = g
        typed = ""
        // Resolves whichever wait is open: an engine turn, the "tap to answer" wait, or her prompt.
        engine.submitTyped(g.display)
        if engine.phase == .tutorSpeaking { VoiceService.shared.stop() }
        resumeWait()
    }

    private func takePending() -> Given? {
        defer { pending = nil }
        return pending
    }

    private func resumeWait() {
        if let c = waitContinuation {
            waitContinuation = nil
            c.resume()
        }
    }

    // MARK: - Lesson script

    private func run() async {
        do {
            try await loadPlan()
            guard let plan else { return }
            let saved = await resumeLoad?.value
            try Task.checkCancellation()
            let resume = saved.flatMap { applyResume($0.state, plan: plan) }
            screen = .lesson
            if let resume {
                // Welcome back instead of the intro, then carry on where we were.
                try await engine.say(welcomeBackLine(plan, next: resume.start), bargeIn: false)
            } else {
                let intro = (plan.intro ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !intro.isEmpty { try await engine.say(intro, bargeIn: false) }
            }
            for (i, stage) in plan.stages.enumerated() {
                if let resume, i < resume.start || restoredDone.contains(stage.id) { continue }
                let atCheck = (resume?.start == i) ? (resume?.check ?? 0) : 0
                try await runStage(i, stage, resumeAtCheck: atCheck)
                stagesCompleted += 1
                completedStageIds.append(stage.id)
                doneStageIndices.insert(i)
                resumeStageIndex = nextStageIndex(after: i, plan: plan)
                resumeCheckIndex = 0
                saveResume()
            }
            try await finish()
        } catch {
            if closed || error is CancellationError { return }
            print("⚠️ Classroom call stopped: \(error)")
            showBlocked(Self.blockReason(for: error))
        }
    }

    private func loadPlan() async throws {
        let layer = lesson.sourceLayer
        var loaded: ClassroomPlanPrefetch.Loaded?
        if let task = ClassroomPlanPrefetch.take(layerCode: layer.code) {
            loaded = try? await task.value
        }
        if loaded == nil {
            let cards = await TutorBrainService.shared.cardsForLayer(layer)
            guard !cards.isEmpty else { throw ClassroomCallError.noContent }
            let shared = TutorBrainService.shared.sharedFields(layerCode: layer.code, cards: cards)
            let plan = try await engine.retrying { try await TutorBrainService.shared.lessonPlan(shared) }
            loaded = .init(shared: shared, plan: plan)
        }
        try Task.checkCancellation()
        guard let loaded else { throw ClassroomCallError.noContent }
        // Keep only checks the client can run; a stage without checks still teaches.
        let stages = loaded.plan.stages.map {
            BrainLessonStage(id: $0.id, title: $0.title, teach: $0.teach, checks: $0.checks.filter(\.isUsable))
        }
        guard !stages.isEmpty else { throw ClassroomCallError.noContent }
        let p = loaded.plan
        plan = BrainLessonPlan(layerCode: p.layerCode, title: p.title, immersion: p.immersion, intro: p.intro, stages: stages, recap: p.recap)
        shared = loaded.shared
        title = p.title
        self.stages = stages.enumerated().map { StageChip(id: "\($0.offset)-\($0.element.id)", title: $0.element.title) }
        engine.prefetch([p.intro ?? ""])
        print("🧠 Classroom call: \(p.title) — \(stages.count) stages")
    }

    private func runStage(_ index: Int, _ stage: BrainLessonStage, resumeAtCheck: Int = 0) async throws {
        withAnimation(.easeInOut(duration: 0.25)) {
            stageIndex = index
            phrases = []
            extras = []
            culture = nil
            reteach = nil
            check = nil
        }
        resumeStageIndex = index
        let skipChecks = min(max(resumeAtCheck, 0), stage.checks.count)
        resumeCheckIndex = skipChecks

        let all = stage.teach.phrases ?? []
        let extraPairs = (stage.teach.extras ?? []).filter { !$0.target.isEmpty }
        let cultureText = stage.teach.culture?.trimmingCharacters(in: .whitespacesAndNewlines)
        if skipChecks > 0 {
            // Resumed mid-stage: she already taught it — put it back on the whiteboard, then go on
            // with the next check.
            reveal(Array(all.indices), from: all)
            if !extraPairs.isEmpty { withAnimation(.easeOut(duration: 0.25)) { extras = extraPairs } }
            if let c = cultureText, !c.isEmpty { withAnimation(.easeOut(duration: 0.25)) { culture = c } }
        } else {
            // Teach: said sentence by sentence; each phrase appears on the whiteboard as she says it.
            let chunks = Self.teachChunks(stage.teach.text, phrases: all)
            engine.prefetch(chunks.map(\.text))
            var revealed = Set<Int>()
            for chunk in chunks {
                reveal(chunk.reveals.filter { !revealed.contains($0) }, from: all)
                revealed.formUnion(chunk.reveals)
                try await engine.say(chunk.text, bargeIn: false)
            }
            // Phrases the explanation didn't name: show and model each one.
            for i in all.indices where !revealed.contains(i) {
                reveal([i], from: all)
                revealed.insert(i)
                try await engine.say(all[i].target, bargeIn: false)
            }
            if !extraPairs.isEmpty { withAnimation(.easeOut(duration: 0.25)) { extras = extraPairs } }
            if let c = cultureText, !c.isEmpty {
                withAnimation(.easeOut(duration: 0.25)) { culture = c }
                try await engine.say(c, bargeIn: false)
            }
        }

        // Checks.
        var queue = stage.checks.dropFirst(skipChecks).map { QueuedCheck(check: $0, reteaches: 0) }
        let total = stage.checks.count
        var done = skipChecks
        while var head = queue.first {
            let (given, graded) = try await ask(head.check, number: done + 1, total: total, stageId: stage.id)
            answeredAny = true
            if given.spoken { inputs.spoken += 1 } else { inputs.typed += 1 }
            if given.option == nil, learnerLines.count < 12 { learnerLines.append(given.display) }

            if graded.correct {
                if head.reteaches == 0 { counts.firstTry += 1 } else { counts.afterReteach += 1 }
                var line = "tutor.lesson.classroom.feedback_correct".localized
                let extra = head.check.isChoose ? head.check.explanation : graded.feedback
                if let extra = extra?.trimmingCharacters(in: .whitespacesAndNewlines), !extra.isEmpty { line += " " + extra }
                try await engine.say(line, bargeIn: false)
                if let coach = Self.coachLine(given.pronunciation) { try await engine.say(coach, bargeIn: false) }
                try await pause()
                queue.removeFirst()
                done += 1
                resumeCheckIndex = done
                saveResume()
                withAnimation { reteach = nil }
                continue
            }

            if mistakes.count < 20 { mistakes.append(BrainMistake(expected: head.check.correctAnswerText, said: given.display)) }
            let answer = (graded.corrected?.isEmpty == false ? graded.corrected! : head.check.correctAnswerText)

            if head.reteaches < 2 {
                // Miss → she explains it a different way, then asks a new check for the same skill.
                var line = "tutor.lesson.classroom.feedback_incorrect".localized
                if let fb = graded.feedback?.trimmingCharacters(in: .whitespacesAndNewlines), !fb.isEmpty { line += " " + fb }
                try await engine.say(line, bargeIn: false)
                head.reteaches += 1
                retaughtStages.insert(stage.id)
                let r = try await fetchReteach(stageId: stage.id, check: head.check, learnerAnswer: given.display)
                withAnimation(.easeOut(duration: 0.25)) {
                    reteach = Reteach(text: r.text, example: r.example)
                    check = nil
                }
                try await engine.say(r.text, bargeIn: false)
                if let ex = r.example, !ex.target.isEmpty { try await engine.say(ex.target, bargeIn: false) }
                if let nc = r.check, nc.isUsable { head.check = nc }
                queue[0] = head
                saveResume()
            } else {
                // Third miss: she gives the answer and moves on — a miss is never a dead end.
                check?.verdict = .revealed
                check?.correctAnswer = answer
                counts.failed += 1
                try await engine.say("classroom.call.answer_is".localized(with: ["answer": answer]), bargeIn: false)
                try await pause()
                queue.removeFirst()
                done += 1
                resumeCheckIndex = done
                saveResume()
                withAnimation { reteach = nil }
            }
        }
    }

    /// Asks one check and returns the graded answer. The check card stays on the whiteboard.
    private func ask(_ c: BrainCheck, number: Int, total: Int, stageId: String) async throws -> (Given, Graded) {
        withAnimation(.easeOut(duration: 0.25)) {
            check = CheckState(check: c, number: number, total: total)
        }
        typed = ""
        pending = nil
        acceptingAnswer = true
        defer { acceptingAnswer = false; waitingForTap = false }

        // Answering over her prompt is fine (barge-in): those words become the answer.
        try await engine.say(c.prompt)
        while true {
            let given = try await nextAnswer(for: c)
            check?.learnerAnswer = given.display

            if c.isChoose {
                guard let options = c.options, let idx = given.option ?? Self.closestOption(given.text, options: options) else {
                    // Said something that isn't one of the options: ask again, nothing counted.
                    try await engine.say("classroom.call.pick_option".localized, bargeIn: false)
                    continue
                }
                let correct = idx == c.correctIndex
                check?.selectedOption = idx
                check?.verdict = correct ? .correct : .wrong
                return (given, Graded(correct: correct, feedback: nil, corrected: nil))
            }

            // produce — pronunciation was scored against expected[0] (Pro/Premium only).
            if let p = given.pronunciation, let ref = Self.reference(for: c) {
                check?.pronunciation = p
                let key = BrainAnswerMatcher.normalize(ref)
                bestScores[key] = max(bestScores[key] ?? 0, p.overall)
            }
            let graded = try await grade(given.text, check: c)
            check?.verdict = graded.correct ? .correct : .wrong
            check?.feedback = graded.feedback
            return (given, graded)
        }
    }

    /// Waits for the learner: voice (hands-free or tap-to-talk), an option tap or typing.
    private func nextAnswer(for c: BrainCheck) async throws -> Given {
        var silences = 0
        while true {
            if let p = takePending() { return p }
            if micUnavailable || (silences >= 2 && engine.handsFree) {
                // Re-prompted once already — wait for a tap or typing instead of reopening the mic.
                waitingForTap = true
                await withCheckedContinuation { waitContinuation = $0 }
                waitingForTap = false
                if closed { throw CancellationError() }
                if let p = takePending() { return p }
                silences = 1   // mic tapped: one more listen, no second re-prompt
            }
            let outcome: ConversationEngine.Outcome
            do {
                outcome = try await engine.listen(reference: Self.reference(for: c))
            } catch {
                if closed || error is CancellationError { throw CancellationError() }
                if case SpeechError.notSignedIn = error { throw error }
                // Mic off / unusable: typing and options still work.
                print("⚠️ Classroom call: mic unavailable — \(error)")
                micUnavailable = true
                continue
            }
            if let p = takePending() { return p }
            switch outcome {
            case .answered(let a):
                return Given(text: a.text, display: a.display, spoken: a.spoken, option: nil, pronunciation: a.pronunciation)
            case .silent:
                silences += 1
                if silences == 1 { try await engine.say("voice.didnt_catch".localized, bargeIn: false) }
            }
        }
    }

    /// Local word-match first; `check_answer` only when that is inconclusive.
    private func grade(_ answer: String, check c: BrainCheck) async throws -> Graded {
        let expected = c.expected ?? []
        switch BrainAnswerMatcher.verdict(answer: answer, expected: expected) {
        case .correct:
            return Graded(correct: true, feedback: nil, corrected: nil)
        case .wrong:
            return Graded(correct: false, feedback: c.hint, corrected: nil)
        case .inconclusive:
            working = "brain.lesson.checking".localized
            defer { working = nil }
            let r = try await engine.retrying {
                try await TutorBrainService.shared.checkAnswer(prompt: c.prompt, expected: expected, learnerAnswer: answer)
            }
            return Graded(correct: r.correct, feedback: r.feedback, corrected: r.corrected)
        }
    }

    private func fetchReteach(stageId: String, check c: BrainCheck, learnerAnswer: String) async throws -> BrainReteach {
        guard let shared else { throw ClassroomCallError.noContent }
        working = "brain.lesson.reteach_loading".localized
        defer { working = nil }
        let r = try await engine.retrying {
            try await TutorBrainService.shared.reteach(shared, stageId: stageId, check: c, learnerAnswer: learnerAnswer)
        }
        if !r.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return r }
        // The brain answered but without an explanation: use what the check itself carries.
        let parts = [c.explanation, c.hint].compactMap { $0 }.filter { !$0.isEmpty }
        let text = parts.isEmpty
            ? "brain.lesson.reteach_fallback".localized(with: ["answer": c.correctAnswerText])
            : parts.joined(separator: " ")
        return BrainReteach(text: text, example: r.example, check: r.check)
    }

    private func finish() async throws {
        guard let plan else { return }
        // Finished: nothing to resume any more.
        finishedLesson = true
        LearningSessionStore.shared.delete(kind: .lesson, layerCode: lesson.sourceLayer.code)
        withAnimation(.easeInOut(duration: 0.3)) {
            check = nil
            reteach = nil
            stageIndex = stages.count
            recap = buildRecap(plan)
            screen = .finished
        }
        // Same completion + tracking + profile paths as before (unlock behaviour unchanged).
        lesson.markLessonCompletionForUnlocking()
        LearningTracker.shared.recordLessonCompleted()
        sendProfileUpdate()
        try await engine.say("classroom.call.closing".localized, bargeIn: false)
    }

    private func sendProfileUpdate() {
        guard !profileSent, let plan else { return }
        profileSent = true
        // Only this sitting (see `profileBaseline`).
        let b = profileBaseline
        var c = counts, inp = inputs
        if let b {
            c.firstTry -= b.counts.firstTry; c.afterReteach -= b.counts.afterReteach; c.failed -= b.counts.failed
            inp.spoken -= b.inputs.spoken; inp.typed -= b.inputs.typed
        }
        let newMistakes = Array(mistakes.dropFirst(b?.mistakes ?? 0))
        let newLines = Array(learnerLines.dropFirst(b?.lines ?? 0))
        let newRetaught = retaughtStages.subtracting(b?.retaught ?? [])
        let events = BrainSessionEvents(
            durationSec: Int(Date().timeIntervalSince(startedAt)),
            stagesCompleted: max(stagesCompleted - (b?.stages ?? 0), 0),
            stagesTotal: plan.stages.count,
            checks: c,
            retaughtStages: Array(newRetaught),
            mistakes: newMistakes,
            inputs: inp,
            learnerLines: newLines.isEmpty ? nil : newLines,
            reteachHelped: newRetaught.isEmpty ? nil : c.afterReteach > 0
        )
        let code = lesson.sourceLayer.code
        Task { await TutorBrainService.shared.profileUpdate(source: "lesson", layerCode: code, events: events) }
    }

    private func showBlocked(_ reason: BlockReason) {
        acceptingAnswer = false
        working = nil
        engine.close()
        withAnimation { screen = .blocked(reason) }
        if plan != nil, answeredAny { sendProfileUpdate() }
    }

    // MARK: - Resume where you left off

    /// Restores a saved sitting. Returns where to carry on, or nil to start fresh.
    private func applyResume(_ s: LessonResumeState, plan: BrainLessonPlan) -> (start: Int, check: Int)? {
        let ids = plan.stages.map(\.id)
        guard !ids.isEmpty else { return nil }
        var done = Set(s.completedStageIds).intersection(ids)
        var start: Int
        var check = 0
        if s.planStageIds == ids {
            start = min(max(s.stageIndex, 0), ids.count)
            for i in 0..<start { done.insert(ids[i]) }
            if start < ids.count { check = min(max(s.checkIndex, 0), plan.stages[start].checks.count) }
        } else {
            // The plan changed: keep the counts, start at the first stage not done yet.
            start = ids.firstIndex { !done.contains($0) } ?? ids.count
        }
        guard !done.isEmpty || check > 0 else { return nil }

        counts = s.counts
        mistakes = s.mistakes
        retaughtStages = Set(s.retaughtStages)
        bestScores = s.bestScores
        learnerLines = s.learnerLines
        if let i = s.inputs { inputs = i }
        elapsedBase = TimeInterval(max(s.elapsedSec, 0))
        restoredDone = done
        completedStageIds = ids.filter { done.contains($0) }
        stagesCompleted = completedStageIds.count
        profileBaseline = (counts, inputs, mistakes.count, learnerLines.count, retaughtStages, stagesCompleted)
        resumeStageIndex = start
        resumeCheckIndex = check
        let doneIdx = Set(ids.indices.filter { done.contains(ids[$0]) })
        let covered = plan.stages.enumerated().filter { doneIdx.contains($0.offset) }.flatMap { $0.element.teach.phrases ?? [] }
        withAnimation(.easeOut(duration: 0.25)) {
            doneStageIndices = doneIdx
            coveredPhrases = covered
            stageIndex = min(start, max(stages.count - 1, 0))
        }
        print("🔁 Classroom call: resuming \(lesson.sourceLayer.code) at stage \(start + 1)/\(ids.count), check \(check) (\(done.count) done)")
        return (start, check)
    }

    /// "Welcome back! We'd done X and Y. Let's carry on with Z." (UI / base language).
    private func welcomeBackLine(_ plan: BrainLessonPlan, next: Int) -> String {
        let doneTitles = plan.stages.filter { restoredDone.contains($0.id) }.map(\.title).filter { !$0.isEmpty }
        let formatter = ListFormatter()
        formatter.locale = Locale(identifier: LocalizationService.shared.currentLanguage)
        let doneText = formatter.string(from: doneTitles) ?? doneTitles.joined(separator: ", ")
        let nextTitle = plan.stages.indices.contains(next) ? plan.stages[next].title : nil
        if let nextTitle, !nextTitle.isEmpty {
            if doneTitles.isEmpty { return "resume.lesson_welcome_back_next".localized(with: ["next": nextTitle]) }
            return "resume.welcome_back_lesson".localized(with: ["done": doneText, "next": nextTitle])
        }
        return "resume.lesson_welcome_back_finish".localized(with: ["done": doneText])
    }

    private func nextStageIndex(after i: Int, plan: BrainLessonPlan) -> Int {
        var j = i + 1
        while j < plan.stages.count, restoredDone.contains(plan.stages[j].id) { j += 1 }
        return j
    }

    /// Saves where the lesson stands (debounced; immediate on close). Never blocks.
    private func saveResume(immediate: Bool = false) {
        guard let plan, !finishedLesson else { return }
        var s = LessonResumeState()
        s.planStageIds = plan.stages.map(\.id)
        s.stageIndex = resumeStageIndex
        s.completedStageIds = completedStageIds
        s.checkIndex = resumeCheckIndex
        s.counts = counts
        s.mistakes = Array(mistakes.suffix(20))
        s.retaughtStages = Array(retaughtStages)
        s.bestScores = bestScores
        s.learnerLines = Array(learnerLines.suffix(12))
        s.elapsedSec = Int(elapsedBase + Date().timeIntervalSince(startedAt))
        s.inputs = inputs
        LearningSessionStore.shared.save(s, kind: .lesson, layerCode: lesson.sourceLayer.code, immediate: immediate)
    }

    // MARK: - Helpers

    private func reveal(_ indices: [Int], from all: [BrainPhrase]) {
        guard !indices.isEmpty else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            for i in indices where all.indices.contains(i) { phrases.append(all[i]) }
        }
    }

    /// A short beat so the learner can read the verdict before the whiteboard moves on.
    private func pause() async throws {
        try await Task.sleep(nanoseconds: 700_000_000)
    }

    private func buildRecap(_ plan: BrainLessonPlan) -> [RecapItem] {
        var pairs = plan.recap ?? []
        if pairs.isEmpty {
            pairs = plan.stages.flatMap { ($0.teach.phrases ?? []).map { BrainPair(target: $0.target, base: $0.base) } }
        }
        var seen = Set<String>()
        return pairs.compactMap { p in
            let key = BrainAnswerMatcher.normalize(p.target)
            guard !key.isEmpty, seen.insert(key).inserted else { return nil }
            let score = bestScores
                .filter { $0.key == key || BrainAnswerMatcher.bestScore(answer: $0.key, expected: [p.target]) >= 0.88 }
                .map(\.value)
                .max()
            return RecapItem(target: p.target, base: p.base, score: score)
        }
    }

    /// The phrase being practised — sent ONLY as the pronunciation reference, never to bias recognition.
    nonisolated static func reference(for c: BrainCheck) -> String? {
        guard c.isProduce, let first = c.expected?.first else { return nil }
        return BrainAnswerMatcher.alternates([first]).first
    }

    /// The option the learner said, if it's clearly one of them.
    nonisolated static func closestOption(_ said: String, options: [String]) -> Int? {
        let scores = options.map { BrainAnswerMatcher.bestScore(answer: said, expected: [$0]) }
        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[best] >= 0.5 else { return nil }
        return best
    }

    /// One short coaching sentence on the weakest word when the overall score is under 70.
    static func coachLine(_ p: PronunciationScore?) -> String? {
        guard let p, p.overall < 70,
              let weakest = p.words.filter({ !$0.word.isEmpty }).min(by: { $0.accuracy < $1.accuracy }) else { return nil }
        return "classroom.call.coach_word".localized(with: ["word": weakest.word])
    }

    nonisolated static func blockReason(for error: Error) -> BlockReason {
        if let e = error as? TutorBrainService.BrainError, case .http(let code, _) = e {
            if code == 429 { return .dailyLimit }
            if code == 403 { return .needsPlan }
        }
        return .unavailable
    }

    // MARK: Teach text → spoken chunks

    nonisolated struct TeachChunk: Equatable {
        var text: String
        /// Indices of phrases that appear on the whiteboard as this chunk starts.
        var reveals: [Int]
    }

    /// Splits `teach.text` into sentences, merging those that don't introduce a new phrase, so each
    /// phrase can appear on the whiteboard right as she starts saying it.
    nonisolated static func teachChunks(_ text: String, phrases: [BrainPhrase]) -> [TeachChunk] {
        let norms = phrases.map { " " + BrainAnswerMatcher.normalize($0.target) + " " }
        var out: [TeachChunk] = []
        var seen = Set<Int>()
        for sentence in splitSentences(text) {
            let ns = " " + BrainAnswerMatcher.normalize(sentence) + " "
            let hits = norms.indices.filter { !seen.contains($0) && norms[$0].count > 2 && ns.contains(norms[$0]) }
            if hits.isEmpty, let last = out.last, last.text.count + sentence.count < 240 {
                out[out.count - 1].text += " " + sentence
            } else {
                out.append(TeachChunk(text: sentence, reveals: hits))
                seen.formUnion(hits)
            }
        }
        return out
    }

    /// Sentence split that never breaks inside a **bold** target phrase.
    nonisolated static func splitSentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inBold = false
        let chars = Array(text)
        func flush() {
            let s = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces).isEmpty { result.append(s) }
            current = ""
        }
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "*", i + 1 < chars.count, chars[i + 1] == "*" {
                inBold.toggle()
                current += "**"
                i += 2
                continue
            }
            if ch.isNewline, !inBold { flush(); i += 1; continue }
            current.append(ch)
            if !inBold, ".!?…。！？".contains(ch) {
                let next: Character = i + 1 < chars.count ? chars[i + 1] : " "
                if next.isWhitespace || "。！？".contains(ch) { flush() }
            }
            i += 1
        }
        flush()
        return result
    }
}

nonisolated enum ClassroomCallError: Error {
    case noContent
}

// MARK: - Plan prefetch (while the layer celebration is on screen)

/// Starts `lesson_plan` early so the call opens without a wait. One-shot per layer: the call screen
/// takes it; if it failed, the screen fetches again (with honest retry).
@MainActor
enum ClassroomPlanPrefetch {
    nonisolated struct Loaded: Sendable {
        let shared: BrainShared
        let plan: BrainLessonPlan
    }

    private static var tasks: [String: Task<Loaded, Error>] = [:]

    private static func key(_ layerCode: String) -> String {
        let s = UserSession.shared
        return [layerCode.lowercased(), s.baseLanguage.code, s.targetLanguage.code, s.activeTutor.id].joined(separator: "|")
    }

    static func start(layer: Layer) {
        let k = key(layer.code)
        guard tasks[k] == nil else { return }
        tasks[k] = Task {
            let cards = await TutorBrainService.shared.cardsForLayer(layer)
            guard !cards.isEmpty else { throw ClassroomCallError.noContent }
            let shared = TutorBrainService.shared.sharedFields(layerCode: layer.code, cards: cards)
            let plan = try await TutorBrainService.shared.lessonPlan(shared)
            return Loaded(shared: shared, plan: plan)
        }
    }

    static func take(layerCode: String) -> Task<Loaded, Error>? {
        tasks.removeValue(forKey: key(layerCode))
    }
}
