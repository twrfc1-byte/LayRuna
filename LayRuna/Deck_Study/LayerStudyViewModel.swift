// LayerStudyViewModel.swift
// LayRuna - Layer Method Study Session ViewModel
// AI Tutor grading with smart scoring and progress tracking
// UPDATED: AudioEngine + SpeechService (honest scoring, Azure pronunciation) and VoiceService
// UPDATED: Full cloud sync integration with offline support

import Foundation
import SwiftUI
import Combine
import AVFoundation
// NOTE: Plays and listens only through the core services: AudioEngine (mic), SpeechService
// (recognition + pronunciation) and VoiceService (tutor voice).

// MARK: - Study State

enum LayerStudyState {
    case ready           // Waiting for user to speak
    case recording       // User is speaking
    case evaluating      // Processing speech
    case showingResult   // Showing tutor feedback
    case completed       // Session done
}

// MARK: - SRS Grade (Anki-style)

enum SRSGrade {
    case again   // Didn't know it - show again soon
    case good    // Knew it with effort - normal interval
    case easy    // Knew it instantly - longer interval
    
    var xpValue: Int {
        switch self {
        case .again: return 3
        case .good: return 10
        case .easy: return 15
        }
    }
    
    var isCorrect: Bool {
        switch self {
        case .again: return false
        case .good, .easy: return true
        }
    }
}

// MARK: - Card Result

struct CardAttempt {
    var showedAnswer: Bool = false
    var attempts: Int = 0
    var bestPronunciationScore: Double = 0
    var finalScore: Double = 0
    
    // NEW: Combined grading data
    var selfGrade: SRSGrade?
    var pronunciationScore: Double = 0
    var spokeBeforeReveal: Bool = false
}

// MARK: - NEW JAN 8: Learning Ease (User's perceived difficulty - metadata only)

enum LearningEase: String, Codable {
    case hard       // "Again" - User felt this was difficult
    case moderate   // "Good" - User felt comfortable
    case easy       // "Easy" - User felt confident
    
    init(from srsGrade: SRSGrade) {
        switch srsGrade {
        case .again: self = .hard
        case .good: self = .moderate
        case .easy: self = .easy
        }
    }
}

// MARK: - Card Memory Entry (UPDATED JAN 8: Now tracks tutor score + user perception)

struct CardMemoryEntry {
    let cardId: String
    let layerCode: String
    let targetPhrase: String
    let basePhrase: String
    
    // NEW: Tutor scores (official - determines mastery)
    let tutorFinalScore: Double
    let wordMatchScore: Double
    let pronunciationScore: Double
    
    // NEW: User perception (metadata for tutor intelligence)
    let userPerceivedEase: LearningEase
    
    // Mastery & behavior tracking
    let isMastered: Bool            // Based on tutorFinalScore >= 0.70
    let spokeBeforeReveal: Bool
    let processingTimeMs: Int64
    let timestamp: Date
    
    // Computed: Detect confidence mismatch for tutor insights
    var confidenceMismatch: String? {
        if userPerceivedEase == .easy && tutorFinalScore < 0.70 {
            return "overconfident"
        } else if userPerceivedEase == .hard && tutorFinalScore >= 0.70 {
            return "underconfident"
        }
        return nil
    }
    
    // Legacy compatibility
    var selfGrade: SRSGrade {
        switch userPerceivedEase {
        case .hard: return .again
        case .moderate: return .good
        case .easy: return .easy
        }
    }
}

// MARK: - Error Types

enum StudySessionError: LocalizedError {
    case microphonePermissionDenied
    case speechRecognitionPermissionDenied  // Kept for backwards compatibility
    case microphoneUnavailable
    case speechRecognitionUnavailable       // Kept for backwards compatibility
    case recordingFailed(String)
    case evaluationFailed(String)
    case networkError
    case connectionLost   // voice/speech service unreachable (spec #6: honest pause and retry)
    
    var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied:
            return "tutor.error.microphone_access_needed".localized
        case .speechRecognitionPermissionDenied:
            return "tutor.error.speech_recognition_error".localized
        case .microphoneUnavailable:
            return "tutor.error.microphone_unavailable".localized
        case .speechRecognitionUnavailable:
            return "tutor.error.speech_recognition_unavailable".localized
        case .recordingFailed(let reason):
            return "tutor.error.recording_failed".localized(with: ["reason": reason])
        case .evaluationFailed(let reason):
            return "tutor.error.evaluation_failed".localized(with: ["reason": reason])
        case .networkError:
            return "tutor.error.network_error".localized
        case .connectionLost:
            return "voice.connection_lost".localized
        }
    }
    
    var recoverySuggestion: String? {
        switch self {
        case .microphonePermissionDenied:
            return "tutor.error.microphone_settings_message".localized
        case .speechRecognitionPermissionDenied:
            return "tutor.error.speech_recognition_connection".localized
        case .microphoneUnavailable:
            return "tutor.error.microphone_check_settings".localized
        case .speechRecognitionUnavailable:
            return "tutor.error.speech_recognition_unavailable".localized
        case .recordingFailed:
            return "tutor.error.recording_try_again".localized
        case .evaluationFailed:
            return "tutor.error.evaluate_check_connection".localized
        case .networkError, .connectionLost:
            return "tutor.error.internet_for_pronunciation".localized
        }
    }
    
    var canOpenSettings: Bool {
        switch self {
        case .microphonePermissionDenied:
            return true
        default:
            return false
        }
    }

    /// Errors where "Retry" makes sense (network, evaluation, recording).
    var isRetryable: Bool {
        switch self {
        case .networkError, .evaluationFailed, .recordingFailed, .connectionLost: return true
        default: return false
        }
    }
}

// MARK: - ViewModel

