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
    }
    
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
    @MainActor
    func markLessonCompletionForUnlocking() {
        let code = scriptSourceLayer.code
        LocalProgressStore.setLessonCompleted(code, true)
        ProgressService.shared.touchProgressHydrationToken()
        print("✅ Tutor lesson completed → unlocking: lesson_completed_\(code)=true")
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

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0 && index < count else { return nil }
        return self[index]
    }
}
