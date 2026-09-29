// TutorLessonViewModel.swift
// LayRuna — Classroom-style tutor lesson: instruction beats + timed multiple choice.

import Foundation
import SwiftUI
import Combine

struct TutorLessonPreparedPayload: Sendable {
    let plan: TutorLessonPlan
    let highlightTerms: [String]
}

@MainActor
enum TutorLessonPrefetch {
    /// Build structured lesson while the completion celebration is visible.
    static func preparePostLayer(completedLayer: Layer) async -> TutorLessonPreparedPayload {
        let layer = TutorLessonEligibility.layerWithVocabulary(completedLayer)
        let plan = await TutorLessonPlanService.lessonPlanForPostLayer(completedLayer: layer)
        let terms = TutorLessonEligibility.targetVocabulary(from: layer)
        return TutorLessonPreparedPayload(plan: plan, highlightTerms: terms)
    }
}

@MainActor
final class TutorLessonViewModel: ObservableObject {
    
    enum FlowPhase: Equatable {
        case loading
        /// Tutor audio / TTS for current instruction segment
        case playingInstruction
        /// User taps Continue after reading / hearing the beat
        case instructionContinue
        /// MCQ visible; countdown optional
        case questionCountdown
        /// User chose an option; show correct/incorrect + explanation
        case questionFeedback
        /// Lesson beats done; show deck vocabulary + practice vocabulary CTA
        case vocabularyRecap
        /// User exited early (`stopPlayback`) or dismissed after recap
        case finished

        // MARK: Tutor-brain lesson (ai-tutor `lesson_plan`)
        /// Tutor's personalised opening line.
        case brainIntro
        /// Stage teaching: explanation, phrases, culture note.
        case brainTeach
        /// A check (choose / produce) is waiting for the learner.
        case brainCheck
        /// Grading a produce answer (local match inconclusive → `check_answer`).
        case brainGrading
        /// Result of the last check.
        case brainFeedback
        /// Fetching a new explanation after a miss (`lesson_reteach`).
        case brainReteachLoading
        /// Showing the re-explanation + example before the new check.
        case brainReteach

        var isBrain: Bool {
            switch self {
            case .brainIntro, .brainTeach, .brainCheck, .brainGrading, .brainFeedback, .brainReteachLoading, .brainReteach:
                return true
            default:
                return false
            }
        }
    }

    // MARK: - Tutor-brain lesson state

    /// A check queued in the current stage, with how many times it has been re-taught.
    struct BrainQueuedCheck {
        var check: BrainCheck
        var reteaches: Int
    }

    /// Non-nil when the lesson is driven by the shared tutor brain.
    @Published var brainPlan: BrainLessonPlan?
    @Published var brainStageIndex: Int = 0
    @Published var brainCurrentCheck: BrainCheck?
    @Published var brainSelectedOption: Int?
    @Published var brainAnswerCorrect: Bool?
    @Published var brainFeedbackText: String = ""
    @Published var brainCorrectAnswer: String = ""
    @Published var brainTypedAnswer: String = ""
    @Published var brainIsRecording: Bool = false
    @Published var brainIsTranscribing: Bool = false
    @Published var brainReteachText: String = ""
    @Published var brainReteachExample: BrainPair?
    /// Checks passed / total in the current stage (for the small dots under the stage title).
    @Published var brainStageChecksDone: Int = 0
    @Published var brainStageChecksTotal: Int = 0

    var brainShared: BrainShared?
    var brainQueue: [BrainQueuedCheck] = []
    var brainLastAnswer: String = ""
    var brainStartedAt = Date()
    var brainCounts = BrainCheckCounts()
    var brainInputs = BrainInputs()
    var brainMistakes: [BrainMistake] = []
    var brainRetaughtStages: Set<String> = []
    var brainStagesCompleted: Int = 0
    var brainAnsweredAny = false
    var brainProfileSent = false
    var brainSpeechToken = UUID()
    
    let kind: TutorLessonKind
    private let scriptSourceLayer: Layer
    private let trackingLayerCode: String
    private let prefetched: TutorLessonPreparedPayload?
    private let entryLayer: Layer?
    
    @Published var flowPhase: FlowPhase = .loading
    @Published var stepIndex: Int = 0
    @Published var segments: [TutorLessonSegment] = []
    @Published var lessonTitle: String = ""
    @Published var highlightTerms: [String] = []

    // MARK: - Step prefetch (reduce buffering between beats)
    private struct PrefetchedInstruction {
        let spokenText: String
        let baseTranslation: String
        let speechLanguageCode: String
        let audioData: Data?
    }
    /// Prefetched instruction payloads keyed by step index.
    private var instructionPrefetchCache: [Int: PrefetchedInstruction] = [:]
    /// Background task that prefetches the upcoming instruction (usually step N+1).
    private var instructionPrefetchTask: Task<Void, Never>?
    /// Step index that the current `instructionPrefetchTask` targets.
    private var instructionPrefetchTargetIndex: Int?
    
    @Published var timeRemaining: Int = 0
    @Published var selectedOptionIndex: Int?
    @Published var answerWasCorrect: Bool?
    