@MainActor
class LayerStudyViewModel: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published var state: LayerStudyState = .ready
    @Published var currentCardIndex: Int = 0
    @Published var showAnswer: Bool = false
    @Published var showTip: Bool = false
    
    @Published var recognizedText: String = ""
    @Published var pronunciationScore: Double = 0
    @Published var tutorGrade: String = ""  // "Excellent", "Good", "Needs Practice"
    @Published var tutorFeedback: String = ""
    
    @Published var tutorMood: TutorAvatarMood = .neutral
    @Published var tutorMessage: String = ""
    
    @Published var totalCorrect: Int = 0
    @Published var totalReviewed: Int = 0
    @Published var sessionXP: Int = 0
    
    // Error Handling Properties
    @Published var showError: Bool = false
    @Published var currentError: StudySessionError?
    @Published var isCheckingPermissions: Bool = false
    
    // Sync status
    @Published var isSyncing: Bool = false
    
    // NEW: Track if user attempted to speak before revealing answer
    @Published var spokeBeforeFlip: Bool = false
    
    // NEW JAN 8: Tutor score for display in UI
    @Published var currentTutorScore: TutorScore?
    
    /// Words the pronunciation assessment flagged on the last answer (shown under "You said").
    @Published var weakWords: [String] = []
    
    // NEW JAN 8: Recording timing for diagnostics
    private var recordingStartTime: Date?
    
    /// Shown after main deck is done, before review phase (shows percentage then "Review N cards").
    @Published var showingMainSummary: Bool = false
    @Published var reviewQueueCount: Int = 0
    
    // MARK: - Private Properties
    
    let layer: Layer
    private var cards: [LayerFlashcard]
    private var reviewQueue: [LayerFlashcard] = []
    private var currentPhase: StudyPhase = .mainCards
    
    // Track attempts and behavior per card
    private var cardAttempts: [String: CardAttempt] = [:]
    
    // Words that need extra review (showed answer frequently)
    private var strugglingWords: Set<String> = []
    
    // Session timing for cloud sync
    private var sessionStartTime: Date = Date()
    
    private enum StudyPhase {
        case mainCards
        case reviewCards
    }
    
    // MARK: - XP Values
    
    private let xpExcellent = 15      // Knew it without help
    private let xpGood = 10           // Good pronunciation
    private let xpNeedsPractice = 5   // Showed answer but tried
    private let xpBonusFullDeck = 50
    private let xpBonus90Percent = 100
    
    // MARK: - Scoring Thresholds
    
    private let excellentThreshold = 0.75    // 75%+ = excellent (correct word = celebrate!)
    private let goodThreshold = 0.50         // 50%+ = good (partial match)
    private let showAnswerPenalty = 0.25     // -25% if showed answer
    
    // MARK: - Computed Properties
    
    var currentCard: LayerFlashcard? {
        switch currentPhase {
        case .mainCards:
            guard currentCardIndex < cards.count else { return nil }
            return cards[currentCardIndex]
        case .reviewCards:
            guard currentCardIndex < reviewQueue.count else { return nil }
            return reviewQueue[currentCardIndex]
        }
    }
    
    var progress: Double {
        let total = layer.cardCount
        guard total > 0 else { return 0 }
        return Double(totalReviewed) / Double(total + reviewQueue.count)
    }
    
    var cardCountDisplay: String {
        let total = layer.cardCount + (currentPhase == .reviewCards ? reviewQueue.count : 0)
        return "\(totalReviewed + 1) / \(total)"
    }
    
    var score: Int {
        guard totalReviewed > 0 else { return 0 }
        return Int((Double(totalCorrect) / Double(totalReviewed)) * 100)
    }
    
    var isInReviewPhase: Bool {
        currentPhase == .reviewCards
    }
    
    var currentAttemptCount: Int {
        guard let card = currentCard else { return 0 }
        return cardAttempts[card.id.uuidString]?.attempts ?? 0
    }
    
    var didShowAnswerForCurrentCard: Bool {
        guard let card = currentCard else { return false }
        return cardAttempts[card.id.uuidString]?.showedAnswer ?? false
    }
    
    // NEW: Practice mode flag - when true, doesn't save progress or affect unlocks
    private let isPracticeMode: Bool

    // Resume where you left off (learning_sessions kind "deck": card order, phase, review queue).
    private var resumeUpdatedAt: Date?
    private var reviewedSinceOpen = 0
    private var deckSessionClosed = false
    
    // MARK: - Initialization
    
    init(layer: Layer, isPracticeMode: Bool = false) {
        self.layer = layer
        self.isPracticeMode = isPracticeMode
        // Layer decks run in deck order (sort_order), like the web app, so a position saved on one
        // (layer_progress.card_index) means the same card on the other. Practice stays shuffled.
        self.cards = isPracticeMode ? layer.cards.shuffled() : layer.cards.sorted { $0.sortOrder < $1.sortOrder }
        self.sessionStartTime = Date()
        
        // Don't restore progress for practice mode - start fresh
        if !isPracticeMode {
            let cloud = ProgressService.shared.cachedLayerProgress[layer.code]
                ?? ProgressService.shared.cachedLayerProgress[layer.code.lowercased()]
            let cloudIndex = (cloud?.cardIndex ?? 0) > 0 && (cloud?.cardIndex ?? 0) < layer.cards.count ? (cloud?.cardIndex ?? 0) : 0
            let cloudAt = cloud?.updatedAt.flatMap(Self.parseDate)
            let localAt = (UserDefaults.standard.object(forKey: "layer_cardIndex_savedAt_\(layer.code)") as? Date)
                ?? (UserDefaults.standard.object(forKey: "LayRuna_last_activity") as? Date)
            /// Another device (web) got further since this device's copy: its position wins.
            func cloudIsNewer(than date: Date?) -> Bool {
                guard cloudIndex > 0, let cloudAt else { return false }
                guard let date else { return true }
                return cloudAt > date.addingTimeInterval(5)
            }
            // Restore saved progress if available (use actual counts, not approximated)
            let savedIndex = UserDefaults.standard.integer(forKey: "layer_cardIndex_\(layer.code)")
            let savedTotalReviewed = UserDefaults.standard.integer(forKey: "layer_totalReviewed_\(layer.code)")
            let savedTotalCorrect = UserDefaults.standard.integer(forKey: "layer_totalCorrect_\(layer.code)")
            if let saved = LearningSessionStore.shared.loadLocal(DeckResumeState.self, kind: .deck, layerCode: layer.code),
               applyDeckResume(saved.state) {
                // Same cards in the same order, same phase and review queue as when the deck was left.
                resumeUpdatedAt = saved.updatedAt
                if cloudIsNewer(than: saved.updatedAt), !(currentPhase == .mainCards && currentCardIndex == cloudIndex) {
                    applyCloudPosition(cloudIndex, cardsCorrect: cloud?.cardsCorrect)
                }
            } else if savedIndex > 0 && savedIndex < cards.count && !cloudIsNewer(than: localAt) {
                self.currentCardIndex = savedIndex
                self.totalReviewed = savedTotalReviewed > 0 ? savedTotalReviewed : savedIndex
                self.totalCorrect = savedTotalCorrect
            } else if cloudIndex > 0 {
                // Part-done on another device / before a reinstall: never restart it at card 1.
                applyCloudPosition(cloudIndex, cardsCorrect: cloud?.cardsCorrect)
            }
            
            // Load struggling words
            if let saved = UserDefaults.standard.array(forKey: "layer_struggling_\(layer.code)") as? [String] {
                strugglingWords = Set(saved)
                // Sync to DrillWordStore so drill deck and games have word pairs
                Task { @MainActor in
                    for card in cards where strugglingWords.contains(card.id.uuidString) {
                        DrillWordStore.shared.add(layerCode: layer.code, cardId: card.id.uuidString, front: card.baseText, back: card.targetText)
                    }
                }
            }
        }
        
        setTutorGreeting()
        
        // Check permissions on init
        Task {
            await checkPermissionsOnStartup()
        }
        // A newer position saved on another device (or before a reinstall).
        if !isPracticeMode {
            Task { [weak self] in await self?.checkServerDeckResume() }
        }
    }

    // MARK: - Resume where you left off (deck)

    private static func cardKey(_ c: LayerFlashcard) -> String {
        c.targetText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Resume at `layer_progress.card_index` (deck order), e.g. a deck started on the web app.
    private func applyCloudPosition(_ index: Int, cardsCorrect: Int?) {
        cards = layer.cards.sorted { $0.sortOrder < $1.sortOrder }
        currentPhase = .mainCards
        showingMainSummary = false
        reviewQueue = []
        currentCardIndex = min(max(index, 0), max(cards.count - 1, 0))
        totalReviewed = currentCardIndex
        totalCorrect = min(max(cardsCorrect ?? 0, 0), currentCardIndex)
        print("🔁 Deck \(layer.code): resuming at card \(currentCardIndex + 1) from layer_progress.card_index")
    }

    nonisolated private static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        // Postgres microseconds ("…12:00:00.123456+00:00"): keep milliseconds.
        guard let dot = s.firstIndex(of: ".") else { return nil }
        let after = s[s.index(after: dot)...]
        let digits = after.prefix { $0.isNumber }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: String(s[..<dot]) + "." + String(digits.prefix(3)) + after.dropFirst(digits.count))
    }

    /// The position to save while the deck is part-done: the next main-phase card in deck order,
    /// never equal to the card count while unfinished (same meaning as the web app's card_index).
    private var resumeCardIndex: Int {
        let last = max(cards.count - 1, 0)
        switch currentPhase {
        case .mainCards: return min(currentCardIndex + 1, last)
        case .reviewCards: return last
        }
    }

    /// Restores the saved order / phase / queue. False when it no longer fits the deck.
    private func applyDeckResume(_ s: DeckResumeState) -> Bool {
        let all = layer.cards
        guard !all.isEmpty, !s.order.isEmpty, s.totalReviewed > 0 else { return false }
        var pool: [String: [LayerFlashcard]] = Dictionary(grouping: all, by: Self.cardKey)
        var ordered: [LayerFlashcard] = []
        for k in s.order {
            if var arr = pool[k], !arr.isEmpty {
                ordered.append(arr.removeFirst())
                pool[k] = arr
            }
        }
        // The deck changed a lot since (other language content, regenerated deck): start as usual.
        guard ordered.count * 2 >= all.count else { return false }
        let usedIds = Set(ordered.map(\.id))
        let newCards = all.filter { !usedIds.contains($0.id) }.shuffled()
        let restoredCards = ordered + newCards
        let queue = s.reviewQueue.compactMap { k in restoredCards.first { Self.cardKey($0) == k } }
        switch s.phase {
        case "review":
            guard !queue.isEmpty, s.cardIndex >= 0, s.cardIndex < queue.count else { return false }
            currentPhase = .reviewCards
            currentCardIndex = s.cardIndex
        case "summary":
            guard !queue.isEmpty else { return false }
            currentPhase = .mainCards
            currentCardIndex = restoredCards.count
            reviewQueueCount = queue.count
            showingMainSummary = true
        default:
            if s.cardIndex >= ordered.count, newCards.isEmpty {
                guard !queue.isEmpty else { return false }
                currentPhase = .mainCards
                currentCardIndex = restoredCards.count
                reviewQueueCount = queue.count
                showingMainSummary = true
            } else {
                currentPhase = .mainCards
                currentCardIndex = min(max(s.cardIndex, 0), restoredCards.count - 1)
            }
        }
        cards = restoredCards
        reviewQueue = queue
        totalReviewed = s.totalReviewed
        totalCorrect = s.totalCorrect
        print("🔁 Deck \(layer.code): resuming at card \(currentCardIndex + 1) (\(s.phase)), \(totalReviewed) reviewed, \(queue.count) to review")
        return true
    }

    private func checkServerDeckResume() async {
        guard let r = await LearningSessionStore.shared.load(DeckResumeState.self, kind: .deck, layerCode: layer.code) else { return }
        // Only before the learner has done anything here, so a card never changes under them.
        guard reviewedSinceOpen == 0, state == .ready, !showAnswer,
              r.updatedAt > (resumeUpdatedAt ?? .distantPast).addingTimeInterval(1) else { return }
        objectWillChange.send()
        if applyDeckResume(r.state) {
            resumeUpdatedAt = r.updatedAt
            setTutorGreeting()
        }
    }

    /// Saves the position (next card to show), debounced; immediate on close.
    private func saveDeckResume(immediate: Bool = false) {
        guard !isPracticeMode, !deckSessionClosed, totalReviewed > 0 else { return }
        var s = DeckResumeState()
        s.order = cards.map(Self.cardKey)
        s.phase = showingMainSummary ? "summary" : (currentPhase == .reviewCards ? "review" : "main")
        s.cardIndex = currentCardIndex
        s.reviewQueue = reviewQueue.map(Self.cardKey)
        s.totalReviewed = totalReviewed
        s.totalCorrect = totalCorrect
        LearningSessionStore.shared.save(s, kind: .deck, layerCode: layer.code, immediate: immediate)
    }

    /// Screen closed: the final save of where the deck stands.
    func saveResumePosition() {
        saveDeckResume(immediate: true)
    }
    
    // MARK: - Permission Checking
    
    /// Check permissions when view loads
    private func checkPermissionsOnStartup() async {
        isCheckingPermissions = true
        // AudioEngine asks for the mic on the first spoken answer; here we only warn if it's already off.
        if AVAudioApplication.shared.recordPermission == .denied {
            tutorMood = .concerned
            tutorMessage = "tutor.need_microphone_access".localized
        }
        isCheckingPermissions = false
    }
    
    /// Open device settings
    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
    
    /// Dismiss error alert
    func dismissError() {
        showError = false
        currentError = nil
    }
    
    // MARK: - Recording (AudioEngine hands-free turn → SpeechService)
    
    func startRecording() {
        guard let card = currentCard, state != .recording, state != .evaluating else { return }
        Task {
            await startRecordingInternal(card: card)
        }
    }
    
    private func startRecordingInternal(card: LayerFlashcard) async {
        VoiceService.shared.stop()
        state = .recording
        tutorMood = .listening
        tutorMessage = "tutor.listening".localized
        recognizedText = ""
        pronunciationScore = 0
        weakWords = []
        currentTutorScore = nil  // Reset tutor score
        
        // NEW JAN 8: Track recording start time for diagnostics
        recordingStartTime = Date()
        
        // Track if they're speaking BEFORE seeing the answer (bonus XP!)
        if !showAnswer {
            spokeBeforeFlip = true
        }
        
        // Track attempt
        let cardId = card.id.uuidString
        if cardAttempts[cardId] == nil {
            cardAttempts[cardId] = CardAttempt()
        }
        cardAttempts[cardId]?.attempts += 1
        
        do {
            // Hands-free: the turn ends by itself on silence; tapping the mic again ends it early.
            try await AudioEngine.shared.startListening(
                handsFree: true,
                onSpeechStart: {},
                onUtterance: { [weak self] utterance in self?.receiveUtterance(utterance) }
            )
            print("🎤 AudioEngine: listening for '\(card.targetText)'")
        } catch AudioEngineError.microphoneDenied {
            currentError = .microphonePermissionDenied
            showError = true
            tutorMood = .concerned
            tutorMessage = "tutor.need_microphone_permission".localized
            state = .ready
        } catch {
            print("❌ Failed to start listening: \(error)")
            currentError = .recordingFailed(error.localizedDescription)
            showError = true
            tutorMood = .concerned
            tutorMessage = "tutor.recording_failed".localized
            state = .ready
        }
    }
    
    /// Tap while listening: end the turn now.
    func stopRecording() {
        guard state == .recording else { return }
        AudioEngine.shared.finishTurn()
        // finishTurn delivers synchronously; if nothing was said there is no turn to score.
        if state == .recording {
            AudioEngine.shared.stopListening()
            handleNothingHeard()
        }
    }
    
    /// Stops the mic and the tutor's voice (screen closed / navigating away).
    func stopAudio() {
        AudioEngine.shared.stopListening()
        VoiceService.shared.stop()
        if state == .recording { state = .ready }
    }
    
    private func receiveUtterance(_ utterance: Utterance) {
        guard state == .recording else { return }
        AudioEngine.shared.stopListening()
        state = .evaluating
        tutorMood = .thinking
        tutorMessage = "tutor.checking".localized
        Task {
            await evaluateAndGrade(utterance)
        }
    }
    
    private func handleNothingHeard() {
        state = .ready
        tutorMood = .encouraging
        tutorMessage = "voice.didnt_catch".localized
    }
    
    // MARK: - Show Answer
    
    func revealAnswer() {
        guard let card = currentCard else { return }
        
        showAnswer = true
        
        // Track that they showed the answer
        let cardId = card.id.uuidString
        if cardAttempts[cardId] == nil {
            cardAttempts[cardId] = CardAttempt()
        }
        cardAttempts[cardId]?.showedAnswer = true
        
        // Always add to review queue when they peek — must practice until mastered without peeking
        if !reviewQueue.contains(where: { $0.id == card.id }) {
            reviewQueue.append(card)
        }
        
        // Add to struggling words if shown answer multiple times
        if (cardAttempts[cardId]?.attempts ?? 0) > 1 {
            strugglingWords.insert(cardId)
            if let card = currentCard {
                DrillWordStore.shared.add(layerCode: layer.code, cardId: cardId, front: card.baseText, back: card.targetText)
            }
        }
        
        tutorMood = .encouraging
        tutorMessage = "tutor.heres_the_answer".localized
        
        // Stay in ready state so they can still record
        if state != .recording {
            state = .ready
        }
    }
    
    // MARK: - AI Tutor Evaluation & Grading (UPDATED JAN 8: TutorScore with 80/20 weighting)
    
    private func evaluateAndGrade(_ utterance: Utterance) async {
        guard let card = currentCard else { return }
        let cardId = card.id.uuidString
        
        // NEW JAN 8: Calculate processing time for diagnostics
        let processingStartTime = Date()
        let processingTimeMs: Int64
        if let startTime = recordingStartTime {
            processingTimeMs = Int64(processingStartTime.timeIntervalSince(startTime) * 1000)
        } else {
            processingTimeMs = 0
        }
        
        // Get the expected text based on card orientation
        let session = UserSession.shared
        let expectedText: String
        let spokenLocale: String
        if session.showTargetLanguageFirst {
            // If showing target first, user speaks base language
            expectedText = card.baseText
            spokenLocale = session.baseLanguage.code
        } else {
            // Normal mode: user speaks target language
            expectedText = card.targetText
            spokenLocale = session.targetLanguage.code
        }
        
        do {
            // Honest recognition: the expected answer never primes what is heard. It is passed only as
            // the pronunciation reference (Azure scores how what was said compares to it).
            let result = try await SpeechService.shared.recognize(utterance, locale: spokenLocale, reference: expectedText)
            let transcribedText = result.text
            
            print("🎤 SpeechService transcription: '\(transcribedText)'")
            
            recognizedText = transcribedText
            weakWords = result.pronunciation?.weakWords.map(\.word).filter { !$0.isEmpty } ?? []
            
            // FLASHCARD SCORING: Focus on RECALL, not perfect pronunciation!
            // Pronunciation practice happens in Café, flashcards are for memory recall!
            
            // Clean text: treat / and | as alternates (OR), not glue — otherwise "Amigo/Amiga" becomes "amigoamiga"
            let cleanExpected = expectedText.lowercased()
                .replacingOccurrences(of: "/", with: " ")
                .replacingOccurrences(of: "|", with: " ")
                .components(separatedBy: CharacterSet.punctuationCharacters)
                .joined(separator: " ")
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            
            let cleanTranscribed = transcribedText.lowercased()
                .components(separatedBy: CharacterSet.punctuationCharacters)
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            
            // Calculate word match score (how many words match)
            let expectedWords = Set(cleanExpected.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty })
            let spokenWords = Set(cleanTranscribed.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty })
            
            var matchingWords = expectedWords.intersection(spokenWords)
            var wordMatchScore = expectedWords.isEmpty ? 0.0 : Double(matchingWords.count) / Double(expectedWords.count)
            
            // Masc/fem: if one expected word and one spoken word, accept as 100% when they're gender alternates (e.g. gato/gata, bueno/buena)
            if wordMatchScore < 1.0, expectedWords.count == 1, spokenWords.count == 1,
               let exp = expectedWords.first, let spoken = spokenWords.first,
               isMascFemAlternate(expected: exp, spoken: spoken) {
                wordMatchScore = 1.0
                matchingWords = expectedWords
            }
            
            // Slash/pipe alternates e.g. "Amigo/Amiga" or "el amigo / la amiga": full credit if user says any listed word (or gender alt)
            let hadSlashAlternate = expectedText.contains("/") || expectedText.contains("|")
            if wordMatchScore < 1.0, hadSlashAlternate,
               spokenMatchesAnyExpectedAlternate(spokenWords: spokenWords, expectedWords: expectedWords) {
                wordMatchScore = 1.0
                matchingWords = expectedWords.union(spokenWords)
            }
            
            // Two-word gender pair without slash in source (e.g. "amigo amiga" on card)
            if wordMatchScore < 1.0, !hadSlashAlternate, expectedWords.count == 2, isGenderAlternateOrList(expectedWords),
               spokenMatchesAnyExpectedAlternate(spokenWords: spokenWords, expectedWords: expectedWords) {
                wordMatchScore = 1.0
                matchingWords = expectedWords.union(spokenWords)
            }
            
            // Pronunciation component: Azure's assessment when the plan includes it, otherwise how close
            // the recognised text is to the answer. No score floors — the score is what was heard.
            let pronunciationScore_raw: Double
            if let assessed = result.pronunciation {
                pronunciationScore_raw = min(max(assessed.overall / 100, 0), 1)
            } else {
                pronunciationScore_raw = stringSimilarity(cleanTranscribed, cleanExpected)
            }
            
            // NEW JAN 8: Create TutorScore with 80% word match + 20% pronunciation
            // CRITICAL: Pass spokeBeforeFlip - if they flipped first, no mastery!
            let tutorScore = TutorScore(
                wordMatch: wordMatchScore,
                pronunciation: pronunciationScore_raw,
                spokeBeforeReveal: spokeBeforeFlip,
                processingTimeMs: processingTimeMs
            )
            currentTutorScore = tutorScore
            pronunciationScore = tutorScore.finalScore  // Same honest score drives the UI and mastery
            
            print("🎯 FLASHCARD SCORING:")
            print("   Expected: '\(cleanExpected)' | Transcribed: '\(cleanTranscribed)'")
            print("   Word Match: \(Int(wordMatchScore * 100))%, Pronunciation: \(Int(pronunciationScore_raw * 100))%\(result.pronunciation == nil ? " (text similarity)" : " (assessed)"), Final: \(Int(tutorScore.finalScore * 100))%")
            
            // Log mastery status with reason if blocked
            if let blockedReason = tutorScore.masteryBlockedReason {
                print("📊 TutorScore: \(Int(tutorScore.finalScore * 100))% - NOT mastered: \(blockedReason)")
            } else {
                print("📊 TutorScore: \(Int(tutorScore.finalScore * 100))% (mastered: \(tutorScore.isMastered))")
            }
            
            // Log if processing time was long (diagnostic)
            if processingTimeMs > 3000 {
                print("⚠️ DIAGNOSTIC: Long processing time (\(processingTimeMs)ms) - score: \(Int(tutorScore.finalScore * 100))%")
            }
            
            // Update best pronunciation score for this card
            if tutorScore.finalScore > (cardAttempts[cardId]?.bestPronunciationScore ?? 0) {
                cardAttempts[cardId]?.bestPronunciationScore = tutorScore.finalScore
            }
            
            // Store the tutor's final score (used for mastery decisions)
            cardAttempts[cardId]?.finalScore = tutorScore.finalScore
            cardAttempts[cardId]?.pronunciationScore = tutorScore.pronunciationScore
            
            let (grade, mood, message, xp) = FlashcardScoringService.gradeFromTutorScore(
                tutorScore: tutorScore,
                spokeBeforeFlip: spokeBeforeFlip
            )
            
            tutorGrade = grade
            tutorMood = mood
            tutorMessage = message
            
            // Award XP based on tutor score
            sessionXP += xp
            
            // Track if mastered (based on TutorScore, NOT user self-grade)
            if tutorScore.isMastered {
                totalCorrect += 1
            }
            
            // Add to review queue if not mastered
            if !tutorScore.isMastered {
                if !reviewQueue.contains(where: { $0.id == card.id }) {
                    reviewQueue.append(card)
                }
            }
            
            // Minimal-pair drill: when user said something different from expected, add to "drills for you" if it's a minimal pair
            if wordMatchScore < 0.8 && cleanTranscribed != cleanExpected {
                MinimalPairService.shared.addIfMinimalPair(said: cleanTranscribed, expected: cleanExpected)
            }
            
            // Release from "Drills for you" when they get 100% match (or mastered) so the word drops out immediately
            // Use finalScore >= 0.99 so we release even if they peeked (isMastered requires spokeBeforeReveal)
            let shouldReleaseFromDrills = tutorScore.isMastered || tutorScore.finalScore >= 0.99
            if shouldReleaseFromDrills {
                DrillWordStore.shared.remove(cardId: card.id.uuidString)
                if strugglingWords.contains(card.id.uuidString) {
                    strugglingWords.remove(card.id.uuidString)
                }
                print("✅ 100% match — \(card.targetText) released from drills")
            }
            
            state = .showingResult
            
        } catch SpeechError.nothingHeard {
            handleNothingHeard()
        } catch let speechError as SpeechError {
            // .unavailable / .notSignedIn: honest pause — say so, never fall back to another engine.
            print("❌ Speech unavailable: \(speechError.localizedDescription)")
            currentError = .connectionLost
            showError = true
            tutorMood = .concerned
            tutorMessage = "voice.connection_lost".localized
            state = .ready
        } catch {
            print("❌ Evaluation failed: \(error)")
            
            // Check if it's a network error
            if (error as NSError).domain == NSURLErrorDomain {
                currentError = .networkError
            } else {
                currentError = .evaluationFailed(error.localizedDescription)
            }
            showError = true
            
            tutorMood = .concerned
            tutorMessage = "tutor.couldnt_evaluate".localized
            state = .ready
        }
    }
    
    // MARK: - Scoring
    
    private func calculateFinalScore(pronunciationScore: Double, showedAnswer: Bool, attempts: Int) -> Double {
        var score = pronunciationScore
        
        // Apply penalty if they showed the answer
        if showedAnswer {
            score *= (1.0 - showAnswerPenalty)
        }
        
        // Slight penalty for multiple attempts (max 10% penalty)
        if attempts > 1 {
            let attemptPenalty = min(Double(attempts - 1) * 0.05, 0.10)
            score *= (1.0 - attemptPenalty)
        }
        
        return score
    }
    
    private func generateTutorGrade(
        finalScore: Double,
        pronunciationScore: Double,
        showedAnswer: Bool,
        recognizedText: String,
        expectedText: String
    ) -> (grade: String, mood: TutorAvatarMood, message: String, xp: Int) {
        
        // PERFECT: 95%+ score
        if finalScore >= 0.95 && !showedAnswer {
            let messages = [
                "tutor.perfect_grade".localized,
                "tutor.incredible_native".localized,
                "tutor.excellent_natural".localized,
                "tutor.wow_flawless".localized
            ]
            return (
                "tutor.grade.perfect".localized,
                .happy,
                messages.randomElement() ?? messages[0],
                xpExcellent + 5  // Bonus for perfect!
            )
        }
        
        // Excellent: Got the word right (75%+) without showing answer
        if finalScore >= excellentThreshold && !showedAnswer {
            let messages = [
                "tutor.grade.muy_bien_got_it".localized,
                "tutor.grade.correcto_great_job".localized,
                "tutor.grade.thats_right_keep_going".localized,
                "tutor.grade.excelente_nailed_it".localized
            ]
            return (
                "tutor.grade.excellent".localized,
                .happy,
                messages.randomElement() ?? messages[0],
                xpExcellent
            )
        }
        
        // Good: Decent pronunciation (50%+)
        if finalScore >= goodThreshold {
            if showedAnswer {
                return (
                    "tutor.grade.good_effort".localized,
                    .encouraging,
                    "tutor.grade.good_pronunciation_next_time".localized,
                    xpGood
                )
            } else {
                return (
                    "tutor.grade.good".localized,
                    .happy,
                    "tutor.grade.bien_hecho".localized,
                    xpGood
                )
            }
        }
        
        // Below 50%: Needs more practice
        if showedAnswer && pronunciationScore >= 0.6 {
            return (
                "tutor.grade.keep_trying".localized,
                .encouraging,
                "tutor.grade.pronunciation_good_recognition".localized,
                xpNeedsPractice
            )
        }
        
        // Low score - be encouraging, not punishing
        return (
            "tutor.grade.lets_practice".localized,
            .encouraging,
            "tutor.grade.no_worries_learning".localized,
            xpNeedsPractice
        )
    }
    
    // MARK: - Try Again
    
    func tryAgain() {
        // Reset for another attempt on same card
        showAnswer = false
        recognizedText = ""
        pronunciationScore = 0
        tutorGrade = ""
        tutorFeedback = ""
        state = .ready
        
        tutorMood = .encouraging
        tutorMessage = "tutor.lets_try_again".localized
    }
    
    // MARK: - SRS Grading (Anki-style with pronunciation verification)
    
    // MARK: - Card Grading (UPDATED JAN 8: TutorScore determines mastery, user input is metadata)
    
    func gradeCard(_ grade: SRSGrade) {
        guard let card = currentCard else { return }
        
        let cardId = card.id.uuidString
        if cardAttempts[cardId] == nil {
            cardAttempts[cardId] = CardAttempt()
        }
        
        // Convert SRSGrade to LearningEase (user's perceived difficulty)
        let userEase = LearningEase(from: grade)
        
        // CRITICAL CHANGE: Mastery is determined by TutorScore, NOT user's self-grade
        // Also considers whether they spoke before flipping - no mastery if they peeked!
        let tutorScore = currentTutorScore ?? TutorScore(wordMatch: 0, pronunciation: pronunciationScore, spokeBeforeReveal: spokeBeforeFlip)
        let isMastered = tutorScore.isMastered  // finalScore >= 0.70 AND spokeBeforeReveal
        
        // XP is already calculated during evaluation, just add honesty bonus
        var honestyBonus = 0
        
        // Detect confidence mismatch and reward honest self-assessment
        if let mismatch = detectConfidenceMismatch(userEase: userEase, tutorScore: tutorScore) {
            print("📊 LEARNING INSIGHT: User \(mismatch) - said '\(userEase.rawValue)' but scored \(Int(tutorScore.finalScore * 100))%")
            
            // Bonus XP for honest self-assessment
            if mismatch == "underconfident" {
                // They scored well but said it was hard - honest!
                honestyBonus = 5
            } else if userEase == .hard && !tutorScore.isMastered {
                // They admitted difficulty when they actually struggled - honest!
                honestyBonus = 3
            }
        } else if userEase == .hard && !tutorScore.isMastered {
            // Accurately assessed their struggle
            honestyBonus = 2
        }
        
        if honestyBonus > 0 {
            sessionXP += honestyBonus
            print("🎁 Honesty bonus: +\(honestyBonus) XP")
        }
        
        // Track mastery based on tutor score (not user input)
        if isMastered && !(cardAttempts[cardId]?.showedAnswer ?? true) {
            // Only count as correct if they didn't peek at the answer
            // (totalCorrect already updated in evaluateAndGrade if mastered)
            
            // Remove from struggling words if they mastered it
            if strugglingWords.contains(cardId) {
                strugglingWords.remove(cardId)
                DrillWordStore.shared.remove(cardId: cardId)
                print("✅ Removed \(card.targetText) from struggling words")
            }
            
            // Remove from review queue when mastered so we only complete once queue is empty
            if currentPhase == .reviewCards, let idx = reviewQueue.firstIndex(where: { $0.id == card.id }) {
                reviewQueue.remove(at: idx)
                // Next card shifted into this index; don’t skip it (advanceToNextCard will += 1)
                currentCardIndex = idx - 1
            }
        } else if !isMastered {
            // Add to review queue - they need more practice
            if !reviewQueue.contains(where: { $0.id == card.id }) {
                reviewQueue.append(card)
            }
            strugglingWords.insert(cardId)
            DrillWordStore.shared.add(layerCode: layer.code, cardId: cardId, front: card.baseText, back: card.targetText)
        }
        
        // Always add to Drills when user explicitly marks Again (so it shows in Study Hub "Drills for you")
        if grade == .again {
            if !strugglingWords.contains(cardId) {
                strugglingWords.insert(cardId)
                DrillWordStore.shared.add(layerCode: layer.code, cardId: cardId, front: card.baseText, back: card.targetText)
                print("✅ Added \(card.targetText) to Drills for you (user marked Again)")
            }
            if !reviewQueue.contains(where: { $0.id == card.id }) {
                reviewQueue.append(card)
            }
        }
        
        // When user says Good or Easy (comfortable), remove from drills so it no longer appears in "Drills for you"
        if (grade == .good || grade == .easy) && strugglingWords.contains(cardId) {
            strugglingWords.remove(cardId)
            DrillWordStore.shared.remove(cardId: cardId)
            print("✅ User comfortable with \(card.targetText) — removed from drills")
        }
        
        // Store data for tutor memory
        cardAttempts[cardId]?.selfGrade = grade
        cardAttempts[cardId]?.pronunciationScore = tutorScore.pronunciationScore
        cardAttempts[cardId]?.spokeBeforeReveal = spokeBeforeFlip
        cardAttempts[cardId]?.finalScore = tutorScore.finalScore
        
        // Update tutor feedback based on combined result
        provideCombinedFeedback(userEase: userEase, tutorScore: tutorScore)
        
        // Move to next card
        totalReviewed += 1
        saveProgress()
        
        // Save to tutor memory with new format
        saveCardToTutorMemory(card: card, userEase: userEase, tutorScore: tutorScore)
        
        // Feed deck outcome into tutor intelligence so café can adapt
        if isMastered {
            TutorIntelligenceService.shared.recordSuccessfulStrategy("layer_study_mastered")
        } else if detectConfidenceMismatch(userEase: userEase, tutorScore: tutorScore) == "overconfident" {
            TutorIntelligenceService.shared.recordFailedStrategy("layer_study_overconfident")
        }
        
        // Haptics: success for mastered, light impact for correct (good/easy)
        if isMastered {
            HapticHelper.success()
        } else if grade == .good || grade == .easy {
            HapticHelper.correctAnswer()
        }
        
        advanceToNextCard()
    }
    
    /// Detect mismatch between user's perceived difficulty and actual performance
    private func detectConfidenceMismatch(userEase: LearningEase, tutorScore: TutorScore) -> String? {
        let score = tutorScore.finalScore
        
        // Overconfident: said easy/moderate but scored poorly
        if userEase == .easy && score < 0.70 {
            return "overconfident"
        }
        if userEase == .moderate && score < 0.50 {
            return "overconfident"
        }
        
        // Underconfident: said hard but scored well
        if userEase == .hard && score >= 0.70 {
            return "underconfident"
        }
        
        return nil
    }
    
    /// Provide appropriate feedback based on tutor score + user perception
    private func provideCombinedFeedback(userEase: LearningEase, tutorScore: TutorScore) {
        let mismatch = detectConfidenceMismatch(userEase: userEase, tutorScore: tutorScore)
        
        switch (tutorScore.isMastered, mismatch, spokeBeforeFlip) {
            
        // MASTERED CASES
        case (true, "underconfident", _):
            tutorMood = .happy
            tutorMessage = "tutor.better_than_you_thought".localized
            
        case (true, nil, true):
            tutorMood = .happy
            tutorMessage = "tutor.excellent_speaking".localized
            
        case (true, nil, false):
            tutorMood = .neutral
            tutorMessage = "tutor.good_recall_speak_next_time".localized
            
        // NOT MASTERED CASES
        case (false, "overconfident", _):
            tutorMood = .encouraging
            tutorMessage = "tutor.almost_practice_more".localized
            
        case (false, nil, true) where userEase == .hard:
            tutorMood = .encouraging
            tutorMessage = "tutor.honest_assessment".localized
            
        case (false, nil, true):
            tutorMood = .encouraging
            let style = TutorIntelligenceService.shared.getBestCorrectionStyle()
            tutorMessage = (style == .direct ? "tutor.keep_at_it_direct" : "tutor.keep_at_it").localized
            
        case (false, nil, false):
            tutorMood = .neutral
            tutorMessage = "tutor.speak_out_loud_next_time".localized
            
        default:
            tutorMood = .neutral
            let style = TutorIntelligenceService.shared.getBestCorrectionStyle()
            tutorMessage = (style == .direct ? "tutor.keep_practicing_direct" : "tutor.keep_practicing_general").localized
        }
    }
    
    /// Save card result to tutor memory (UPDATED JAN 8: includes tutor score + user perception)
    private func saveCardToTutorMemory(card: LayerFlashcard, userEase: LearningEase, tutorScore: TutorScore) {
        // Save locally for immediate access
        var history = UserDefaults.standard.array(forKey: "card_memory_\(card.id.uuidString)") as? [[String: Any]] ?? []
        
        // Detect confidence mismatch for tutor intelligence
        let mismatch = detectConfidenceMismatch(userEase: userEase, tutorScore: tutorScore)
        
        history.append([
            // Tutor scores (official)
            "tutorFinalScore": tutorScore.finalScore,
            "wordMatchScore": tutorScore.wordMatchScore,
            "pronunciationScore": tutorScore.pronunciationScore,
            
            // User perception (metadata)
            "userPerceivedEase": userEase.rawValue,
            
            // Mastery & behavior
            "isMastered": tutorScore.isMastered,
            "spokeBeforeReveal": spokeBeforeFlip,
            "processingTimeMs": tutorScore.processingTimeMs,
            "confidenceMismatch": mismatch ?? "",
            
            // Context
            "timestamp": Date().timeIntervalSince1970,
            "layerCode": layer.code,
            "targetPhrase": card.targetText,
            "basePhrase": card.baseText
        ])
        
        // Keep last 10 attempts
        if history.count > 10 {
            history = Array(history.suffix(10))
        }
        
        UserDefaults.standard.set(history, forKey: "card_memory_\(card.id.uuidString)")
        
        // ALSO sync to cloud for persistence across app reinstalls
        Task { @MainActor in
            CardMemoryService.shared.saveCardMemory(
                cardId: card.id.uuidString,
                layerCode: layer.code,
                targetPhrase: card.targetText,
                basePhrase: card.baseText,
                tutorFinalScore: tutorScore.finalScore,
                wordMatchScore: tutorScore.wordMatchScore,
                pronunciationScore: tutorScore.pronunciationScore,
                userPerceivedEase: userEase.rawValue,
                isMastered: tutorScore.isMastered,
                spokeBeforeReveal: spokeBeforeFlip,
                processingTimeMs: tutorScore.processingTimeMs,
                confidenceMismatch: mismatch
            )
        }
        
        let mismatchNote = mismatch != nil ? " [\(mismatch!)]" : ""
        print("📝 Card memory saved: \(card.targetText) - TutorScore: \(Int(tutorScore.finalScore * 100))%, UserEase: \(userEase.rawValue), Mastered: \(tutorScore.isMastered)\(mismatchNote)")
    }
    
    // MARK: - Next Card (Legacy - now uses gradeCard)
    
    func nextCard() {
        totalReviewed += 1
        saveProgress()
        advanceToNextCard()
    }
    
    // MARK: - Navigation
    
    private func advanceToNextCard() {
        showAnswer = false
        showTip = false
        recognizedText = ""
        pronunciationScore = 0
        tutorGrade = ""
        tutorFeedback = ""
        spokeBeforeFlip = false  // Reset for next card
        currentTutorScore = nil  // Reset tutor score for next card
        
        currentCardIndex += 1
        reviewedSinceOpen += 1
        
        // Check if we finished main cards
        if currentPhase == .mainCards && currentCardIndex >= cards.count {
            if reviewQueue.isEmpty {
                completeSession()
            } else {
                // Show percentage summary before review (these cards will appear in "Drills for you")
                reviewQueueCount = reviewQueue.count
                showingMainSummary = true
                saveDeckResume()
            }
            return
        }
        
        // Check if we finished review cards
        if currentPhase == .reviewCards && currentCardIndex >= reviewQueue.count {
            completeSession()
            return
        }
        
        saveDeckResume()
        state = .ready
        setCardIntro()
    }
    
    /// Call from UI when user taps "Review N cards" after main-deck percentage summary.
    func startReviewPhase() {
        guard showingMainSummary, !reviewQueue.isEmpty else { return }
        showingMainSummary = false
        currentPhase = .reviewCards
        currentCardIndex = 0
        reviewQueue.shuffle()
        saveDeckResume()
        tutorMood = .encouraging
        tutorMessage = "tutor.review_cards".localized.replacingOccurrences(of: "{count}", with: "\(reviewQueue.count)")
        state = .ready
        setCardIntro()
    }
    
    /// Skip the review phase and go straight to the completion screen (e.g. to practice in Café).
    func skipReviewAndComplete() {
        guard showingMainSummary else { return }
        showingMainSummary = false
        completeSession()
    }
    
    private func setCardIntro() {
        guard let card = currentCard else { return }
        
        let session = UserSession.shared
        let speakLanguage = session.showTargetLanguageFirst ? session.baseLanguageName : session.targetLanguageName
        
        // Check if this is a struggling word
        if strugglingWords.contains(card.id.uuidString) {
            tutorMood = .encouraging
            tutorMessage = "tutor.tricky_word".localized
        } else {
            let intros = [
                "tutor.intro_ready".localized.replacingOccurrences(of: "{language}", with: speakLanguage),
                "tutor.intro_your_turn".localized,
                "tutor.intro_lets_hear_it".localized,
                "tutor.intro_give_it_a_try".localized
            ]
            tutorMood = .neutral
            tutorMessage = intros.randomElement() ?? intros[0]
        }
    }
    
    // MARK: - Audio Playback
    
    /// Speaks the answer side of the card (based on card orientation preference)
    func speakAnswer() {
        guard let card = currentCard else { return }
        if UserSession.shared.showTargetLanguageFirst {
            // If showing target first, answer is base language
            speakBase(card.baseText)
        } else {
            // Normal mode: answer is target language
            speakTarget(card.targetText)
        }
    }
    
    /// ✅ NEW: Reset pronunciation tracking when user wants to retry speaking
    func resetPronunciationForRetry() {
        recognizedText = ""
        pronunciationScore = 0
        spokeBeforeFlip = false
        state = .ready  // ✅ Correct state name
        print("🔄 Pronunciation reset for retry - user can speak again")
    }
    
    /// Speaks the prompt side of the card (based on card orientation preference)
    func speakPrompt() {
        guard let card = currentCard else { return }
        if UserSession.shared.showTargetLanguageFirst {
            // If showing target first, prompt is target language
            speakTarget(card.targetText)
        } else {
            // Normal mode: prompt is base language
            speakBase(card.baseText)
        }
    }
    
    /// Target-language line in the tutor's native voice. Letter drills use the canonical letter name
    /// so "Listen again" always sounds the same.
    private func speakTarget(_ text: String) {
        let line = normalizedLetterSpeechText(text, languageCode: UserSession.shared.targetLanguageCode) ?? text
        say(line, kind: .phrase)
    }
    
    /// Base-language line: the same tutor voice on the multilingual model (spec #12 — she keeps her accent).
    private func speakBase(_ text: String) {
        say(text, kind: .explanation)
    }
    
    private func say(_ text: String, kind: VoiceService.Kind) {
        guard state != .recording else { return }
        Task {
            do {
                try await VoiceService.shared.speak(text, kind: kind)
            } catch {
                print("⚠️ VoiceService: \(error.localizedDescription)")
                tutorMood = .concerned
                tutorMessage = "voice.connection_lost".localized
            }
        }
    }
    
    /// Returns canonical letter-name pronunciation text for spelling drills.
    /// Nil means "not a letter drill"; caller can use normal voice flow.
    private func normalizedLetterSpeechText(_ rawText: String, languageCode: String) -> String? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.count == 1 else { return nil }
        let isLetter = trimmed.unicodeScalars.allSatisfy { CharacterSet.letters.contains($0) }
        guard isLetter else { return nil }

        // Spanish: enforce canonical school-style names so repeat playback does not vary.
        if languageCode.lowercased().hasPrefix("es") {
            let spanishLetterNames: [String: String] = [
                "a": "a",
                "b": "be",
                "c": "ce",
                "d": "de",
                "e": "e",
                "f": "efe",
                "g": "ge",
                "h": "hache",
                "i": "i",
                "j": "jota",
                "k": "ka",
                "l": "ele",
                "m": "eme",
                "n": "ene",
                "ñ": "eñe",
                "o": "o",
                "p": "pe",
                "q": "cu",
                "r": "erre",
                "s": "ese",
                "t": "te",
                "u": "u",
                "v": "uve",
                "w": "uve doble",
                "x": "equis",
                "y": "i griega",
                "z": "zeta"
            ]
            return spanishLetterNames[trimmed] ?? trimmed
        }

        return trimmed
    }
    
    /// Legacy: Speaks the target language text (backward compatibility)
    func speakSpanish() {
        guard let card = currentCard else { return }
        say(card.targetText, kind: .phrase)
    }
    
    /// Legacy: Speaks the base language text (backward compatibility)
    func speakEnglish() {
        guard let card = currentCard else { return }
        speakBase(card.baseText)
    }
    
    // MARK: - Session Management
    
    private func completeSession() {
        state = .completed
        
        // Bonus XP
        sessionXP += xpBonusFullDeck
        if score >= 90 {
            sessionXP += xpBonus90Percent
        }
        
        // Calculate session duration
        let durationSeconds = Int(Date().timeIntervalSince(sessionStartTime))
        
        // Save final progress locally first
        saveProgress()
        saveStrugglingWords()
        addXPToTotal(sessionXP)
        
        // TRACK WORDS STUDIED for Goal Station
        LearningTracker.shared.recordWordsStudied(totalReviewed)
        
        // Clear card index and session counts so next time they start the layer fresh
        if !isPracticeMode {
            deckSessionClosed = true
            LearningSessionStore.shared.delete(kind: .deck, layerCode: layer.code)
        }
        UserDefaults.standard.set(0, forKey: "layer_cardIndex_\(layer.code)")
        UserDefaults.standard.set(0, forKey: "layer_totalCorrect_\(layer.code)")
        UserDefaults.standard.set(0, forKey: "layer_totalReviewed_\(layer.code)")
        UserDefaults.standard.synchronize()
        
        // CLOUD SYNC: Save session to Supabase
        Task {
            isSyncing = true
            if let result = await ProgressService.shared.saveStudySession(
                layerCode: layer.code,
                cardsReviewed: totalReviewed,
                cardsCorrect: totalCorrect,
                xpEarned: sessionXP,
                durationSeconds: durationSeconds,
                score: score
            ) {
                print("☁️ Session synced: Level \(result.currentLevel), XP \(result.totalXp), Streak \(result.currentStreak)")
            } else {
                print("⚠️ Session sync failed (queued for later)")
            }
            isSyncing = false
        }
        
        if score >= 90 {
            tutorMood = .happy
            tutorMessage = "tutor.mastered_layer".localized.replacingOccurrences(of: "{xp}", with: "\(sessionXP)")
            
            // Save last completed layer for café
            UserDefaults.standard.set(layer.code, forKey: "LayRuna_last_completed_layer")
        } else {
            tutorMood = .encouraging
            tutorMessage = "tutor.need_more_practice".localized.replacingOccurrences(of: "{score}", with: "\(score)")
        }
    }
    
    private func saveProgress() {
        // Don't save progress in practice mode - it's just for review
        if isPracticeMode {
            print("📝 Practice mode - not saving progress to prevent affecting unlocks")
            return
        }
        
        // FIXED: Progress should be based on COMPLETION (cards reviewed), not ACCURACY (score)
        // Accuracy (score) determines if they MASTERED it, completion tracks how far they got
        
        let completionProgress = Double(totalReviewed) / Double(layer.cardCount)
        let accuracyValue = Double(score) / 100.0  // This is their accuracy percentage
        
        let cardIndexKey = "layer_cardIndex_\(layer.code)"
        let accuracyKey = "layer_accuracy_\(layer.code)"
        // Part-done: the next card (saveProgress runs right after a card is graded). The completion
        // save keeps writing what it always did.
        let indexToSave = state == .completed ? currentCardIndex : resumeCardIndex
        
        UserDefaults.standard.set(totalCorrect, forKey: "layer_totalCorrect_\(layer.code)")
        UserDefaults.standard.set(totalReviewed, forKey: "layer_totalReviewed_\(layer.code)")
        
        // Save their best accuracy separately
        let previousAccuracy = UserDefaults.standard.double(forKey: accuracyKey)
        if accuracyValue > previousAccuracy && completionProgress >= 0.9 {
            // Only save accuracy if they completed most of the deck
            UserDefaults.standard.set(accuracyValue, forKey: accuracyKey)
        }
        
        // Save current card index for resume
        UserDefaults.standard.set(indexToSave, forKey: cardIndexKey)
        UserDefaults.standard.set(Date(), forKey: "layer_cardIndex_savedAt_\(layer.code)")
        
        // Update last activity
        UserDefaults.standard.set(Date(), forKey: "LayRuna_last_activity")
        
        // FIXED: Only mark as "completed" (for unlock purposes) if:
        // 1. They reviewed ALL cards (100% completion)
        // 2. AND got 90%+ accuracy
        let isFullyMastered = completionProgress >= 0.99 && accuracyValue >= 0.9
        
        // CRITICAL FIX: Use CafeLockHelper to save progress safely
        // This prevents re-locking of downstream layers when user practices old decks
        let progressToSave: Double
        if isFullyMastered {
            progressToSave = 0.9  // 90%+ unlocks café
        } else {
            progressToSave = min(0.89, completionProgress)
        }
        
        // Use the safe save method that won't decrease mastered progress
        CafeLockHelper.saveLayerProgress(progressToSave, for: layer.code)
        
        // Persist struggling words after every card so DrillWordStore sync and Study Hub see full list
        saveStrugglingWords()
        UserDefaults.standard.synchronize()
        
        print("💾 Progress saved: completion=\(Int(completionProgress * 100))%, accuracy=\(score)%, mastered=\(isFullyMastered)")
        
        // Fluency trend: record this session's score for today
        FluencyService.shared.recordSessionEnd(sessionScore: Double(score))
        
        // CLOUD SYNC: Save layer progress (use completion, not accuracy)
        Task {
            await ProgressService.shared.saveLayerProgress(
                layerCode: layer.code,
                progress: isFullyMastered ? 0.9 : min(0.89, completionProgress),
                cardIndex: indexToSave,
                cardsCorrect: totalCorrect,
                cardsReviewed: totalReviewed,
                strugglingWords: Array(strugglingWords)
            )
        }
    }
    
    private func saveStrugglingWords() {
        UserDefaults.standard.set(Array(strugglingWords), forKey: "layer_struggling_\(layer.code)")
        UserDefaults.standard.synchronize()
    }
    
    private func addXPToTotal(_ xp: Int) {
        let currentTotal = UserDefaults.standard.integer(forKey: "LayRuna_total_xp")
        UserDefaults.standard.set(currentTotal + xp, forKey: "LayRuna_total_xp")
        updateStreak()
        UserDefaults.standard.synchronize()
        
        // Also update via ProgressService (keeps local backup in sync)
        let level = (currentTotal + xp) / 100
        let streak = UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
        ProgressService.shared.saveProgressLocally(xp: currentTotal + xp, level: level, streak: streak)
    }
    
    private func updateStreak() {
        let defaults = UserDefaults.standard
        let lastDate = defaults.object(forKey: "LayRuna_last_streak_date") as? Date ?? Date.distantPast
        
        if !Calendar.current.isDate(lastDate, inSameDayAs: Date()) {
            let currentStreak = defaults.integer(forKey: "LayRuna_streak_days")
            let hoursSince = Date().timeIntervalSince(lastDate) / 3600
            
            if hoursSince <= 48 {
                defaults.set(currentStreak + 1, forKey: "LayRuna_streak_days")
            } else {
                defaults.set(1, forKey: "LayRuna_streak_days")
            }
            defaults.set(Date(), forKey: "LayRuna_last_streak_date")
        }
    }
    
    func resetSession() {
        currentCardIndex = 0
        currentPhase = .mainCards
        cards = layer.cards.shuffled()
        reviewQueue = []
        cardAttempts = [:]
        totalCorrect = 0
        totalReviewed = 0
        sessionXP = 0
        showAnswer = false
        showTip = false
        recognizedText = ""
        pronunciationScore = 0
        tutorGrade = ""
        tutorFeedback = ""
        spokeBeforeFlip = false  // Reset speech tracking
        state = .ready
        showError = false
        currentError = nil
        sessionStartTime = Date()  // Reset session timer
        showingMainSummary = false
        if !isPracticeMode {
            deckSessionClosed = false
            LearningSessionStore.shared.delete(kind: .deck, layerCode: layer.code)
        }
        
        UserDefaults.standard.set(0, forKey: "layer_cardIndex_\(layer.code)")
        UserDefaults.standard.set(0, forKey: "layer_totalCorrect_\(layer.code)")
        UserDefaults.standard.set(0, forKey: "layer_totalReviewed_\(layer.code)")
        UserDefaults.standard.synchronize()
        
        setTutorGreeting()
    }
    
    // MARK: - Tutor Messages
    
    private func setTutorGreeting() {
        let greetings = [
            "tutor.greeting_ready".localized.replacingOccurrences(of: "{layer}", with: layer.name),
            "tutor.greeting_welcome_back".localized.replacingOccurrences(of: "{layer}", with: layer.name),
            "tutor.greeting_vamos".localized.replacingOccurrences(of: "{layer}", with: layer.name),
            "tutor.greeting_master_cards".localized.replacingOccurrences(of: "{count}", with: "\(layer.cardCount)")
        ]
        tutorMood = .happy
        tutorMessage = greetings.randomElement() ?? greetings[0]
    }
    
    // MARK: - Helper Functions
    
    /// True when the two expected tokens are a masculine/feminine pair (no slash in text — rare layout).
    private func isGenderAlternateOrList(_ words: Set<String>) -> Bool {
        guard words.count == 2 else { return false }
        let arr = Array(words)
        let a = arr[0], b = arr[1]
        return isMascFemAlternate(expected: a, spoken: b) || isMascFemAlternate(expected: b, spoken: a)
    }
    
    /// User mastered the card if they said at least one token that matches any listed form (exact or gender alternate).
    private func spokenMatchesAnyExpectedAlternate(spokenWords: Set<String>, expectedWords: Set<String>) -> Bool {
        guard !spokenWords.isEmpty else { return false }
        for spoken in spokenWords {
            var matchedThis = false
            for exp in expectedWords {
                if spoken == exp || isMascFemAlternate(expected: exp, spoken: spoken) || isMascFemAlternate(expected: spoken, spoken: exp) {
                    matchedThis = true
                    break
                }
            }
            if !matchedThis { return false }
        }
        return true
    }
    
    /// Returns true if expected and spoken are masculine/feminine alternates (e.g. gato/gata, bueno/buena).
    /// When the user says one correct gender form, count it as 100% for the card.
    private func isMascFemAlternate(expected: String, spoken: String) -> Bool {
        let e = expected.lowercased()
        let s = spoken.lowercased()
        if e == s { return true }
        // -o / -a (gato/gata, bueno/buena)
        if e.count >= 2, s.count >= 2 {
            let eDrop = String(e.dropLast())
            let sDrop = String(s.dropLast())
            if eDrop == sDrop && ((e.hasSuffix("o") && s.hasSuffix("a")) || (e.hasSuffix("a") && s.hasSuffix("o"))) {
                return true
            }
            // -or / -ora (trabajador/trabajadora)
            if e.hasSuffix("or"), s.hasSuffix("ora"), e + "a" == s { return true }
            if s.hasSuffix("or"), e.hasSuffix("ora"), s + "a" == e { return true }
            // -ón / -ona (camión/camiona less common; -ón/-ona for person: campeón/campeona)
            if e.hasSuffix("ón"), s.hasSuffix("ona") { return String(e.dropLast(2)) == String(s.dropLast(3)) }
            if s.hasSuffix("ón"), e.hasSuffix("ona") { return String(s.dropLast(2)) == String(e.dropLast(3)) }
        }
        return false
    }
    
    /// Calculate string similarity using Levenshtein distance
    private func stringSimilarity(_ s1: String, _ s2: String) -> Double {
        let empty = [Int](repeating: 0, count: s2.count)
        var last = [Int](0...s2.count)
        
        for (i, char1) in s1.enumerated() {
            var cur = [i + 1] + empty
            for (j, char2) in s2.enumerated() {
                cur[j + 1] = char1 == char2 ? last[j] : min(last[j], last[j + 1], cur[j]) + 1
            }
            last = cur
        }
        
        let maxLength = max(s1.count, s2.count)
        guard maxLength > 0 else { return 1.0 }
        
        let distance = last.last ?? maxLength
        return 1.0 - Double(distance) / Double(maxLength)
    }
}