    @Published var attributedInstruction: AttributedString = ""
    /// Base-language translation shown under spoken target-language lesson text.
    @Published var instructionBaseTranslation: String = ""
    @Published var currentPrompt: String = ""
    @Published var currentOptions: [String] = []
    @Published var currentExplanation: String = ""

    /// Exact vocabulary for this lesson's layer (same source as flashcards / curriculum fallback).
    var lessonVocabularyRecap: [LayerFlashcard] {
        let layer = TutorLessonEligibility.layerWithVocabulary(scriptSourceLayer)
        return layer.flashcards.sorted { $0.sortOrder < $1.sortOrder }
    }
    
    private var questionTimerTask: Task<Void, Never>?
    /// MCQ feedback TTS; cancelled when leaving feedback so it cannot overlap the next instruction.
    private var feedbackSpeechTask: Task<Void, Never>?
    /// Invalidates in-flight instruction translate/TTS work when user skips or advances.
    private var instructionPlaybackToken = UUID()
    private var playbackStopped: Bool = false
    /// Prevents duplicate `runLesson()` / overlapping speech when SwiftUI fires `onAppear` more than once.
    private var didRunLesson: Bool = false
    /// Blocks double Continue taps from advancing two steps and stacking speech.
    private var isAdvancingLessonStep: Bool = false
    
    /// Post-layer (optionally with prefetch from celebration screen).
    init(
        postLayerCompleted completedLayer: Layer,
        prefetched: TutorLessonPreparedPayload? = nil
    ) {
        self.kind = .postLayer
        let layer = TutorLessonEligibility.layerWithVocabulary(completedLayer)
        self.scriptSourceLayer = layer
        self.trackingLayerCode = layer.code
        self.prefetched = prefetched
        self.entryLayer = nil
        
        if let p = prefetched {
            self.segments = p.plan.validatedSegments()
            self.lessonTitle = p.plan.title
            self.highlightTerms = p.highlightTerms
        } else {
            self.highlightTerms = TutorLessonEligibility.targetVocabulary(from: layer)
        }
    }
    
    /// Pre-layer recap: `previousLayer` vocabulary, `entryLayer` for cache/seen keys.
    init(preLayerRecap previousLayer: Layer, entryLayer: Layer) {
        self.kind = .preLayer
        let prev = TutorLessonEligibility.layerWithVocabulary(previousLayer)
        self.scriptSourceLayer = prev
        self.trackingLayerCode = entryLayer.code
        self.prefetched = nil
        self.entryLayer = entryLayer
        self.highlightTerms = TutorLessonEligibility.targetVocabulary(from: prev)
    }
    
    func markSeenImmediately() {
        TutorLessonEligibility.markLessonSeen(
            kind: kind,
            layerCode: trackingLayerCode,
            tutorId: UserSession.shared.activeTutor.id,
            baseCode: UserSession.shared.baseLanguage.code,
            targetCode: UserSession.shared.targetLanguage.code
        )
    }
    
    func runLesson() async {
        guard !didRunLesson else { return }
        if case .preLayer = kind, entryLayer == nil { return }
        didRunLesson = true
        playbackStopped = false
        clearInstructionPrefetch()
        flowPhase = .loading

        // New flow: the shared tutor brain (same lesson as the web app). Falls back to the
        // existing scripted lesson below if the plan can't be fetched.
        if kind == .postLayer, await startBrainLessonIfAvailable() {
            return
        }
        if playbackStopped { return }

        if segments.isEmpty {
            switch kind {
            case .postLayer:
                let plan = await TutorLessonPlanService.lessonPlanForPostLayer(completedLayer: scriptSourceLayer)
                segments = plan.validatedSegments()
                lessonTitle = plan.title
            case .preLayer:
                guard let entry = entryLayer else {
                    didRunLesson = false
                    flowPhase = .finished
                    return
                }
                let plan = await TutorLessonPlanService.lessonPlanForPreLayerReview(
                    previousLayer: scriptSourceLayer,
                    entryLayer: entry
                )
                segments = plan.validatedSegments()
                lessonTitle = plan.title
            }
            highlightTerms = TutorLessonEligibility.targetVocabulary(from: scriptSourceLayer)
            if segments.isEmpty {
                let rescue = TutorLessonPlanService.deterministicFallbackPlan(
                    layer: scriptSourceLayer,
                    preLayer: kind == .preLayer
                )
                segments = rescue.validatedSegments()
                lessonTitle = rescue.title
            }
        }
        
        guard !segments.isEmpty else {
            flowPhase = .finished
            return
        }
        
        ElevenLabsService.shared.beginLessonPlaybackSessionCoalescing()
        
        stepIndex = 0
        await presentStep(at: 0)
    }
    
    /// User finished an instruction beat — move on.
    func continueFromInstruction() async {
        guard flowPhase == .instructionContinue else { return }
        guard !isAdvancingLessonStep else { return }
        isAdvancingLessonStep = true
        defer { isAdvancingLessonStep = false }
        stopLessonSpeechOutputs()
        stepIndex += 1
        await presentStep(at: stepIndex)
    }
    
    /// User finished reading feedback on a question.
    func continueFromQuestionFeedback() async {
        guard flowPhase == .questionFeedback else { return }
        guard !isAdvancingLessonStep else { return }
        isAdvancingLessonStep = true
        defer { isAdvancingLessonStep = false }
        cancelQuestionTimer()
        feedbackSpeechTask?.cancel()
        feedbackSpeechTask = nil
        stopLessonSpeechOutputs()
        selectedOptionIndex = nil
        answerWasCorrect = nil
        stepIndex += 1
        await presentStep(at: stepIndex)
    }
    
    func selectOption(_ index: Int) {
        guard flowPhase == .questionCountdown else { return }
        guard let seg = segments[safe: stepIndex], seg.isMCQ else { return }
        guard let correct = seg.correctIndex, let options = seg.options else { return }
        guard index >= 0 && index < options.count else { return }
        
        cancelQuestionTimer()
        selectedOptionIndex = index
        answerWasCorrect = (index == correct)
        flowPhase = .questionFeedback
        currentExplanation = seg.explanation ?? ""
        
        feedbackSpeechTask?.cancel()
        feedbackSpeechTask = Task { [weak self] in
            guard let self else { return }
            let line = answerWasCorrect == true
                ? "tutor.lesson.classroom.feedback_correct".localized
                : "tutor.lesson.classroom.feedback_incorrect".localized
            let explain = seg.explanation ?? ""
            let spoken = explain.isEmpty ? line : "\(line) \(explain)"
            await self.speakFeedback(spoken)
        }
    }
    
    /// Skip waiting for instruction audio (user reads the text instead).
    func skipInstructionAudio() {
        guard flowPhase == .playingInstruction else { return }
        // Invalidate any in-flight translate/TTS chain for this step.
        instructionPlaybackToken = UUID()
        stopLessonSpeechOutputs()
        guard !isAdvancingLessonStep else { return }
        isAdvancingLessonStep = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isAdvancingLessonStep = false }
            self.stepIndex += 1
            await self.presentStep(at: self.stepIndex)
        }
    }
    
    func stopPlayback() {
        playbackStopped = true
        brainHandleStop()
        cancelQuestionTimer()
        feedbackSpeechTask?.cancel()
        feedbackSpeechTask = nil
        stopLessonSpeechOutputs()
        clearInstructionPrefetch()
        if flowPhase != .finished {
            flowPhase = .finished
        }
    }
    
    private func stopLessonSpeechOutputs() {
        ElevenLabsService.shared.stop()
        SpeechSynthesizerService.shared.stop()
    }

    /// Speak a single vocabulary item in the user's target language (tutor voice).
    func speakVocabularyWord(_ targetText: String) {
        let text = targetText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stopLessonSpeechOutputs()
        let lang = UserSession.shared.targetLanguage.code
        let tutorId = UserSession.shared.activeTutor.id
        Task {
            await ElevenLabsService.shared.speak(text, language: lang, personalityId: tutorId)
        }
    }

    /// Marks this tutor lesson as completed for classroom unlocking.
    ///
    /// Classroom unlock is driven by `UserDefaults` keys:
    /// - `layer_progress_<layerCode>` must be >= 0.9
    /// - `lesson_completed_<layerCode>` must be true
    /// - `cafe_completed_<layerCode>` must be true (between-group unlock)
    ///
    /// The flag is also saved to `layer_progress.lesson_completed` so it survives reinstalls
    /// and new devices (and is shared with the web app).
    @MainActor
    func markLessonCompletionForUnlocking() {
        let code = scriptSourceLayer.code
        LocalProgressStore.setLessonCompleted(code, true)
        ProgressService.shared.touchProgressHydrationToken()
        print("✅ Tutor lesson completed → unlocking: lesson_completed_\(code)=true")
        Task { await ProgressService.shared.saveLessonCompletion(layerCode: code) }
    }

    private func clearInstructionPrefetch() {
        instructionPrefetchTask?.cancel()
        instructionPrefetchTask = nil
        instructionPrefetchTargetIndex = nil
        instructionPrefetchCache.removeAll()
    }

    private func scheduleInstructionPrefetch(after index: Int) {
        let nextIndex = index + 1
        guard let seg = segments[safe: nextIndex], seg.isInstruction, seg.instructionText != nil else {
            return
        }
        // If we already have audio cached, do not start a new job.
        if let cached = instructionPrefetchCache[nextIndex], cached.audioData != nil {
            return
        }

        // Don't cancel a prefetch that is still needed for the upcoming current step.
        if instructionPrefetchTargetIndex == nextIndex, instructionPrefetchTask != nil {
            return
        }

        instructionPrefetchTask?.cancel()
        instructionPrefetchTargetIndex = nextIndex
        instructionPrefetchTask = Task { [weak self] in
            guard let self else { return }
            await self.prefetchInstruction(at: nextIndex)
        }
    }

    private func prefetchInstruction(at index: Int) async {
        // Prevent doing work if the user already stopped the lesson.
        guard !playbackStopped, !Task.isCancelled else { return }
        guard let seg = segments[safe: index], seg.isInstruction, let text = seg.instructionText else { return }

        // Translate first (target-language script), then fetch ElevenLabs audio for that exact spoken text.
        let existing = instructionPrefetchCache[index]
        let prepared: (spokenText: String, baseTranslation: String, speechLanguageCode: String)
        if let existing {
            prepared = (existing.spokenText, existing.baseTranslation, existing.speechLanguageCode)
        } else {
            prepared = await prepareInstructionForDisplayAndSpeech(from: text)
        }
        guard !playbackStopped, !Task.isCancelled else { return }

        // If we already had audio, nothing left to do.
        if existing?.audioData != nil {
            return
        }

        let personalityId = UserSession.shared.activeTutor.id
        let voiceId = ElevenLabsService.shared.voiceId(for: personalityId, language: prepared.speechLanguageCode)
        let audio = await ElevenLabsService.shared.fetchSpeechAudioDataFast(
            text: prepared.spokenText,
            voiceId: voiceId,
            timeoutSeconds: 10
        )
        guard !playbackStopped, !Task.isCancelled else { return }

        // If a newer prefetch replaced this one, stop early.
        guard instructionPrefetchTargetIndex == index else { return }

        instructionPrefetchCache[index] = PrefetchedInstruction(
            spokenText: prepared.spokenText,
            baseTranslation: prepared.baseTranslation,
            speechLanguageCode: prepared.speechLanguageCode,
            audioData: audio
        )
    }
    
    /// For highlighting MCQ options after submit.
    func correctIndexForCurrentStep() -> Int? {
        guard let seg = segments[safe: stepIndex], seg.isMCQ else { return nil }
        return seg.correctIndex
    }
    
    // MARK: - Steps
    
    private func presentStep(at index: Int) async {
        guard index < segments.count else {
            markLessonCompletionForUnlocking()
            LearningTracker.shared.recordLessonCompleted()
            flowPhase = .vocabularyRecap
            return
        }
        
        let seg = segments[index]
        if seg.isInstruction, let text = seg.instructionText {
            let playbackToken = UUID()
            instructionPlaybackToken = playbackToken
            // Ensure no overlap with prior clip (e.g. MCQ feedback still speaking) or double-advance races.
            stopLessonSpeechOutputs()
            // Show the script immediately so the UI does not feel stuck while translate + TTS fetch run.
            attributedInstruction = Self.buildHighlighted(text, terms: highlightTerms)
            instructionBaseTranslation = ""
            flowPhase = .playingInstruction

            // While the current beat is being processed, prefetch the next instruction beat
            // so advancing to step N+1 doesn't block on translation + ElevenLabs TTS.
            scheduleInstructionPrefetch(after: index)

            let cached = instructionPrefetchCache[index]
            if let cached {
                attributedInstruction = Self.buildHighlighted(cached.spokenText, terms: highlightTerms)
                instructionBaseTranslation = cached.baseTranslation
                await speakInstruction(
                    cached.spokenText,
                    languageCode: cached.speechLanguageCode,
                    preloadedAudioData: cached.audioData,
                    playbackToken: playbackToken
                )
            } else {
                let prepared = await prepareInstructionForDisplayAndSpeech(from: text)
                if playbackStopped { return }
                if instructionPlaybackToken != playbackToken { return }
                if stepIndex != index { return }
                if flowPhase != .playingInstruction { return }

                attributedInstruction = Self.buildHighlighted(prepared.spokenText, terms: highlightTerms)
                instructionBaseTranslation = prepared.baseTranslation

                await speakInstruction(
                    prepared.spokenText,
                    languageCode: prepared.speechLanguageCode,
                    preloadedAudioData: nil,
                    playbackToken: playbackToken
                )
            }
            if playbackStopped { return }
            if instructionPlaybackToken != playbackToken { return }
            if stepIndex != index { return }
            if flowPhase != .playingInstruction { return }
            flowPhase = .instructionContinue
            return
        }
        
        if seg.isMCQ,
           let prompt = seg.prompt,
           let options = seg.options,
           let correctIdx = seg.correctIndex,
           correctIdx >= 0, correctIdx < options.count {
            let trimmedOptions = options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard trimmedOptions.allSatisfy({ !$0.isEmpty }) else {
                stepIndex += 1
                await presentStep(at: stepIndex)
                return
            }
            currentPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            currentOptions = trimmedOptions
            currentExplanation = ""
            selectedOptionIndex = nil
            answerWasCorrect = nil
            attributedInstruction = ""
            instructionBaseTranslation = ""
            let secs = max(12, seg.thinkSeconds ?? 28)
            timeRemaining = secs
            flowPhase = .questionCountdown
            startQuestionTimer(totalSeconds: secs)
            return
        }
        
        // Skip malformed
        stepIndex += 1
        await presentStep(at: stepIndex)
    }
    
    private func speakInstruction(
        _ text: String,
        languageCode: String,
        preloadedAudioData: Data?,
        playbackToken: UUID
    ) async {
        if playbackStopped { return }
        if instructionPlaybackToken != playbackToken { return }
        let personalityId = UserSession.shared.activeTutor.id
        let voiceId = ElevenLabsService.shared.voiceId(for: personalityId, language: languageCode)
        print("🔊 Lesson TTS voice: tutor=\(personalityId) locale=\(languageCode) voiceId=\(voiceId)")

        let completedNormally = await withTaskGroup(of: Bool.self) { group in
            group.addTask { [weak self] in
                guard let self else { return true }
                if let preloadedAudioData {
                    await self.performInstructionSpeechFromPreloadedData(
                        text: text,
                        languageCode: languageCode,
                        data: preloadedAudioData,
                        playbackToken: playbackToken
                    )
                } else {
                    await self.performInstructionSpeech(
                        text: text,
                        languageCode: languageCode,
                        voiceId: voiceId,
                        playbackToken: playbackToken
                    )
                }
                return true
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 18_000_000_000)
                return false
            }
            let first = await group.next() ?? true
            group.cancelAll()
            return first
        }

        // Safety net: never leave lesson stuck in playing state/spinner.
        if !completedNormally && !playbackStopped {
            stopLessonSpeechOutputs()
            flowPhase = .instructionContinue
        }
    }

    private func performInstructionSpeechFromPreloadedData(
        text: String,
        languageCode: String,
        data: Data,
        playbackToken: UUID
    ) async {
        if playbackStopped { return }
        if Task.isCancelled { return }
        if instructionPlaybackToken != playbackToken { return }
        if flowPhase != .playingInstruction { return }
        ElevenLabsService.shared.prepareForPlayback()
        let ok = await ElevenLabsService.shared.playPreloadedLessonAudio(data)
        if playbackStopped || Task.isCancelled { return }
        if instructionPlaybackToken != playbackToken { return }
        if flowPhase != .playingInstruction { return }
        if !ok {
            await SpeechSynthesizerService.shared.speakAndWait(text, languageCode: languageCode)
        }
    }

    private func performInstructionSpeech(
        text: String,
        languageCode: String,
        voiceId: String,
        playbackToken: UUID
    ) async {
        if playbackStopped { return }
        if Task.isCancelled { return }
        if instructionPlaybackToken != playbackToken { return }
        if flowPhase != .playingInstruction { return }
        ElevenLabsService.shared.prepareForPlayback()
        if let data = await ElevenLabsService.shared.fetchSpeechAudioDataFast(
            text: text,
            voiceId: voiceId,
            timeoutSeconds: 10
        ) {
            if playbackStopped || Task.isCancelled { return }
            if instructionPlaybackToken != playbackToken { return }
            if flowPhase != .playingInstruction { return }
            let ok = await ElevenLabsService.shared.playPreloadedLessonAudio(data)
            if playbackStopped || Task.isCancelled { return }
            if instructionPlaybackToken != playbackToken { return }
            if flowPhase != .playingInstruction { return }
            if !ok {
                await SpeechSynthesizerService.shared.speakAndWait(text, languageCode: languageCode)
            }
        } else {
            if playbackStopped || Task.isCancelled { return }
            if instructionPlaybackToken != playbackToken { return }
            if flowPhase != .playingInstruction { return }
            await SpeechSynthesizerService.shared.speakAndWait(text, languageCode: languageCode)
        }
    }
    
    private func speakFeedback(_ text: String) async {
        if playbackStopped { return }
        if Task.isCancelled { return }
        let personalityId = UserSession.shared.activeTutor.id
        let speechLocale = UserSession.shared.targetLanguage.code
        let voiceId = ElevenLabsService.shared.voiceId(for: personalityId, language: speechLocale)
        print("🔊 Feedback TTS voice: tutor=\(personalityId) locale=\(speechLocale) voiceId=\(voiceId)")

        ElevenLabsService.shared.prepareForPlayback()
        if let data = await ElevenLabsService.shared.fetchSpeechAudioDataFast(
            text: text,
            voiceId: voiceId,
            timeoutSeconds: 10
        ) {
            if playbackStopped || Task.isCancelled { return }
            let ok = await ElevenLabsService.shared.playPreloadedLessonAudio(data)
            if playbackStopped || Task.isCancelled { return }
            if !ok {
                await SpeechSynthesizerService.shared.speakAndWait(text, languageCode: speechLocale)
            }
        } else {
            if playbackStopped || Task.isCancelled { return }
            await SpeechSynthesizerService.shared.speakAndWait(text, languageCode: speechLocale)
        }
    }
    
    private func startQuestionTimer(totalSeconds: Int) {
        cancelQuestionTimer()
        timeRemaining = totalSeconds
        questionTimerTask = Task { [weak self] in
            for _ in 0..<totalSeconds {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.timeRemaining = max(0, self.timeRemaining - 1)
                }
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard self.flowPhase == .questionCountdown else { return }
                // Auto-submit on timeout so lesson never appears stuck.
                self.selectOption(0)
            }
        }
    }
    
    private func cancelQuestionTimer() {
        questionTimerTask?.cancel()
        questionTimerTask = nil
    }
    
    static func buildHighlighted(_ text: String, terms: [String]) -> AttributedString {
        var attributed = AttributedString(text)
        let gold = Color(red: 0x87 / 255, green: 0x70 / 255, blue: 0x2c / 255)
        let sorted = terms.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
        for term in sorted {
            var searchRange = text.startIndex..<text.endIndex
            while let found = text.range(of: term, options: .caseInsensitive, range: searchRange) {
                if let aStart = AttributedString.Index(found.lowerBound, within: attributed),
                   let aEnd = AttributedString.Index(found.upperBound, within: attributed) {
                    attributed[aStart..<aEnd].foregroundColor = gold
                }
                searchRange = found.upperBound..<text.endIndex
            }
        }
        return attributed
    }

    private func prepareInstructionForDisplayAndSpeech(from baseText: String) async -> (spokenText: String, baseTranslation: String, speechLanguageCode: String) {
        let baseLang = UserSession.shared.baseLanguage.name
        let targetLang = UserSession.shared.targetLanguage.name
        let targetLocale = UserSession.shared.targetLanguage.code
        let trimmed = baseText.trimmingCharacters(in: .whitespacesAndNewlines)
        
        do {
            let adapted = try await LayRunaAIService.shared.translateLessonInstructionForSpeech(
                text: baseText,
                baseLanguage: baseLang,
                targetLanguage: targetLang
            )
            let spoken = adapted.trimmingCharacters(in: .whitespacesAndNewlines)
            if !spoken.isEmpty {
                let ref = trimmed
                let showRef = !ref.isEmpty && ref.lowercased() != spoken.lowercased()
                return (spoken, showRef ? ref : "", targetLocale)
            }
        } catch {
            print("⚠️ Lesson speech adapt failed: \(error)")
        }
        // Still use target locale for TTS so the tutor voice matches the learning language (ElevenLabs multilingual handles mixed text).
        return (trimmed, "", targetLocale)
    }
}

// MARK: - Tutor-brain lesson flow (ai-tutor `lesson_plan` / `lesson_reteach` / `check_answer` / `profile_update`)

extension TutorLessonViewModel {

    var brainStage: BrainLessonStage? {
        guard let plan = brainPlan else { return nil }
        return plan.stages[safe: brainStageIndex]
    }

    var brainStageCount: Int { brainPlan?.stages.count ?? 0 }

    /// "Stage 2 of 4 · Order your food"
    var brainStageProgressText: String {
        guard let stage = brainStage else { return "" }
        let base = "brain.lesson.stage_progress".localized(with: [
            "current": "\(brainStageIndex + 1)",
            "total": "\(brainStageCount)"
        ])
        return "\(base) · \(stage.title)"
    }

    var brainRecap: [BrainPair] { brainPlan?.recap ?? [] }

    /// After a miss, the next step is a re-explanation (false once the check was re-taught twice).
    var brainWillReteach: Bool {
        brainAnswerCorrect != true && (brainQueue.first?.reteaches ?? 0) < 2
    }

    /// Fetches `lesson_plan`; returns false (→ existing lesson) when the brain is unavailable.
    func startBrainLessonIfAvailable() async -> Bool {
        let cards = await TutorBrainService.shared.cardsForLayer(scriptSourceLayer)
        guard !cards.isEmpty else { return false }
        let shared = TutorBrainService.shared.sharedFields(layerCode: scriptSourceLayer.code, cards: cards)
        do {
            let plan = try await TutorBrainService.shared.lessonPlan(shared)
            if playbackStopped { return true }
            // Keep only stages with runnable checks; a stage with no checks still teaches.
            let stages = plan.stages.map { stage in
                BrainLessonStage(id: stage.id, title: stage.title, teach: stage.teach, checks: stage.checks.filter { $0.isUsable })
            }
            guard !stages.isEmpty else { return false }
            brainPlan = BrainLessonPlan(
                layerCode: plan.layerCode,
                title: plan.title,
                immersion: plan.immersion,
                intro: plan.intro,
                stages: stages,
                recap: plan.recap
            )
            brainShared = shared
            lessonTitle = plan.title
            brainStartedAt = Date()
            brainStageIndex = 0
            ElevenLabsService.shared.beginLessonPlaybackSessionCoalescing()
            print("🧠 Brain lesson loaded: \(plan.title) — \(stages.count) stages")
            let intro = (plan.intro ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if intro.isEmpty {
                brainPresentStage(0)
            } else {
                attributedInstruction = Self.brainAttributed(intro)
                flowPhase = .brainIntro
                brainSpeak(intro)
            }
            return true
        } catch {
            print("⚠️ Brain lesson_plan failed → falling back to scripted lesson: \(error)")
            return false
        }
    }

    // MARK: Navigation

    func brainContinueFromIntro() {
        guard flowPhase == .brainIntro else { return }
        brainPresentStage(0)
    }

    private func brainPresentStage(_ index: Int) {
        guard let plan = brainPlan else { return }
        guard index < plan.stages.count else {
            brainCompleteLesson()
            return
        }
        brainStageIndex = index
        let stage = plan.stages[index]
        brainQueue = stage.checks.map { BrainQueuedCheck(check: $0, reteaches: 0) }
        brainStageChecksTotal = stage.checks.count
        brainStageChecksDone = 0
        attributedInstruction = Self.brainAttributed(stage.teach.text)
        flowPhase = .brainTeach
        brainSpeak(stage.teach.text)
    }

    /// Learner finished reading the stage explanation → first check.
    func brainStartChecks() {
        guard flowPhase == .brainTeach else { return }
        brainPresentNextCheck()
    }

    private func brainPresentNextCheck() {
        brainStopSpeech()
        guard let next = brainQueue.first else {
            // Stage passed.
            brainStagesCompleted += 1
            brainPresentStage(brainStageIndex + 1)
            return
        }
        brainCurrentCheck = next.check
        brainSelectedOption = nil
        brainAnswerCorrect = nil
        brainFeedbackText = ""
        brainCorrectAnswer = ""
        brainTypedAnswer = ""
        flowPhase = .brainCheck
    }

    /// After feedback: correct → next check; wrong → re-teach (or move on after too many tries).
    func brainContinueFromFeedback() {
        guard flowPhase == .brainFeedback, var head = brainQueue.first else { return }
        brainStopSpeech()
        if brainAnswerCorrect == true {
            brainQueue.removeFirst()
            brainStageChecksDone += 1
            brainPresentNextCheck()
            return
        }
        if head.reteaches >= 2 {
            // Don't trap the learner: count it as failed and move on.
            brainCounts.failed += 1
            brainQueue.removeFirst()
            brainStageChecksDone += 1
            brainPresentNextCheck()
            return
        }
        head.reteaches += 1
        brainQueue[0] = head
        if let stage = brainStage { brainRetaughtStages.insert(stage.id) }
        flowPhase = .brainReteachLoading
        let failedCheck = head.check
        let answer = brainLastAnswer
        Task { [weak self] in
            await self?.brainFetchReteach(for: failedCheck, learnerAnswer: answer)
        }
    }

    private func brainFetchReteach(for check: BrainCheck, learnerAnswer: String) async {
        var text = ""
        var example: BrainPair?
        var newCheck: BrainCheck?
        if let shared = brainShared, let stage = brainStage {
            do {
                let r = try await TutorBrainService.shared.reteach(shared, stageId: stage.id, check: check, learnerAnswer: learnerAnswer)
                text = r.text
                example = r.example
                if let c = r.check, c.isUsable { newCheck = c }
            } catch {
                print("⚠️ Brain lesson_reteach failed: \(error)")
            }
        }
        if playbackStopped || flowPhase != .brainReteachLoading { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Offline fallback: re-explain with what the check already carries, then ask again.
            let parts = [check.explanation, check.hint].compactMap { $0 }.filter { !$0.isEmpty }
            text = parts.isEmpty
                ? "brain.lesson.reteach_fallback".localized(with: ["answer": check.correctAnswerText])
                : parts.joined(separator: " ")
        }
        if let newCheck, !brainQueue.isEmpty {
            brainQueue[0].check = newCheck
        }
        brainReteachText = text
        brainReteachExample = example
        attributedInstruction = Self.brainAttributed(text)
        flowPhase = .brainReteach
        var spoken = text
        if let ex = example, !ex.target.isEmpty { spoken += " " + ex.target }
        brainSpeak(spoken)
    }

    func brainContinueFromReteach() {
        guard flowPhase == .brainReteach else { return }
        brainPresentNextCheck()
    }

    // MARK: Answering

    func brainSelectOption(_ index: Int) {
        guard flowPhase == .brainCheck, let check = brainCurrentCheck, check.isChoose,
              let options = check.options, let correct = check.correctIndex,
              index >= 0, index < options.count else { return }
        brainSelectedOption = index
        brainRecordResult(correct: index == correct, check: check, said: options[index], feedback: check.explanation ?? "")
    }

    func brainSubmitTyped() {
        let answer = brainTypedAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard flowPhase == .brainCheck, !answer.isEmpty else { return }
        brainInputs.typed += 1
        brainGrade(answer)
    }

    func brainToggleRecording() {
        if brainIsRecording {
            brainStopRecordingAndGrade()
        } else {
            brainStartRecording()
        }
    }

    private func brainStartRecording() {
        guard flowPhase == .brainCheck else { return }
        brainStopSpeech()
        do {
            try WhisperSpeechService.shared.startRecording()
            brainIsRecording = true
        } catch {
            print("⚠️ Lesson mic failed: \(error)")
            brainIsRecording = false
        }
    }

    private func brainStopRecordingAndGrade() {
        WhisperSpeechService.shared.stopRecording()
        brainIsRecording = false
        brainIsTranscribing = true
        let lang = UserSession.shared.targetLanguage.shortCode
        let hint = (brainCurrentCheck?.expected ?? []).joined(separator: ", ")
        Task { [weak self] in
            let text = (try? await WhisperSpeechService.shared.transcribe(language: lang, expectedWord: hint)) ?? ""
            guard let self else { return }
            self.brainIsTranscribing = false
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, self.flowPhase == .brainCheck else { return }
            self.brainTypedAnswer = trimmed
            self.brainInputs.spoken += 1
            self.brainGrade(trimmed)
        }
    }

    private func brainGrade(_ answer: String) {
        guard let check = brainCurrentCheck, check.isProduce else { return }
        let expected = check.expected ?? []
        switch BrainAnswerMatcher.verdict(answer: answer, expected: expected) {
        case .correct:
            brainRecordResult(correct: true, check: check, said: answer, feedback: "")
        case .wrong:
            brainRecordResult(correct: false, check: check, said: answer, feedback: check.hint ?? "")
        case .inconclusive:
            flowPhase = .brainGrading
            Task { [weak self] in
                guard let self else { return }
                var correct: Bool
                var feedback = ""
                var corrected: String?
                do {
                    let r = try await TutorBrainService.shared.checkAnswer(prompt: check.prompt, expected: expected, learnerAnswer: answer)
                    correct = r.correct
                    feedback = r.feedback ?? ""
                    corrected = r.corrected
                } catch {
                    print("⚠️ Brain check_answer failed → local score: \(error)")
                    correct = BrainAnswerMatcher.bestScore(answer: answer, expected: expected) >= 0.7
                    if !correct { feedback = check.hint ?? "" }
                }
                guard self.flowPhase == .brainGrading, !self.playbackStopped else { return }
                self.brainRecordResult(correct: correct, check: check, said: answer, feedback: feedback, corrected: corrected)
            }
        }
    }

    private func brainRecordResult(correct: Bool, check: BrainCheck, said: String, feedback: String, corrected: String? = nil) {
        brainAnsweredAny = true
        brainLastAnswer = said
        brainAnswerCorrect = correct
        let reteaches = brainQueue.first?.reteaches ?? 0
        if correct {
            if reteaches == 0 { brainCounts.firstTry += 1 } else { brainCounts.afterReteach += 1 }
        } else if brainMistakes.count < 20 {
            brainMistakes.append(BrainMistake(expected: check.correctAnswerText, said: said))
        }
        let answer = (corrected?.isEmpty == false ? corrected! : check.correctAnswerText)
        brainCorrectAnswer = correct ? "" : answer
        brainFeedbackText = feedback
        flowPhase = .brainFeedback
        let line = correct
            ? "tutor.lesson.classroom.feedback_correct".localized
            : "tutor.lesson.classroom.feedback_incorrect".localized
        brainSpeak([line, feedback].filter { !$0.isEmpty }.joined(separator: " "))
    }

    // MARK: Completion

    private func brainCompleteLesson() {
        brainStopSpeech()
        markLessonCompletionForUnlocking()
        LearningTracker.shared.recordLessonCompleted()
        flowPhase = .vocabularyRecap
        brainSendProfileUpdate()
    }

    func brainHandleStop() {
        if brainIsRecording {
            WhisperSpeechService.shared.stopRecording()
            brainIsRecording = false
        }
        brainSpeechToken = UUID()
        if brainPlan != nil, brainAnsweredAny { brainSendProfileUpdate() }
    }

    private func brainSendProfileUpdate() {
        guard !brainProfileSent, let plan = brainPlan else { return }
        brainProfileSent = true
        let events = BrainSessionEvents(
            durationSec: Int(Date().timeIntervalSince(brainStartedAt)),
            stagesCompleted: brainStagesCompleted,
            stagesTotal: plan.stages.count,
            checks: brainCounts,
            retaughtStages: Array(brainRetaughtStages),
            mistakes: brainMistakes,
            inputs: brainInputs,
            learnerLines: nil,
            reteachHelped: brainRetaughtStages.isEmpty ? nil : brainCounts.afterReteach > 0
        )
        let code = scriptSourceLayer.code
        Task { await TutorBrainService.shared.profileUpdate(source: "lesson", layerCode: code, events: events) }
    }

    // MARK: Speech (same ElevenLabs tutor voice as the scripted lesson)

    func brainSpeakPhrase(_ target: String) {
        brainSpeechToken = UUID()
        speakVocabularyWord(target)
    }

    func brainReplay() {
        switch flowPhase {
        case .brainIntro, .brainTeach, .brainReteach:
            let plain = String(attributedInstruction.characters)
            brainSpeak(plain)
        default:
            break
        }
    }

    private func brainStopSpeech() {
        brainSpeechToken = UUID()
        ElevenLabsService.shared.stop()
        SpeechSynthesizerService.shared.stop()
    }

    private func brainSpeak(_ raw: String) {
        let text = Self.brainPlainText(raw)
        guard !text.isEmpty, !playbackStopped else { return }
        brainStopSpeech()
        let token = UUID()
        brainSpeechToken = token
        let personalityId = UserSession.shared.activeTutor.id
        let locale = UserSession.shared.targetLanguage.code
        let voiceId = ElevenLabsService.shared.voiceId(for: personalityId, language: locale)
        Task { [weak self] in
            ElevenLabsService.shared.prepareForPlayback()
            let data = await ElevenLabsService.shared.fetchSpeechAudioDataFast(text: text, voiceId: voiceId, timeoutSeconds: 10)
            guard let self, self.brainSpeechToken == token, !self.playbackStopped else { return }
            if let data, await ElevenLabsService.shared.playPreloadedLessonAudio(data) { return }
            guard self.brainSpeechToken == token, !self.playbackStopped else { return }
            await SpeechSynthesizerService.shared.speakAndWait(text, languageCode: locale)
        }
    }

    // MARK: Text helpers

    /// Removes `**` bold markers for speech.
    static func brainPlainText(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Renders `**target phrases**` in bold gold, the rest plain.
    static func brainAttributed(_ text: String) -> AttributedString {
        let gold = Color(red: 0x87 / 255, green: 0x70 / 255, blue: 0x2c / 255)
        var result = AttributedString()
        for (i, part) in text.components(separatedBy: "**").enumerated() {
            var piece = AttributedString(part)
            if i % 2 == 1 {
                piece.inlinePresentationIntent = .stronglyEmphasized
                piece.foregroundColor = gold
            }
            result.append(piece)
        }
        return result
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0 && index < count else { return nil }
        return self[index]
    }
}
