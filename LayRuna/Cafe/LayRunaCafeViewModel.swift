// LayRunaCafeViewModel.swift
// LayRuna - Café Conversation ViewModel
// UPDATED: Integrated TutorIntelligenceService, VocabularyElicitationEngine, EnhancedCafePromptBuilder

import Foundation
import SwiftUI
import AVFoundation
// Removed: import Speech - Now using WhisperSpeechService for better accuracy
import Combine
import Supabase

// NOTE: VocabularyWord, CafeMessage, TutorMood, CafeInputMode are defined in CafeModels.swift

// MARK: - Conversation Context

struct ConversationTurn: Codable {
    let role: String  // "user" or "assistant"
    let content: String
}

// MARK: - ViewModel

@MainActor
class LayRunaCafeViewModel: ObservableObject {
    
    // MARK: - Published Properties
    @Published var sessionTime: TimeInterval = 0
    @Published var showVocabularyProgress = false
    @Published var tutorName: String = "Sofia"
    @Published var tutorMood: TutorMood = .neutral
    @Published var tutorStatusText = "Ready to chat!"  // unused in UI
    @Published var isTutorSpeaking = false
    @Published var speakingScale: CGFloat = 1.0
    @Published var messages: [CafeMessage] = []
    @Published var isTyping = false
    @Published var suggestions: [String] = []
    @Published var inputMode: CafeInputMode = .voice
    @Published var textInput = ""
    /// Sentence builder: translation of user's input into target language (so they can speak it to the tutor).
    @Published var sentenceBuilderTranslation: String?
    @Published var isTranslatingSentence = false
    @Published var sentenceBuilderError: String?
    @Published var isRecording = false
    @Published var audioLevel: CGFloat = 0
    @Published var liveTranscription = ""
    @Published var vocabularyWords: [VocabularyWord] = []

    /// Shown for network/AI/recording failures. Retry closure is optional.
    @Published var recoveryMessage: String?
    @Published var recoveryAllowsRetry: Bool = false
    private var recoveryRetryAction: (() -> Void)?

    // MARK: - Tutor brain (ai-tutor `cafe_turn` role-play)

    /// Extra info shown under a tutor bubble (corrections tip card + out-of-character coach tip).
    struct BrainBubbleExtras {
        let corrections: [BrainCorrection]
        let coachTip: String?
    }

    /// True while the Café is driven by the shared tutor brain; false → existing chat path.
    @Published var brainActive = false
    @Published var brainStageIndex = 0
    @Published var brainStageTitle = ""
    @Published var brainScenarioTitle = ""
    @Published var brainStageCount = 0
    @Published var brainCompletedStages: Set<Int> = []
    @Published var brainSceneOver = false
    /// Server suggestions (target language) shown as tappable chips.
    @Published var brainSuggestions: [String] = []
    @Published var brainExtras: [UUID: BrainBubbleExtras] = [:]
    /// Every correction this session, for the recap sheet.
    @Published var brainCorrectionsLog: [BrainCorrection] = []
    @Published var showSessionRecap = false
    private var brainCards: [BrainCard] = []
    private var brainFailures = 0
    private var brainProfileSent = false
    private var nextMessageIsSpoken = false
    private var spokenMessageCount = 0
    private var typedMessageCount = 0
    private var learnerLinesThisSession: [String] = []

    /// All scenario stages done (always true when the brain isn't driving the session).
    var brainStagesSatisfied: Bool {
        guard brainActive else { return true }
        if brainSceneOver { return true }
        return brainStageCount > 0 && brainCompletedStages.count >= brainStageCount
    }

    /// Café completion (CONTRACT): every scenario stage complete AND ≥ 90% of the layer's words used.
    var isCafeSessionComplete: Bool { hasCompletedVocabulary && brainStagesSatisfied }

    /// Active-layer words used / not used this session (recap).
    var usedWordsThisSessionList: [VocabularyWord] {
        activeLayerWords.filter { wordsUsedThisSession.contains($0.targetText) }
    }
    var missedWordsThisSession: [VocabularyWord] {
        activeLayerWords.filter { !wordsUsedThisSession.contains($0.targetText) }
    }
    private var activeLayerWords: [VocabularyWord] {
        guard let active = normalizedActiveLayerCode else { return vocabularyWords }
        return vocabularyWords.filter { $0.layerCode.lowercased() == active }
    }
    var userMessageCount: Int { messages.filter { $0.isUser }.count }

    // MARK: - Sentence Builder
    
    // Current layer being practiced
    @Published var currentLayerCode: String?
    
    // Selected tutor personality
    internal var selectedPersonality: TutorPersonality?
    
    // User's base language for translations
    @AppStorage("baseLanguageCode") private var baseLanguageCode: String = "en-US"
    @AppStorage("baseLanguageName") internal var baseLanguageName: String = "English"
    
    // MARK: - Conversation History (for AI context)
    internal var conversationHistory: [ConversationTurn] = []
    
    // MARK: - Speech Lock (prevent overlapping TTS)
    private var isSpeechLocked = false
    private var pendingSpeech: String?
    
    // MARK: - Speech State Tracking (FEB 8 FIX)
    private var speakingStartTime: Date?
    private let maxSpeakingDuration: TimeInterval = 10.0
    
    // MARK: - Session State Management
    private var sessionEnded = false  // Prevents speech after exit
    private var hasCelebrated = false  // Prevents multiple celebration messages
    internal var activeSpeechTask: Task<Void, Never>?  // Track active speech task

    // 🔧 FIX: Thread-safe session state
    private var sessionEndedLock = NSLock()
    internal var layersMarkedCompleteThisSession: Set<String> = []
    
    var isSessionActive: Bool {
        sessionEndedLock.lock()
        defer { sessionEndedLock.unlock() }
        return !sessionEnded
    }
    
    func markSessionEnded() {
        sessionEndedLock.lock()
        sessionEnded = true
        sessionEndedLock.unlock()
        print("🔴 Session marked as ENDED")
    }
    
    // MARK: - NEW: Intelligence Services
    private let promptBuilder = EnhancedCafePromptBuilder()
    private let elicitationEngine = VocabularyElicitationEngine()
    private var currentElicitationStrategies: [ElicitationStrategy] = []
    
    // MARK: - NEW: Simple Conversation Tracking
    private var askedQuestions: Set<String> = []
    private var discussedTopics: Set<String> = []
    
    // MARK: - Topic Rotation Tracking (FEB 8 FIX)
    private var currentTopic: String? = nil
    private var turnsOnCurrentTopic: Int = 0
    private let maxTurnsPerTopic: Int = 3
    private var topicsDiscussedThisSession: Set<String> = []
    
    // MARK: - NEW: Vocabulary Progress Persistence
    private let vocabProgressService = VocabularyProgressService.shared
    
    // Track which layers contributed vocabulary (so we can mark ALL as café-complete)
    private var layersWithVocabulary: [String] = []
    /// When true, café should prioritize current layer (plus one prior mastered layer for cumulative practice).
    private var preferCurrentLayerVocabulary = false
    
    /// Words used in this session only (not from Supabase). Drives progress bar and "completed" so re-entering café doesn’t show completed.
    private var wordsUsedThisSession: Set<String> = []

    private var normalizedActiveLayerCode: String? {
        currentLayerCode?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Expected vocabulary size for a layer (source of truth = curriculum card count; fallback to currently loaded words).
    private func expectedWordCount(for layerCode: String) -> Int {
        let code = layerCode.lowercased()
        let expected = LayerMethodCurriculum.cardCounts[code] ?? 0
        if expected > 0 { return expected }
        return vocabularyWords.filter { $0.layerCode.lowercased() == code }.count
    }

    private func usedWordCountThisSession(for layerCode: String) -> Int {
        let code = layerCode.lowercased()
        return vocabularyWords.filter {
            $0.layerCode.lowercased() == code && wordsUsedThisSession.contains($0.targetText)
        }.count
    }
    
    // MARK: - Computed Properties
    var sessionTimeFormatted: String {
        let minutes = Int(sessionTime) / 60
        let seconds = Int(sessionTime) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
    
    var formattedTime: String { sessionTimeFormatted }
    
    /// Words used ever (including from Supabase). Use for tray “X of Y” total.
    var wordsUsedCount: Int { vocabularyWords.filter { $0.wasUsed }.count }
    var totalWordsCount: Int { vocabularyWords.count }
    /// Words used this session for the active layer.
    var wordsUsedThisSessionCount: Int {
        guard let active = normalizedActiveLayerCode else {
            return vocabularyWords.filter { wordsUsedThisSession.contains($0.targetText) }.count
        }
        return usedWordCountThisSession(for: active)
    }
    /// Progress 0...1 based on expected active-layer vocabulary size (not just loaded subset).
    var vocabularyProgress: CGFloat {
        guard let active = normalizedActiveLayerCode else { return 0 }
        let expected = expectedWordCount(for: active)
        guard expected > 0 else { return 0 }
        return CGFloat(usedWordCountThisSession(for: active)) / CGFloat(expected)
    }
    
    /// True only when 90%+ of expected active-layer words have been used this session.
    var hasCompletedVocabulary: Bool { vocabularyProgress >= 0.9 }
    
    // MARK: - Private Properties
    private var deck: Deck?
    private var sessionTimer: Timer?
    private var speakingAnimationTimer: Timer?
    
    // MARK: - Speech Recognition (Whisper-based)
    // Using OpenAI Whisper for superior accuracy across all languages
    internal let whisperService = WhisperSpeechService.shared
    private var audioLevelCancellable: AnyCancellable?
    
    // MARK: - Target Language Settings (dynamic, not hardcoded)
    // FIX: Use UserDefaults directly to avoid stale UserSession singleton values
    // (Same fix applied to LayerDeckListView and LayerModels per Jan 6 handoff)
    internal var targetLanguageCode: String {
        // Get the 2-letter DB code (e.g., "es", "fr", "de")
        // First try the explicit DB code, then extract from full TTS code
        if let dbCode = UserDefaults.standard.string(forKey: "targetLanguageDbCode"), !dbCode.isEmpty {
            return dbCode
        }
        let fullCode = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
        return String(fullCode.prefix(2))
    }
    internal var targetLanguageName: String {
        UserDefaults.standard.string(forKey: "targetLanguageName") ?? "Spanish"
    }
    // NOTE: baseLanguageCode and baseLanguageName are declared above as @AppStorage properties
    // They default to "en-US" and "English" respectively
    
    private var speechRecognizerLocale: String {
        // Map language codes to speech recognizer locales
        switch targetLanguageCode {
        case "en": return "en-US"
        case "es": return "es-ES"
        case "fr": return "fr-FR"
        case "de": return "de-DE"
        case "it": return "it-IT"
        case "pt": return "pt-BR"
        case "ja": return "ja-JP"
        case "ko": return "ko-KR"
        case "zh": return "zh-CN"
        case "ru": return "ru-RU"
        case "ar": return "ar-SA"
        case "hi": return "hi-IN"
        case "ca": return "ca-ES"
        default: return "en-US"
        }
    }
    private var baseLanguageLocale: String {
        switch baseLanguageCode {
        case "en": return "en-US"
        case "es": return "es-ES"
        case "fr": return "fr-FR"
        case "de": return "de-DE"
        case "it": return "it-IT"
        case "pt": return "pt-BR"
        case "ja": return "ja-JP"
        case "ko": return "ko-KR"
        case "zh": return "zh-CN"
        case "ca": return "ca-ES"
        default: return "en-US"
        }
    }
    internal var elevenLabsService: ElevenLabsService { ElevenLabsService.shared }
    private var sessionStartTime: Date = Date()
    
    // Keys for persistence
    private let cafeProgressKey = "LayRuna_cafe_word_progress"
    
    init() {
        // Monitor Whisper audio levels for UI feedback
        audioLevelCancellable = whisperService.$audioLevel
            .receive(on: DispatchQueue.main)
            .sink { [weak self] level in
                self?.audioLevel = CGFloat(level)
            }
        
        print("🎤 Whisper service initialized for \(targetLanguageName)")
        
        requestSpeechPermission()
        loadSelectedPersonality()
        
        // 🔧 FIX: Configure unified audio session ONCE
        configureUnifiedAudioSession()
    }
    
    // MARK: - Load Selected Personality
    private func loadSelectedPersonality() {
        let activeTutor = UserSession.shared.activeTutor
        self.selectedPersonality = activeTutor
        self.tutorName = avatarName(for: activeTutor.id)
        print("🎭 Loaded personality: \(activeTutor.id) → \(tutorName)")
    }
    
    private func avatarName(for personalityId: String) -> String {
        switch personalityId {
        case "friendly": return "Sofia"
        case "direct": return "George"
        case "playful": return "Kayla"
        case "calm": return "Claudia"
        case "business": return "Fred"
        default: return "Sofia"
        }
    }
    
    // MARK: - Unified Audio Session
    
    /// Configure audio session ONCE for both playback and recording
    internal func configureUnifiedAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .voiceChat,
                options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
            )
            try session.setActive(true)
            print("🔊 Unified audio session configured - ready for playback AND recording")
        } catch {
            print("❌ Failed to configure unified audio session: \(error)")
        }
    }
    
    // MARK: - Setup Methods
    
    // MARK: - Auto-Detect Current Layer
    
    /// Automatically determine the user's active practice layer.
    ///
    /// Policy:
    /// - Return the first unlocked layer that is NOT fully complete across all gates
    ///   (study >= 90%, lesson complete, café complete).
    /// - This keeps Café focused on the current layer instead of carrying old mastered words.
    private func detectCurrentLayer() -> String {
        let allLayers = LayerMethodCurriculum.allLayersSorted
        let placementLevel = UserDefaults.standard.string(forKey: "placementLevelCode") ?? "L0"

        // Lesson → Deck → Café: prefer the first layer whose Café is open (deck ≥ 90%) but not yet completed.
        for layer in allLayers where LayerUnlockHelper.isCafeOpen(layerCode: layer.code) && !LocalProgressStore.cafeCompleted(layer.code) {
            if LayerUnlockHelper.isLayerUnlocked(layer, placementLevelCode: placementLevel) {
                print("🔍 Auto-detected café layer (deck ≥ 90%, café pending): \(layer.code)")
                return layer.code
            }
        }

        for layer in allLayers {
            guard LayerUnlockHelper.isLayerUnlocked(layer, placementLevelCode: placementLevel) else { continue }
            let code = layer.code
            let pExact = UserDefaults.standard.double(forKey: "layer_progress_\(code)")
            let pLower = UserDefaults.standard.double(forKey: "layer_progress_\(code.lowercased())")
            let progress = max(pExact, pLower)
            let lessonDone = LocalProgressStore.lessonCompleted(code)
            let cafeDone = LocalProgressStore.cafeCompleted(code)
            let fullyDone = progress >= 0.9 && lessonDone && cafeDone
            if !fullyDone {
                print("🔍 Auto-detected active practice layer: \(code) (p=\(Int(progress * 100)) lesson=\(lessonDone) cafe=\(cafeDone))")
                return code
            }
        }

        // If everything unlocked is complete, default to the highest unlocked layer for review.
        for layer in allLayers.reversed() {
            if LayerUnlockHelper.isLayerUnlocked(layer, placementLevelCode: placementLevel) {
                print("🔍 Auto-detected review layer fallback: \(layer.code)")
                return layer.code
            }
        }

        if let first = allLayers.first {
            print("🔍 Auto-detected current layer fallback: \(first.code)")
            return first.code
        }
        print("🔍 Auto-detected current layer fallback: 1a")
        return "1a"
    }
    // MARK: - Session State Management
    
    private func resetSessionState() {
        sessionEndedLock.lock()
        sessionEnded = false
        sessionEndedLock.unlock()
        
        self.sessionStartTime = Date()
        askedQuestions.removeAll()
        discussedTopics.removeAll()
        
        // Reset topic tracking (FEB 8 FIX)
        currentTopic = nil
        turnsOnCurrentTopic = 0
        topicsDiscussedThisSession.removeAll()
        
        self.hasCelebrated = false
        self.layersMarkedCompleteThisSession = []
        self.wordsUsedThisSession = []

        brainActive = false
        brainStageIndex = 0
        brainStageTitle = ""
        brainScenarioTitle = ""
        brainStageCount = 0
        brainCompletedStages = []
        brainSceneOver = false
        brainSuggestions = []
        brainExtras = [:]
        brainCorrectionsLog = []
        brainFailures = 0
        brainProfileSent = false
        nextMessageIsSpoken = false
        spokenMessageCount = 0
        typedMessageCount = 0
        learnerLinesThisSession = []
        showSessionRecap = false
        
        activeSpeechTask?.cancel()
        activeSpeechTask = nil
        
        elevenLabsService.stop()
        whisperService.stopRecording()
        
        print("✅ Session state reset - ready for new session")
    }

    
    func setupSession(with deck: Deck?) {
        // Don't setup if café is locked
        guard CafeLockHelper.isCafeUnlocked else {
            print("☕ Café is locked - not starting session")
            return
        }
        
        self.deck = deck
        self.preferCurrentLayerVocabulary = false
        
        // AUTO-DETECT CURRENT LAYER if not already set
        if currentLayerCode == nil {
            currentLayerCode = detectCurrentLayer()
            print("☕ No layer specified - auto-detected: \(currentLayerCode ?? "1a")")
        }
        
        // CRITICAL: Reset session-only state so "completed" reflects THIS session, not a previous one
        resetSessionState()
        self.sessionStartTime = Date()
        self.sessionEnded = false
        startSessionTimer()
        // Audio session configured by ElevenLabsService
        
        // Load vocabulary FIRST, then send welcome message
        activeSpeechTask = Task {
            await loadAllCompletedVocabularyAsync()  // This also loads saved progress
            await startBrainOrWelcome()
        }
    }
    
    func setupSession(with layer: Layer) {
        guard CafeLockHelper.isCafeUnlocked else {
            print("☕ Café is locked - not starting session")
            return
        }
        
        self.currentLayerCode = layer.code
        self.preferCurrentLayerVocabulary = true
        resetSessionState()
        startSessionTimer()
        
        activeSpeechTask = Task {
            await loadAllCompletedVocabularyAsync()
            await startBrainOrWelcome()
            print("☕ Café session started with \(vocabularyWords.count) total vocabulary words")
        }
    }
    
    func setupSession(withLayerCode code: String) {
        guard CafeLockHelper.isCafeUnlocked else {
            print("☕ Café is locked - not starting session")
            return
        }
        
        self.currentLayerCode = code
        self.preferCurrentLayerVocabulary = true
        resetSessionState()
        startSessionTimer()
        
        activeSpeechTask = Task {
            await loadAllCompletedVocabularyAsync()
            await startBrainOrWelcome()
        }
    }
    
    // MARK: - Load Vocabulary from Completed Layers (Supabase)
    
    /// Async version that waits for vocabulary to load
    private func loadAllCompletedVocabularyAsync() async {
        print("📚 ========== LOADING VOCABULARY ==========")
        
        do {
            let words = try await fetchVocabularyFromCompletedLayers()
            await MainActor.run {
                self.vocabularyWords = words
            }
            
            // UPDATED: Load vocabulary progress from Supabase instead of UserDefaults
            await loadProgressFromSupabase()
            
            await MainActor.run {
                // Generate elicitation strategies after loading vocabulary
                self.generateElicitationStrategies()
                
                print("📚 ========== VOCABULARY LIST ==========")
                for (index, word) in self.vocabularyWords.prefix(20).enumerated() {
                    print("📚 [\(index)] '\(word.targetText)' → '\(word.english)'")
                }
                if self.vocabularyWords.count > 20 {
                    print("📚 ... and \(self.vocabularyWords.count - 20) more words")
                }
                print("📚 Total: \(self.vocabularyWords.count) vocabulary words loaded")
                print("📚 =========================================")
            }
        } catch {
            print("❌ Failed to load vocabulary from Supabase: \(error)")
            await MainActor.run {
                self.loadFallbackVocabulary()
            }
        }
    }
    
    /// Fire-and-forget version (kept for backwards compatibility if needed)
    private func loadAllCompletedVocabulary() {
        Task {
            await loadAllCompletedVocabularyAsync()
        }
    }
    
    // MARK: - Topic Classification & Rotation (FEB 8 FIX)
    
    private func classifyTopic(_ text: String) -> String? {
        CafeTopicEngine.classifyTopic(text)
    }
    
    private func shouldForceTopicChange() -> Bool {
        guard currentTopic != nil else { return false }
        return turnsOnCurrentTopic >= maxTurnsPerTopic
    }
    
    private func pickNextTopic() -> String? {
        CafeTopicEngine.pickNextTopic(vocabularyWords: vocabularyWords, topicsDiscussedThisSession: topicsDiscussedThisSession)
    }
    
    private func classifyTopicForWord(_ word: VocabularyWord) -> String? {
        CafeTopicEngine.classifyTopicForWord(word)
    }
    
    private func topicExamples(for topic: String) -> String {
        CafeTopicEngine.topicExamples(for: topic)
    }
    
    // MARK: - AI System Prompt (FIXED: Language-agnostic for all 12 supported languages)

    private func buildSystemPrompt() -> String {
        let personality = selectedPersonality ?? TutorPersonalityLibrary.defaultPersonality
        let memory = TutorMemoryService.shared.memory
        let learningProfile = TutorIntelligenceService.shared.learningProfile
        
        // Extract tutor name from personality
        let tutorName = personality.displayName ?? personality.id.capitalized
        
        // Use stored fluency (0–10) from FluencyService (single source of truth)
        let fluencyLevel = FluencyService.shared.fluencyLevelForCafePrompt
        
        // NEW: Get recent conversation context
        let recentContext = buildRecentContext()
        
        // NEW (FEB 8): Check if we should force a topic change
        let forcingTopicChange = shouldForceTopicChange()
        var topicGuidance = ""
        
        if forcingTopicChange {
            if let nextTopic = pickNextTopic() {
                print("🎯 FORCING TOPIC CHANGE: \(currentTopic ?? "none") → \(nextTopic)")
                topicGuidance = """
                
                🚨 CRITICAL: You have discussed \(currentTopic ?? "the same topic") for \(turnsOnCurrentTopic) turns.
                SWITCH TOPICS NOW!
                
                Your NEXT response MUST shift the conversation to: \(nextTopic.uppercased())
                
                Examples for \(nextTopic):
                """ + topicExamples(for: nextTopic) + """
                
                Be NATURAL but definitely shift the conversation!
                """
            }
        } else if let topic = currentTopic {
            topicGuidance = """
            
            Current topic: \(topic) (turn \(turnsOnCurrentTopic)/\(maxTurnsPerTopic))
            You can continue this topic, but consider variety after \(maxTurnsPerTopic - turnsOnCurrentTopic) more turns.
            """
        }
        
        // Build system prompt with personality (tone + teaching style), learning profile, mistake patterns, and adaptive user state
        let basePrompt = EnhancedCafePromptBuilder.buildSystemPrompt(
            targetLanguage: targetLanguageName,
            baseLanguage: baseLanguageName,
            tutorName: tutorName,
            tutorToneStyle: personality.toneStyle,
            tutorTeachingStyle: personality.teachingStyle,
            tutorMemory: memory,
            vocabularyWords: vocabularyWords,
            currentLayer: currentLayerCode ?? "1a",
            fluencyLevel: fluencyLevel,
            learningProfile: learningProfile,
            recentConversation: recentContext,
            userState: TutorIntelligenceService.shared.userState
        )
        
        return basePrompt + topicGuidance
    }
    
    // MARK: - Build Recent Context
    
    private func buildRecentContext() -> String {
        guard !conversationHistory.isEmpty else {
            return ""
        }
        
        var context = "RECENT CONVERSATION CONTEXT:\n"
        
        // Add last 5 turns
        let lastFive = Array(conversationHistory.suffix(5))
        for turn in lastFive {
            let speaker = turn.role == "user" ? "Student" : "You (Sofia)"
            let preview = String(turn.content.prefix(100))
            context += "- \(speaker): \(preview)\n"
        }
        
        // Add questions already asked (keep more so we avoid repetition)
        if !askedQuestions.isEmpty {
            let recentQuestions = Array(askedQuestions.suffix(12))
            context += "\nQUESTIONS YOU ALREADY ASKED (do NOT ask any of these again): "
            context += recentQuestions.joined(separator: " | ")
            context += "\n"
        }
        
        context += "\n"
        
        return context
    }

    // MARK: - Vocabulary Loading
    
    /// Fetch vocabulary from Supabase for completed layers
    private func fetchVocabularyFromCompletedLayers() async throws -> [VocabularyWord] {
        var allWords: [VocabularyWord] = []
        
        // Get current layer code
        let layerCode = (currentLayerCode ?? "1a").lowercased()
        let levelPrefix = String(layerCode.prefix(1))
        
        print("📚 Loading vocabulary for Layer Level \(levelPrefix)")
        
        let allLayers = LayerMethodCurriculum.allLayersSorted
        var layerCodesToLoad: [String] = []

        if preferCurrentLayerVocabulary, let currentLayer = allLayers.first(where: { $0.code.lowercased() == layerCode }) {
            // Focused mode: current layer only.
            layerCodesToLoad.append(currentLayer.code)
            print("📚 Focused café mode: including current layer \(currentLayer.code)")
        } else {
            // Default mode: still keep the bank clean and focused to a single active layer.
            if let currentLayer = allLayers.first(where: { $0.code.lowercased() == layerCode }) {
                layerCodesToLoad.append(currentLayer.code)
                print("📚 Default café mode: including active layer \(currentLayer.code)")
            }
        }
        
        print("📚 Will load vocabulary from layers: \(layerCodesToLoad.joined(separator: ", "))")
        
        self.layersWithVocabulary = layerCodesToLoad
        
        let baseLang = String(baseLanguageCode.prefix(2))
        let repo = DeckRepository.shared
        
        for code in layerCodesToLoad {
            do {
                let cards = try await repo.fetchCardsForLayer(
                    layerCode: code,
                    targetLanguageCode: targetLanguageCode,
                    baseLanguageCode: baseLang
                )
                print("📚 Layer \(code): loaded \(cards.count) cards")
                if code.lowercased() == layerCode {
                    self.brainCards = cards.prefix(40).map { BrainCard(id: $0.id.uuidString, front: $0.front, back: $0.back) }
                }
                for card in cards {
                    let newWord = VocabularyWord(
                        baseText: card.front,
                        targetText: card.back,
                        layerCode: code,
                        wasUsed: false
                    )
                    let isDuplicate = allWords.contains { $0.targetText.lowercased() == newWord.targetText.lowercased() }
                    if !isDuplicate { allWords.append(newWord) }
                }
            } catch {
                print("⚠️ Failed to load layer \(code): \(error)")
            }
        }
        
        print("📚 Total vocabulary loaded: \(allWords.count) words")
        return allWords
    }
    
    // MARK: - Elicitation Strategies
    
    private func generateElicitationStrategies() {
        let memory = TutorMemoryService.shared.memory
        let learningProfile = TutorIntelligenceService.shared.learningProfile
        
        currentElicitationStrategies = elicitationEngine.generateStrategies(
            for: vocabularyWords,
            using: memory,
            learningProfile: learningProfile
        )
        
        print("🎯 Generated \(currentElicitationStrategies.count) elicitation strategies")
        
        // Log a few examples
        for strategy in currentElicitationStrategies.prefix(3) {
            print("🎯 Strategy for '\(strategy.targetWord)': \(strategy.approach) - \(strategy.samplePrompt)")
        }
    }
    
    // MARK: - Fallback Vocabulary
    
    private func loadFallbackVocabulary() {
        print("📚 Loading fallback vocabulary (basic words)")
        // Provide some basic words as fallback
        vocabularyWords = [
            VocabularyWord(baseText: "Hello", targetText: "Hola", layerCode: "1a", wasUsed: false),
            VocabularyWord(baseText: "Goodbye", targetText: "Adiós", layerCode: "1a", wasUsed: false),
            VocabularyWord(baseText: "Thank you", targetText: "Gracias", layerCode: "1a", wasUsed: false),
            VocabularyWord(baseText: "Please", targetText: "Por favor", layerCode: "1a", wasUsed: false)
        ]
    }
    // MARK: - Progress Persistence (UPDATED: Supabase)
    
    /// Load vocabulary progress from Supabase
    private func loadProgressFromSupabase() async {
        // Skip if user not authenticated
        guard UserSession.shared.isAuthenticated else {
            print("❌ User not authenticated for vocabulary progress")
            return
        }
        
        let userId = UserSession.shared.userId.uuidString
        
        do {
            let usedWords = try await vocabProgressService.loadUsedWords(for: userId)
            print("📂 Loaded saved café progress: \(usedWords.count) words already used")
            
            // Update wasUsed status on all vocabulary words
            await MainActor.run {
                // In focused layer mode we always re-practice the layer words,
                // even if they were used in prior sessions.
                if self.preferCurrentLayerVocabulary {
                    for i in 0..<self.vocabularyWords.count {
                        self.vocabularyWords[i].wasUsed = false
                    }
                    print("✅ Focused layer session: reset wasUsed flags for current lesson practice")
                } else {
                    let usedWordsSet = Set(usedWords)
                    for i in 0..<self.vocabularyWords.count {
                        if usedWordsSet.contains(self.vocabularyWords[i].targetText) {
                            self.vocabularyWords[i].wasUsed = true
                        }
                    }
                }
                
                let usedCount = self.vocabularyWords.filter { $0.wasUsed }.count
                print("✅ Marked \(usedCount)/\(self.vocabularyWords.count) words as already used")
            }
            
        } catch {
            print("❌ Failed to load vocabulary progress: \(error)")
            // Fall back to UserDefaults if Supabase fails
            await MainActor.run {
                self.loadSavedProgressLegacy()
            }
        }
    }
    
    /// Legacy UserDefaults loader (fallback only)
    private func loadSavedProgressLegacy() {
        guard let data = UserDefaults.standard.data(forKey: cafeProgressKey),
              let savedWords = try? JSONDecoder().decode([String: Bool].self, from: data) else {
            return
        }
        
        // Mark words that were previously used
        for i in 0..<vocabularyWords.count {
            let key = vocabularyWords[i].targetText.lowercased()
            if savedWords[key] == true {
                vocabularyWords[i].wasUsed = true
            }
        }
        
        print("📂 Loaded café progress from local storage (legacy): \(wordsUsedCount) words")
    }
    
    /// Save a single word to Supabase
    private func saveWordProgressToSupabase(_ word: VocabularyWord) {
        guard UserSession.shared.isAuthenticated else { return }
        let userId = UserSession.shared.userId.uuidString
        
        Task {
            do {
                try await vocabProgressService.markWordAsUsed(
                    wordText: word.targetText,
                    baseText: word.baseText,
                    layerCode: word.layerCode,
                    userId: userId,
                    sessionId: nil  // Can add session tracking later
                )
            } catch {
                print("⚠️ Failed to save vocabulary progress to Supabase: \(error)")
                // Fall back to UserDefaults save
                self.saveProgressLegacy()
            }
        }
    }
    
    /// Batch save multiple words to Supabase. Only words with wasUsed == true should be passed.
    private func saveWordsProgressToSupabase(_ words: [VocabularyWord]) {
        guard UserSession.shared.isAuthenticated else { return }
        let usedOnly = words.filter { $0.wasUsed }
        guard !usedOnly.isEmpty else { return }
        let userId = UserSession.shared.userId.uuidString
        
        Task {
            let wordsToSave = usedOnly.map { word in
                (wordText: word.targetText, baseText: word.baseText, layerCode: word.layerCode)
            }
            
            do {
                try await vocabProgressService.markWordsAsUsed(
                    words: wordsToSave,
                    userId: userId,
                    sessionId: nil
                )
            } catch {
                print("⚠️ Failed to batch save vocabulary progress: \(error)")
                // Fall back to UserDefaults save
                self.saveProgressLegacy()
            }
        }
    }
    
    /// Legacy UserDefaults saver (fallback only)
    private func saveProgressLegacy() {
        var progressDict: [String: Bool] = [:]
        for word in vocabularyWords where word.wasUsed {
            progressDict[word.targetText.lowercased()] = true
        }
        
        if let data = try? JSONEncoder().encode(progressDict) {
            UserDefaults.standard.set(data, forKey: cafeProgressKey)
            print("💾 Saved café progress to local storage (legacy): \(wordsUsedCount) words")
        }
    }
    
    // Deprecated: Old UserDefaults-only methods kept for backwards compatibility
    @available(*, deprecated, message: "Use loadProgressFromSupabase instead")
    private func loadSavedProgress() {
        loadSavedProgressLegacy()
    }
    
    @available(*, deprecated, message: "Use saveWordsProgressToSupabase instead")
    private func saveProgress() {
        saveProgressLegacy()
    }
    
    // MARK: - Welcome Message with AI
    
    private func sendWelcomeMessage() async {
        guard !sessionEnded else {
            print("⚠️ Session ended - skipping welcome message")
            return
        }
        
        // ✅ OPTIMIZATION: Voices load in background, fallback to iOS TTS if not ready
        // No blocking wait - instant tutor response!
        
        let memory = TutorMemoryService.shared.memory
        let userName = memory.studentName ?? UserSession.shared.displayName
        let unusedWordsCount = vocabularyWords.filter { !$0.wasUsed }.count
        let sessionNum = memory.sessionCount + 1
        
        // Get the vocabulary words to practice
        let vocabList = vocabularyWords.prefix(5).map { "\($0.targetText)" }.joined(separator: ", ")
        
        print("☕ Café Session #\(sessionNum) - Generating greeting...")
        
        let systemPrompt = buildSystemPrompt()
        
        // Generate greeting with VARIED AI prompts for natural feel
        let greeting = await generateVariedGreeting(
            sessionNum: sessionNum,
            userName: userName,
            vocabList: vocabList,
            unusedWordsCount: unusedWordsCount,
            systemPrompt: systemPrompt
        )
        
        guard !sessionEnded else {
            print("⚠️ Session ended - skipping welcome speech")
            return
        }
        
        let translation = await translateToBaseLanguage(greeting)
        addTutorMessage(greeting, translation: translation)
        updateSuggestions()
    }
    
    /// Generate varied greeting using different AI prompt styles for natural human feel
    private func generateVariedGreeting(
        sessionNum: Int,
        userName: String,
        vocabList: String,
        unusedWordsCount: Int,
        systemPrompt: String
    ) async -> String {
        
        let memory = TutorMemoryService.shared.memory
        let name = userName.isEmpty ? "" : userName
        
        // FIRST SESSION: Start with a brief lesson, then welcome
        if sessionNum == 1 {
            let layerCode = currentLayerCode ?? "1a"
            let welcomePrompt = """
            This is your FIRST session with a new student\(name.isEmpty ? "" : " named \(name)").
            
            Start with a BRIEF LESSON (2–4 sentences in \(targetLanguageName)) before greeting them:
            - Mention 1–2 common words or phrases for their level (\(layerCode)) and how they're used every day
            - Briefly note how they're pronounced or an easy way to remember them
            - Tie the words into how natives use the language (e.g. greetings, daily situations)
            Keep the lesson short and encouraging — then welcome them to the LayRuna Café, introduce yourself, and end with a simple friendly question to start conversation.
            
            Today's vocabulary focus: \(vocabList)
            
            Speak in \(targetLanguageName). You understand their native language too, but YOU speak \(targetLanguageName) to create an immersive practice environment.
            """
            
            TutorIntelligenceService.shared.markResponseStart()
            return await callAI(userMessage: welcomePrompt, systemPrompt: systemPrompt, isWelcome: true)
        }
        
        // RETURNING SESSIONS: Use varied greeting styles (feels more human)
        var greetingStyles: [String] = [
            // Style 1: Energetic & Direct
            """
            \(name) is back for session #\(sessionNum). 
            
            Greet them with HIGH ENERGY in \(targetLanguageName)! Keep it SHORT (1-2 sentences).
            
            - Start with an upbeat greeting
            - Jump right into asking what they want to practice or talk about
            - NO mention of "you can speak both languages" (they know this by now)
            - NO forced references to past topics
            
            Vocabulary available: \(vocabList)
            
            Be excited and ready to practice!
            """,
            
            // Style 2: Casual & Friendly
            """
            \(name) is returning for session #\(sessionNum).
            
            Greet them CASUALLY in \(targetLanguageName), like a friend. Keep it SHORT (1-2 sentences).
            
            - Simple, warm greeting
            - Ask how they're doing or what's new
            - Natural and relaxed vibe
            - NO explanations about the app or rules
            
            Vocabulary focus: \(vocabList)
            
            Just be chill and welcoming!
            """,
            
            // Style 3: Direct & Focused
            """
            Session #\(sessionNum) with \(name).
            
            Give a DIRECT, focused greeting in \(targetLanguageName). Keep it SHORT (1-2 sentences).
            
            - Quick welcome
            - Suggest starting practice right away
            - Action-oriented
            - NO reminders about how the app works
            
            Words to practice: \(vocabList)
            
            Get straight to practicing!
            """,
            
            // Style 4: Warm & Supportive
            """
            \(name) is back for session #\(sessionNum).
            
            Give a WARM, supportive greeting in \(targetLanguageName). Keep it SHORT (1-2 sentences).
            
            - Welcoming and encouraging tone
            - Acknowledge they're here and ready to learn
            - Supportive vibe
            - NO pressure or forced topics
            
            Vocabulary: \(vocabList)
            
            Be gentle and encouraging!
            """,
            
            // Style 5: Playful & Fun
            """
            \(name) is here for session #\(sessionNum)!
            
            Greet them with PLAYFUL energy in \(targetLanguageName)! Keep it SHORT (1-2 sentences).
            
            - Fun, lighthearted greeting
            - Maybe a casual joke or playful comment
            - Upbeat and positive
            - NO boring reminders
            
            Words available: \(vocabList)
            
            Make it fun!
            """,
            
            // Style 6: Curious & Engaging
            """
            Session #\(sessionNum) with \(name).
            
            Greet them with CURIOSITY in \(targetLanguageName). Keep it SHORT (1-2 sentences).
            
            - Welcome them back
            - Ask an interesting question to spark conversation
            - Genuinely curious about them
            - NO scripted topics from memory
            
            Vocabulary: \(vocabList)
            
            Be naturally curious and engaging!
            """,
            
            // Style 7: Brief lesson then greet (so every session can start with a small lesson)
            """
            Session #\(sessionNum) with \(name).
            
            Start with ONE short tip in \(targetLanguageName) about today's words: pronunciation, how natives say it, or how they're used every day. One sentence only. Then greet them warmly and ask what they want to practice or talk about.
            
            Vocabulary: \(vocabList)
            
            Brief lesson tip + warm greeting!
            """
        ]
        
        // Style 8: Session recap – use when we have last session or interests so they feel remembered
        let lastSummary = memory.lastSessionSummary ?? ""
        let interestsList = memory.interests.isEmpty ? "" : memory.interests.prefix(3).joined(separator: ", ")
        if !lastSummary.isEmpty || !interestsList.isEmpty {
            let recapPrompt = """
            \(name) is back for session #\(sessionNum).
            \(lastSummary.isEmpty ? "" : "Last time: \(lastSummary). ")
            \(interestsList.isEmpty ? "" : "They love talking about: \(interestsList). ")
            
            Greet them in \(targetLanguageName) in 1-2 sentences. Optionally reference something from last time or their interests (e.g. "Did you get to try that recipe?" or "Ready to talk more about travel?") so they feel remembered. Keep it natural and short.
            
            Vocabulary: \(vocabList)
            """
            greetingStyles.append(recapPrompt)
        }
        
        // Pick a random greeting style for variety
        let randomStyle = greetingStyles.randomElement()!
        
        TutorIntelligenceService.shared.markResponseStart()
        return await callAI(userMessage: randomStyle, systemPrompt: systemPrompt, isWelcome: true)
    }
    
    // MARK: - Audio Configuration
    
    // 🔧 FIX: No longer needed with unified audio session
    // internal func configureAudioForPlayback() {
    //     do {
    //         let session = AVAudioSession.sharedInstance()
    //         try session.setCategory(
    //             .playAndRecord,
    //             mode: .spokenAudio,
    //             options: [.defaultToSpeaker, .allowBluetoothA2DP]
    //         )
    //         try session.setActive(true)
    //     } catch {
    //         print("❌ Audio session error: \(error)")
    //     }
    // }
    
    private func startSessionTimer() {
        sessionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                self?.sessionTime += 1
            }
        }
    }
    
    // MARK: - Messages
    
    func addTutorMessage(_ text: String, translation: String? = nil) {
        // Track the topic of this tutor message (FEB 8 FIX)
        if let topic = classifyTopic(text) {
            if topic == currentTopic {
                turnsOnCurrentTopic += 1
                print("🎯 Topic '\(topic)' continues (turn \(turnsOnCurrentTopic))")
            } else {
                // Topic changed
                if let oldTopic = currentTopic {
                    print("🎯 Topic switched: \(oldTopic) → \(topic)")
                } else {
                    print("🎯 Starting new topic: \(topic)")
                }
                currentTopic = topic
                turnsOnCurrentTopic = 1
                topicsDiscussedThisSession.insert(topic)
            }
        }
        
        // Don't add messages after session ends
        guard !sessionEnded else {
            print("⚠️ Session ended - not adding message")
            return
        }
        
        let message = CafeMessage(text: text, isUser: false, translation: translation)
        messages.append(message)
        
        // Add to conversation history for AI context
        conversationHistory.append(ConversationTurn(role: "assistant", content: text))
        
        // NEW: Track questions asked
        if text.contains("?") || text.contains("¿") {
            let normalized = text.lowercased()
                .replacingOccurrences(of: "¿", with: "")
                .replacingOccurrences(of: "?", with: "")
                .trimmingCharacters(in: .whitespaces)
            askedQuestions.insert(normalized)
        }
        
        // Speak with lock to prevent overlap
        activeSpeechTask = Task {
            await speakWithLock(text)
        }
    }
    
    /// Track the topic from user's response (FEB 8 FIX)
    private func trackUserTopic(_ text: String) {
        if let topic = classifyTopic(text) {
            // If user brings up a new topic, we should follow it
            if topic != currentTopic {
                if let oldTopic = currentTopic {
                    print("🎯 User switched topic: \(oldTopic) → \(topic)")
                }
                currentTopic = topic
                turnsOnCurrentTopic = 0 // Reset since user initiated
            }
        }
    }
    
    /// Speak with lock to prevent overlapping audio
    private func speakWithLock(_ text: String) async {
        // Record when speaking started (for stuck detection) - FEB 8 FIX
        let speakingStartTime = Date()
        
        // CRITICAL: Check if session ended before speaking
        guard !sessionEnded else {
            print("⚠️ Session ended - not speaking: '\(text.prefix(30))...'")
            return
        }
        
        // Wait if already speaking
        while isSpeechLocked && !sessionEnded {
            try? await Task.sleep(nanoseconds: 100_000_000)  // 100ms
        }
        
        // Check again after waiting
        guard !sessionEnded else {
            print("⚠️ Session ended while waiting - not speaking")
            return
        }
        
        isSpeechLocked = true
        isTutorSpeaking = true
        self.speakingStartTime = speakingStartTime
        tutorMood = .happy
        
        // CRITICAL: defer block ensures cleanup ALWAYS happens (FEB 8 FIX)
        defer {
            isSpeechLocked = false
            isTutorSpeaking = false
            self.speakingStartTime = nil
            stopSpeakingAnimation()
            tutorMood = .neutral
            print("✅ Speech state cleaned up (defer)")
        }
        
        startSpeakingAnimation()
        
        // Keep voice selection source-of-truth aligned with classroom.
        let personalityId = UserSession.shared.activeTutor.id
        // Use full locale (e.g. es-ES) so voice preview and actual tutor playback resolve the same region/accent.
        let speechLocale = UserSession.shared.targetLanguage.code
        await elevenLabsService.speak(text, language: speechLocale, personalityId: personalityId)
        
        // Cleanup happens automatically in defer block
    }
    
    private func startSpeakingAnimation() {
        speakingAnimationTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                self?.speakingScale = CGFloat.random(in: 0.95...1.05)
            }
        }
    }
    
    private func stopSpeakingAnimation() {
        speakingAnimationTimer?.invalidate()
        speakingAnimationTimer = nil
        speakingScale = 1.0
    }
    
    // MARK: - Sentence Builder (type in base → see translation → speak or send to tutor)
    
    /// Translate current textInput from base language to target language for the sentence builder.
    func translateSentenceToTarget() async {
        let text = textInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            sentenceBuilderError = nil
            sentenceBuilderTranslation = nil
            return
        }
        await MainActor.run {
            isTranslatingSentence = true
            sentenceBuilderError = nil
            sentenceBuilderTranslation = nil
        }
        do {
            let translation = try await LayRunaAIService.shared.translate(
                text: text,
                from: baseLanguageName,
                to: targetLanguageName
            )
            await MainActor.run {
                sentenceBuilderTranslation = translation
                isTranslatingSentence = false
            }
        } catch {
            await MainActor.run {
                sentenceBuilderError = (error as? LayRunaAIError)?.localizedDescription ?? error.localizedDescription
                sentenceBuilderTranslation = nil
                isTranslatingSentence = false
            }
        }
    }
    
    /// Clear the sentence builder translation (e.g. when user edits input).
    func clearSentenceBuilder() {
        sentenceBuilderTranslation = nil
        sentenceBuilderError = nil
    }
    
    /// Send the translated sentence as the user's message (so tutor sees it in target language).
    func sendTranslatedSentence() {
        guard let translated = sentenceBuilderTranslation?.trimmingCharacters(in: .whitespacesAndNewlines), !translated.isEmpty else { return }
        sentenceBuilderTranslation = nil
        sentenceBuilderError = nil
        sendMessage(text: translated)
    }
    
    // MARK: - User Input
    
    /// Send a specific text as the user message (used by sentence builder and normal text send).
    func sendMessage(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        TutorIntelligenceService.shared.markResponseEnd()
        TutorIntelligenceService.shared.recordUserMessage(length: trimmed.count)
        
        let userMessage = CafeMessage(text: trimmed, isUser: true)
        messages.append(userMessage)
        conversationHistory.append(ConversationTurn(role: "user", content: trimmed))
        textInput = ""
        if nextMessageIsSpoken { spokenMessageCount += 1 } else { typedMessageCount += 1 }
        nextMessageIsSpoken = false
        learnerLinesThisSession.append(trimmed)
        brainSuggestions = []
        
        trackUserTopic(trimmed)
        TutorMemoryService.shared.extractMemoryFromMessage(trimmed)
        analyzeUserResponse(trimmed)
        detectVocabularyUsage(in: trimmed)

        if isRepeatLessonRequest(trimmed) {
            activeSpeechTask = Task {
                await sendFocusedLessonRecap()
            }
            return
        }
        
        activeSpeechTask = Task {
            if brainActive, await brainTurn() {
                return
            }
            await generateAIResponse(to: trimmed)
        }
    }

    private func isRepeatLessonRequest(_ text: String) -> Bool {
        let t = text.lowercased()
        let english = t.contains("repeat") && t.contains("lesson")
        let spanish = (t.contains("repetir") || t.contains("repasa") || t.contains("repasar")) &&
            (t.contains("leccion") || t.contains("lección"))
        return english || spanish
    }

    private func sendFocusedLessonRecap() async {
        let layerCode = currentLayerCode ?? detectCurrentLayer()
        let layerName = LayerMethodCurriculum.localizedLayerName(for: layerCode)
        let focusedWords = vocabularyWords.prefix(6).map(\.targetText)
        let joined = focusedWords.joined(separator: ", ")

        let recap = TutorPhrases.forLanguage(targetLanguageCode)
            .recapLine(layerCode: layerCode, layerName: layerName, words: joined)
        let translation = await translateToBaseLanguage(recap)
        addTutorMessage(recap, translation: translation)
    }
    
    func sendTextMessage() {
        let text = textInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sendMessage(text: text)
    }
    
    // MARK: - NEW: Analyze User Response for Learning Patterns
    
    private func analyzeUserResponse(_ text: String) {
        let intelligence = TutorIntelligenceService.shared
        
        // Analyze for common mistakes
        _ = intelligence.analyzeMistake(text)
        
        // Detect engagement level based on response characteristics
        let containsQuestion = text.contains("?") || text.contains("¿")
        // Use average response time as baseline, or 5 seconds as default
        let estimatedResponseTime = intelligence.learningProfile.averageResponseTime > 0
            ? intelligence.learningProfile.averageResponseTime
            : 5.0
        let engagement = intelligence.detectEngagementLevel(
            responseTime: estimatedResponseTime,
            messageLength: text.count,
            containsQuestion: containsQuestion
        )
        intelligence.updateEngagement(engagement)
        
        // NEW: REAL-TIME FLUENCY DETECTION
        // Analyzes sentence complexity, response speed, vocabulary to detect if user is above their level
        intelligence.assessFluencyFromResponse(text: text, responseTime: estimatedResponseTime)
        
        print("🧠 Engagement level: \(engagement.rawValue)")
        print("🧠 Current correction style: \(intelligence.getBestCorrectionStyle().rawValue)")
    }
    
    // MARK: - IMPROVED Vocabulary Detection
    
    /// Map digits back to Spanish number words (iOS speech recognition converts spoken numbers to digits)
    private let numberToSpanish: [String: String] = [
        "0": "cero",
        "1": "uno",
        "2": "dos",
        "3": "tres",
        "4": "cuatro",
        "5": "cinco",
        "6": "seis",
        "7": "siete",
        "8": "ocho",
        "9": "nueve",
        "10": "diez",
        "11": "once",
        "12": "doce",
        "13": "trece",
        "14": "catorce",
        "15": "quince",
        "16": "dieciseis",
        "17": "diecisiete",
        "18": "dieciocho",
        "19": "diecinueve",
        "20": "veinte",
        "21": "veintiuno",
        "30": "treinta",
        "40": "cuarenta",
        "50": "cincuenta",
        "100": "cien"
    ]
    
    /// Map conjugated verb forms back to their infinitive
    /// This allows "tengo" to count for "tener", "quiero" for "querer", etc.
    private let conjugationToInfinitive: [String: String] = [
        // TENER (to have)
        "tengo": "tener",
        "tienes": "tener",
        "tiene": "tener",
        "tenemos": "tener",
        "tienen": "tener",
        
        // QUERER (to want)
        "quiero": "querer",
        "quieres": "querer",
        "quiere": "querer",
        "queremos": "querer",
        "quieren": "querer",
        
        // PODER (can/to be able)
        "puedo": "poder",
        "puedes": "poder",
        "puede": "poder",
        "podemos": "poder",
        "pueden": "poder",
        
        // IR (to go)
        "voy": "ir",
        "vas": "ir",
        "va": "ir",
        "vamos": "ir",
        "van": "ir",
        
        // SER (to be - permanent)
        "soy": "ser",
        "eres": "ser",
        "es": "ser",
        "somos": "ser",
        "son": "ser",
        
        // ESTAR (to be - temporary)
        "estoy": "estar",
        "estas": "estar",
        "esta": "estar",
        "estamos": "estar",
        "estan": "estar",
        
        // HACER (to do/make)
        "hago": "hacer",
        "haces": "hacer",
        "hace": "hacer",
        "hacemos": "hacer",
        "hacen": "hacer",
        
        // GUSTAR (to like) - special construction
        "gusta": "gustar",
        "gustan": "gustar",
        "gusto": "gustar",
        
        // HABLAR (to speak)
        "hablo": "hablar",
        "hablas": "hablar",
        "habla": "hablar",
        "hablamos": "hablar",
        "hablan": "hablar",
        
        // COMER (to eat)
        "como": "comer",
        "comes": "comer",
        "come": "comer",
        "comemos": "comer",
        "comen": "comer",
        
        // BEBER (to drink)
        "bebo": "beber",
        "bebes": "beber",
        "bebe": "beber",
        "bebemos": "beber",
        "beben": "beber",
        
        // VIVIR (to live)
        "vivo": "vivir",
        "vives": "vivir",
        "vive": "vivir",
        "vivimos": "vivir",
        "viven": "vivir",
        
        // SABER (to know facts)
        "se": "saber",
        "sabes": "saber",
        "sabe": "saber",
        "sabemos": "saber",
        "saben": "saber",
        
        // CONOCER (to know people/places)
        "conozco": "conocer",
        "conoces": "conocer",
        "conoce": "conocer",
        "conocemos": "conocer",
        "conocen": "conocer",
        
        // NECESITAR (to need)
        "necesito": "necesitar",
        "necesitas": "necesitar",
        "necesita": "necesitar",
        "necesitamos": "necesitar",
        "necesitan": "necesitar",
        
        // LLAMAR (to call)
        "llamo": "llamar",
        "llamas": "llamar",
        "llama": "llamar",
        "llamamos": "llamar",
        "llaman": "llamar",
        
        // TRABAJAR (to work)
        "trabajo": "trabajar",
        "trabajas": "trabajar",
        "trabaja": "trabajar",
        "trabajamos": "trabajar",
        "trabajan": "trabajar",
        
        // PAGAR (to pay)
        "pago": "pagar",
        "pagas": "pagar",
        "paga": "pagar",
        "pagamos": "pagar",
        "pagan": "pagar",
        
        // PONER (to put / place)
        "pongo": "poner",
        "pones": "poner",
        "pone": "poner",
        "ponemos": "poner",
        "ponen": "poner",
        "pon": "poner",
        "poned": "poner",
        
        // DECIR (to say / tell)
        "digo": "decir",
        "dices": "decir",
        "dice": "decir",
        "decimos": "decir",
        "dicen": "decir",
        
        // VENIR (to come)
        "vengo": "venir",
        "vienes": "venir",
        "viene": "venir",
        "venimos": "venir",
        "vienen": "venir",
        
        // SALIR (to leave / go out)
        "salgo": "salir",
        "sales": "salir",
        "sale": "salir",
        "salimos": "salir",
        "salen": "salir",
        
        // PEDIR (to ask for / order)
        "pido": "pedir",
        "pides": "pedir",
        "pide": "pedir",
        "pedimos": "pedir",
        "piden": "pedir",
        
        // VOLVER (to return)
        "vuelvo": "volver",
        "vuelves": "volver",
        "vuelve": "volver",
        "volvemos": "volver",
        "vuelven": "volver",
        
        // SEGUIR (to follow / keep on)
        "sigo": "seguir",
        "sigues": "seguir",
        "sigue": "seguir",
        "seguimos": "seguir",
        "siguen": "seguir",
        
        // TRAER (to bring)
        "traigo": "traer",
        "traes": "traer",
        "trae": "traer",
        "traemos": "traer",
        "traen": "traer",
        "traeme": "traer",  // imperative: "bring me"
        
        // DAR (to give)
        "doy": "dar",
        "das": "dar",
        "da": "dar",
        "damos": "dar",
        "dan": "dar",
        "dame": "dar",  // imperative: "give me"
        
        // VER (to see)
        "veo": "ver",
        "ves": "ver",
        "ve": "ver",
        "vemos": "ver",
        "ven": "ver",
    ]
    
    /// Also map infinitive to conjugated forms (reverse lookup)
    /// This helps when vocabulary word is "tengo" and user says "tener"
    private let infinitiveToConjugations: [String: [String]] = [
        "tener": ["tengo", "tienes", "tiene", "tenemos", "tienen"],
        "querer": ["quiero", "quieres", "quiere", "queremos", "quieren"],
        "poder": ["puedo", "puedes", "puede", "podemos", "pueden"],
        "ir": ["voy", "vas", "va", "vamos", "van"],
        "ser": ["soy", "eres", "es", "somos", "son"],
        "estar": ["estoy", "estas", "esta", "estamos", "estan"],
        "hacer": ["hago", "haces", "hace", "hacemos", "hacen"],
        "gustar": ["gusta", "gustan", "gusto"],
        "hablar": ["hablo", "hablas", "habla", "hablamos", "hablan"],
        "comer": ["como", "comes", "come", "comemos", "comen"],
        "beber": ["bebo", "bebes", "bebe", "bebemos", "beben"],
        "vivir": ["vivo", "vives", "vive", "vivimos", "viven"],
        "saber": ["se", "sabes", "sabe", "sabemos", "saben"],
        "conocer": ["conozco", "conoces", "conoce", "conocemos", "conocen"],
        "necesitar": ["necesito", "necesitas", "necesita", "necesitamos", "necesitan"],
        "llamar": ["llamo", "llamas", "llama", "llamamos", "llaman"],
        "trabajar": ["trabajo", "trabajas", "trabaja", "trabajamos", "trabajan"],
        "pagar": ["pago", "pagas", "paga", "pagamos", "pagan"],
        "traer": ["traigo", "traes", "trae", "traemos", "traen", "traeme"],
        "dar": ["doy", "das", "da", "damos", "dan", "dame"],
        "ver": ["veo", "ves", "ve", "vemos", "ven"],
        "poner": ["pongo", "pones", "pone", "ponemos", "ponen", "pon", "poned"],
        "decir": ["digo", "dices", "dice", "decimos", "dicen"],
        "venir": ["vengo", "vienes", "viene", "venimos", "vienen"],
        "salir": ["salgo", "sales", "sale", "salimos", "salen"],
        "pedir": ["pido", "pides", "pide", "pedimos", "piden"],
        "volver": ["vuelvo", "vuelves", "vuelve", "volvemos", "vuelven"],
        "seguir": ["sigo", "sigues", "sigue", "seguimos", "siguen"],
    ]
    
    /// Normalize Spanish text by removing accents for matching
    /// This helps when speech recognition outputs differ from vocabulary spelling
    internal func normalizeSpanish(_ text: String) -> String {
        var result = text.lowercased()
            .replacingOccurrences(of: "¿", with: "")
            .replacingOccurrences(of: "?", with: "")
            .replacingOccurrences(of: "¡", with: "")
            .replacingOccurrences(of: "!", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "...", with: "")
        
        // Normalize accented characters
        let accentMap: [Character: Character] = [
            "á": "a", "à": "a", "ä": "a",
            "é": "e", "è": "e", "ë": "e",
            "í": "i", "ì": "i", "ï": "i",
            "ó": "o", "ò": "o", "ö": "o",
            "ú": "u", "ù": "u", "ü": "u",
            // Keep ñ as is - it's a distinct letter in Spanish
        ]
        
        result = String(result.map { accentMap[$0] ?? $0 })
        
        return result
    }
    
    /// Aggressive normalization for de-duplication
    /// Catches typos, accent variations, and minor differences
    private func normalizeForDeduplication(_ text: String) -> String {
        var result = text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "¿", with: "")
            .replacingOccurrences(of: "?", with: "")
            .replacingOccurrences(of: "¡", with: "")
            .replacingOccurrences(of: "!", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "  ", with: " ")  // Double spaces
        
        // Normalize accented characters
        let accentMap: [Character: Character] = [
            "á": "a", "à": "a", "ä": "a",
            "é": "e", "è": "e", "ë": "e",
            "í": "i", "ì": "i", "ï": "i",
            "ó": "o", "ò": "o", "ö": "o",
            "ú": "u", "ù": "u", "ü": "u",
            "ñ": "n",  // For dedup, treat ñ as n to catch typos
        ]
        
        result = String(result.map { accentMap[$0] ?? $0 })
        
        return result
    }
    
    /// Check if two strings are similar enough to be considered duplicates (for typos like "concerte" vs "conocerte")
    private func areSimilarEnough(_ str1: String, _ str2: String) -> Bool {
        let norm1 = normalizeForDeduplication(str1)
        let norm2 = normalizeForDeduplication(str2)
        
        // Exact match after normalization
        if norm1 == norm2 { return true }
        
        // If one contains the other (handles missing words)
        if norm1.contains(norm2) || norm2.contains(norm1) { return true }
        
        // Calculate similarity - if strings differ by just a few characters, consider them duplicates
        let distance = levenshteinDistance(norm1, norm2)
        let maxLength = max(norm1.count, norm2.count)
        
        // If less than 15% different, consider them duplicates
        // This catches "concerte" vs "conocerte" (1 char difference in ~10 char string)
        if maxLength > 0 {
            let similarity = 1.0 - (Double(distance) / Double(maxLength))
            return similarity >= 0.85
        }
        
        return false
    }
    
    /// Simple Levenshtein distance calculation
    private func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
        let a = Array(s1)
        let b = Array(s2)
        
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        
        var matrix = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        
        for i in 0...a.count { matrix[i][0] = i }
        for j in 0...b.count { matrix[0][j] = j }
        
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i-1] == b[j-1] ? 0 : 1
                matrix[i][j] = min(
                    matrix[i-1][j] + 1,      // deletion
                    matrix[i][j-1] + 1,      // insertion
                    matrix[i-1][j-1] + cost  // substitution
                )
            }
        }
        
        return matrix[a.count][b.count]
    }
    
    /// If a vocabulary variant is a Spanish infinitive, also accept all common conjugations as matches.
    private func expandVariantsWithSpanishConjugations(_ variants: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for v in variants {
            let k = v.lowercased().trimmingCharacters(in: .whitespaces)
            guard !k.isEmpty else { continue }
            if seen.insert(k).inserted { result.append(k) }
            for generated in generateRegularSpanishVerbForms(fromInfinitive: k) {
                let g = generated.lowercased()
                if seen.insert(g).inserted { result.append(g) }
            }
            if let conjugations = infinitiveToConjugations[k] {
                for c in conjugations {
                    let ck = c.lowercased()
                    if seen.insert(ck).inserted { result.append(c) }
                }
            }
        }
        return result
    }

    /// Generates common regular Spanish forms for infinitives to improve matching:
    /// - Present indicative (yo/tu/el/nosotros/ellos)
    /// - Present subjunctive (yo/tu/el/nosotros/ellos)
    private func generateRegularSpanishVerbForms(fromInfinitive infinitive: String) -> [String] {
        let v = infinitive.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard v.count > 2 else { return [] }

        let ending: String
        if v.hasSuffix("ar") { ending = "ar" }
        else if v.hasSuffix("er") { ending = "er" }
        else if v.hasSuffix("ir") { ending = "ir" }
        else { return [] }

        let stem = String(v.dropLast(2))
        guard stem.count >= 2 else { return [] }

        switch ending {
        case "ar":
            return [
                stem + "o", stem + "as", stem + "a", stem + "amos", stem + "an", // indicative
                stem + "e", stem + "es", stem + "e", stem + "emos", stem + "en"  // subjunctive
            ]
        case "er":
            return [
                stem + "o", stem + "es", stem + "e", stem + "emos", stem + "en", // indicative
                stem + "a", stem + "as", stem + "a", stem + "amos", stem + "an"  // subjunctive
            ]
        default: // "ir"
            return [
                stem + "o", stem + "es", stem + "e", stem + "imos", stem + "en", // indicative
                stem + "a", stem + "as", stem + "a", stem + "amos", stem + "an"  // subjunctive
            ]
        }
    }

    /// Add simple morphology variants so singular/plural forms are recognized.
    private func expandSpanishWordForms(_ token: String) -> Set<String> {
        let normalized = normalizeSpanish(token).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        var forms: Set<String> = [normalized]

        // Very short tokens create false positives when stemmed.
        guard normalized.count >= 4 else { return forms }

        // Plural -> singular
        if normalized.hasSuffix("es") {
            let stem = String(normalized.dropLast(2))
            if stem.count >= 3 { forms.insert(stem) }

            // lápices -> lapiz style normalization
            if normalized.hasSuffix("ces"), stem.count >= 2 {
                forms.insert(String(stem.dropLast()) + "z")
            }
        }

        if normalized.hasSuffix("s") {
            let stem = String(normalized.dropLast())
            if stem.count >= 3 { forms.insert(stem) }
        }

        return forms
    }

    /// Expand a phrase by adding morphology variants to each token.
    private func expandSpanishPhraseForms(_ phrase: String) -> [String] {
        let normalized = normalizeSpanish(phrase).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        let tokens = normalized.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return [] }

        var tokenVariants: [[String]] = []
        for token in tokens {
            var variants = Array(expandSpanishWordForms(token))
            if let infinitive = conjugationToInfinitive[token] {
                variants.append(infinitive)
            }
            if variants.isEmpty { variants = [token] }
            tokenVariants.append(Array(Set(variants)))
        }

        var results: Set<String> = [normalized]
        func build(_ index: Int, _ current: [String]) {
            if index == tokenVariants.count {
                results.insert(current.joined(separator: " "))
                return
            }
            for choice in tokenVariants[index] {
                build(index + 1, current + [choice])
            }
        }
        build(0, [])
        return Array(results)
    }
    
    /// Convert any digit strings in the text to Spanish words
    private func convertNumbersToSpanish(_ words: Set<String>) -> Set<String> {
        var result = words
        for word in words {
            if let spanishWord = numberToSpanish[word] {
                result.insert(spanishWord)
                print("🔢 Converted '\(word)' → '\(spanishWord)'")
            }
        }
        return result
    }
    
    private func detectVocabularyUsage(in text: String) {
        let normalizedText = normalizeSpanish(text)
        var userWords = Set(normalizedText.components(separatedBy: .whitespaces).filter { !$0.isEmpty })
        
        // Convert any numbers to Spanish words (iOS converts "diez" → "10")
        userWords = convertNumbersToSpanish(userWords)
        
        // CONJUGATION + MORPHOLOGY EXPANSION: add infinitives + singular/plural forms.
        var expandedUserWords = userWords
        for word in userWords {
            if let infinitive = conjugationToInfinitive[word] {
                expandedUserWords.insert(infinitive)
                print("🔄 Conjugation detected: '\(word)' → adding infinitive '\(infinitive)'")
            }
            for form in expandSpanishWordForms(word) {
                expandedUserWords.insert(form)
            }
        }
        userWords = expandedUserWords
        
        print("🔍 ========== SMART VOCABULARY DETECTION ==========")
        print("🔍 Original text: \(text)")
        print("🔍 Normalized user words: \(userWords)")
        print("🔍 Total vocabulary to check: \(vocabularyWords.filter { !$0.wasUsed }.count) unused words")
        
        var wordsDetectedThisTurn: [String] = []
        
        for i in 0..<vocabularyWords.count {
            guard !vocabularyWords[i].wasUsed else { continue }
            
            // NEW: Use smart variant matching + Spanish conjugations when the card lists an infinitive (tener, poner, …)
            let acceptableVariants = Array(
                Set(
                    expandVariantsWithSpanishConjugations(vocabularyWords[i].allAcceptableVariants)
                        .flatMap { expandSpanishPhraseForms($0) }
                )
            )
            
            print("🔍 Checking '\(vocabularyWords[i].targetText)' → variants: \(acceptableVariants)")
            
            // Check if user said ANY acceptable variant
            for variant in acceptableVariants {
                let normalizedVariant = variant.lowercased().trimmingCharacters(in: .whitespaces)
                let variantWords = normalizedVariant.split(separator: " ")
                
                var matched = false
                
                // PHRASE DETECTION: Multi-word phrases like "buenos días" or "nice to meet you"
                if variantWords.count > 1 {
                    // CRITICAL FIX: Normalize BOTH sides for accent-insensitive matching
                    let normalizedVariantForMatch = normalizeSpanish(normalizedVariant)
                    let normalizedTextForMatch = normalizeSpanish(text)
                    
                    // Check if phrase appears in normalized text
                    if normalizedTextForMatch.contains(normalizedVariantForMatch) {
                        matched = true
                        print("✅ Phrase detected: '\(vocabularyWords[i].targetText)' matched '\(variant)' in text")
                    }
                    // ALSO check if all words from phrase appear (even if not consecutive)
                    else {
                        let allWordsPresent = variantWords.allSatisfy { word in
                            let normalizedWord = normalizeSpanish(String(word))
                            return userWords.contains(normalizedWord) ||
                                   userWords.contains(where: { isFuzzyMatch($0, normalizedWord) })
                        }
                        
                        if allWordsPresent {
                            matched = true
                            print("✅ Phrase detected (all words present): '\(vocabularyWords[i].targetText)' - found all words from '\(variant)'")
                        }
                    }
                }
                // SINGLE WORD: Check in word set
                else {
                    // Exact match
                    if userWords.contains(normalizedVariant) {
                        matched = true
                        print("✅ Word detected (exact): '\(vocabularyWords[i].targetText)' matched '\(variant)'")
                    }
                    // Fuzzy match for slight variations
                    else if userWords.contains(where: { isFuzzyMatch($0, normalizedVariant) }) {
                        matched = true
                        print("✅ Word detected (fuzzy): '\(vocabularyWords[i].targetText)' matched near '\(variant)'")
                    }
                }
                
                if matched {
                    vocabularyWords[i].wasUsed = true
                    wordsUsedThisSession.insert(vocabularyWords[i].targetText)
                    wordsDetectedThisTurn.append(vocabularyWords[i].targetText)
                    trackSuccessfulElicitation(for: vocabularyWords[i].targetText)
                    
                    // UPDATED: Save to Supabase immediately
                    saveWordProgressToSupabase(vocabularyWords[i])
                    
                    break
                }
            }
        }
        
        if !wordsDetectedThisTurn.isEmpty {
            print("🎉 Words detected this turn: \(wordsDetectedThisTurn.joined(separator: ", "))")
            // Re-evaluate per-layer 90% gate immediately when new words are detected.
            checkPerLayerCompletion()
        } else {
            print("ℹ️ No new vocabulary detected in this turn")
        }
    }
    
    // MARK: - NEW: Track Successful Elicitation Strategy
    
    private func trackSuccessfulElicitation(for word: String) {
        // Find the strategy that was used for this word
        if let strategy = currentElicitationStrategies.first(where: { $0.targetWord.targetText.lowercased() == word.lowercased() }) {
            TutorIntelligenceService.shared.recordSuccessfulStrategy(strategy.approach.rawValue)
            print("🎯 Strategy '\(strategy.approach.rawValue)' worked for '\(word)'")
            
            // Remove from current strategies since word is now used
            currentElicitationStrategies.removeAll { $0.targetWord.targetText.lowercased() == word.lowercased() }
        }
    }
    
    // MARK: - Per-Layer Completion Tracking
    
    /// Track which layers have already been marked complete this session
    
    /// Check completion for EACH LAYER individually.
    /// Completion threshold is based on expected curriculum size for that layer (not merely currently loaded words).
    private func checkPerLayerCompletion() {
        // Get unique layers from vocabulary
        let uniqueLayers = Set(vocabularyWords.compactMap { $0.layerCode.isEmpty ? nil : $0.layerCode })
        
        print("🔍 Checking per-layer completion for \(uniqueLayers.count) layers...")
        
        for layerCode in uniqueLayers {
            // Skip if already marked complete this session
            guard !layersMarkedCompleteThisSession.contains(layerCode) else { continue }
            
            // Skip if already completed in previous sessions
            let alreadyComplete = UserDefaults.standard.bool(forKey: "cafe_completed_\(layerCode)") ||
                                  UserDefaults.standard.bool(forKey: "cafe_completed_\(layerCode.lowercased())")
            if alreadyComplete { continue }
            
            // Count words for this layer: use THIS SESSION only (not wasUsed from previous sessions)
            let layerWords = vocabularyWords.filter { $0.layerCode == layerCode }
            let usedThisSession = layerWords.filter { wordsUsedThisSession.contains($0.targetText) }
            let total = layerWords.count
            let used = usedThisSession.count
            
            let expected = max(total, expectedWordCount(for: layerCode))
            guard expected > 0 else { continue }
            let required = Int(ceil(Double(expected) * 0.9))
            let progress = Double(used) / Double(expected)
            
            print("📊 Layer \(layerCode): used=\(used), expected=\(expected), required=\(required) (\(Int(progress * 100))%)")
            
            // Require at least 90% of expected words in THIS SESSION before clearing layer —
            // and, with the tutor brain, every scenario stage complete (CONTRACT café completion).
            if used >= required && brainStagesSatisfied {
                print("🎓 LAYER \(layerCode) COMPLETE this session! (\(Int(progress * 100))%)")
                
                // Mark this layer as complete
                layersMarkedCompleteThisSession.insert(layerCode)
                CafeLockHelper.markCafeCompleted(for: layerCode)
                
                // Save to cloud (use layer words that are now used for reporting)
                let usedWordsForCloud = layerWords.filter { $0.wasUsed }
                Task {
                    await ProgressService.shared.completeCafeSession(
                        layerCode: layerCode,
                        wordsUsed: usedWordsForCloud.map { $0.targetText },
                        successRate: progress
                    )
                }
                
                // Announce the achievement (but don't stop the conversation)
                let announcement = TutorPhrases.forLanguage(targetLanguageCode).completeLine(layerCode: layerCode)
                addTutorMessage(announcement, translation: TutorPhrases.forLanguage(baseLanguageCode).completeLine(layerCode: layerCode))
            }
        }
        
        // Also check for overall completion (all layers at 90%+)
        checkOverallCompletion()
    }
    
    /// Check if ALL layers have been completed (triggers final celebration)
    private func checkOverallCompletion() {
        guard !hasCelebrated else { return }
        
        // Check if overall vocabulary is at 90%+ (and all scenario stages, when the brain drives the Café)
        if isCafeSessionComplete {
            hasCelebrated = true
            activeSpeechTask = Task {
                await celebrateCompletion()
            }
        }
    }

    /// Fuzzy match for slight misspellings (Levenshtein distance ≤ 1)
    private func isFuzzyMatch(_ word1: String, _ word2: String) -> Bool {
        if word1 == word2 { return true }
        if abs(word1.count - word2.count) > 1 { return false }
        
        // Simple check: one character difference
        var differences = 0
        let chars1 = Array(word1)
        let chars2 = Array(word2)
        
        if chars1.count == chars2.count {
            for i in 0..<chars1.count {
                if chars1[i] != chars2[i] { differences += 1 }
                if differences > 1 { return false }
            }
            return differences <= 1
        }
        
        return false
    }
    
    private func celebrateCompletion() async {
        guard !sessionEnded && !hasCelebrated else { return }
        hasCelebrated = true  // Set immediately to prevent race conditions
        
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        
        guard !sessionEnded else { return }
        
        let celebration = TutorPhrases.forLanguage(targetLanguageCode).celebrationLine
        addTutorMessage(celebration, translation: TutorPhrases.forLanguage(baseLanguageCode).celebrationLine)
        
        // CRITICAL: Mark café as completed for ALL layers that contributed vocabulary
        // This fixes the bug where only one layer was marked complete
        if !layersWithVocabulary.isEmpty {
            print("🎓 Marking café complete for ALL \(layersWithVocabulary.count) layers: \(layersWithVocabulary.joined(separator: ", "))")
            
            for layerCode in layersWithVocabulary {
                CafeLockHelper.markCafeCompleted(for: layerCode)
                print("🎓 ✓ Café completed for \(layerCode)")
            }
            
            // Save to cloud for the current/primary layer
            if let primaryLayer = currentLayerCode ?? layersWithVocabulary.first {
                await ProgressService.shared.completeCafeSession(
                    layerCode: primaryLayer,
                    wordsUsed: vocabularyWords.filter { $0.wasUsed }.map { $0.targetText },
                    successRate: vocabularyProgress
                )
            }
        } else if let layerCode = currentLayerCode {
            // Fallback: just mark current layer
            CafeLockHelper.markCafeCompleted(for: layerCode)
            print("🎓 Café completed for \(layerCode) - next layer should now be unlocked!")
            
            await ProgressService.shared.completeCafeSession(
                layerCode: layerCode,
                wordsUsed: vocabularyWords.filter { $0.wasUsed }.map { $0.targetText },
                successRate: vocabularyProgress
            )
        } else {
            // Last resort: mark first completed layer's café as done
            if let firstLayer = CafeLockHelper.firstCompletedLayer {
                CafeLockHelper.markCafeCompleted(for: firstLayer.code)
                print("🎓 Café completed for \(firstLayer.code) - next layer should now be unlocked!")
            }
        }
        
        // Print unlock status for debugging
        CafeLockHelper.printUnlockStatus()
    }
    
    // MARK: - AI Response Generation
    
    private func generateAIResponse(to userText: String) async {
        guard !sessionEnded else { return }
        
        isTyping = true
        tutorMood = .thinking
        
        let systemPrompt = buildSystemPrompt()
        let response = await callAI(userMessage: userText, systemPrompt: systemPrompt)
        
        guard !sessionEnded else {
            isTyping = false
            return
        }
        
        isTyping = false
        
        let translation = await translateToBaseLanguage(response)
        
        guard !sessionEnded else { return }
        
        addTutorMessage(response, translation: translation)
        updateSuggestions()
        
        // NEW: Mark response start for next engagement calculation
        TutorIntelligenceService.shared.markResponseStart()
    }
    
    // MARK: - AI API Call (via shared gateway)
    
    private func callAI(userMessage: String, systemPrompt: String, isWelcome: Bool = false) async -> String {
        var turns: [LayRunaAIService.ChatTurn] = []
        if !isWelcome {
            turns = conversationHistory.suffix(10).map {
                LayRunaAIService.ChatTurn(role: $0.role, content: $0.content)
            }
        }
        turns.append(LayRunaAIService.ChatTurn(role: "user", content: userMessage))
        
        do {
            print("🤖 Calling OpenAI via gateway...")
            let response = try await LayRunaAIService.shared.chat(
                systemPrompt: systemPrompt,
                turns: turns,
                maxTokens: 150,
                temperature: 0.8
            )
            print("✅ AI responded: '\(response.prefix(60))...'")
            return response
        } catch {
            print("⚠️ AI call failed - using fallback: \(error)")
            return getFallbackResponse(to: userMessage)
        }
    }
    
    private func getFallbackResponse(to userText: String) -> String {
        // Simple replies used only when the AI is unavailable, in the target
        // language (TutorPhrases).
        let userLower = userText.lowercased()
        
        // Basic Spanish fallbacks (most common target language)
        // These only trigger when the AI API is unavailable
        if userLower.contains("hola") || userLower.contains("hello") || userLower.contains("hi") {
            return "\(TutorPhrases.forLanguage(targetLanguageCode).hello) 👋"
        }
        if userLower.contains("bien") || userLower.contains("good") || userLower.contains("fine") {
            return "\(TutorPhrases.forLanguage(targetLanguageCode).praise[0]) 😊"
        }
        if userLower.contains("help") || userLower.contains("ayuda") {
            return "👍"
        }
        
        // Generic acknowledgment when we can't generate a real response
        return "..."
    }
    
    // MARK: - Translation
    
    /// Translate a tutor message to user's base language
    func translateMessage(at index: Int) async {
        guard index < messages.count else { return }
        guard messages[index].translation == nil else { return }
        
        let messageText = messages[index].text
        
        if let translation = await translateToBaseLanguage(messageText) {
            messages[index].translation = translation
        }
    }
    
    /// Toggle translation visibility
    func toggleMessageTranslation(at index: Int) {
        guard index < messages.count else { return }
        // For now, just clearing translation removes it
        // Could add a "showTranslation" flag to CafeMessage if you want toggle behavior
    }
    
    private func translateToBaseLanguage(_ targetText: String) async -> String? {
        // Use the shared AI gateway for translation
        do {
            let translation = try await LayRunaAIService.shared.translate(
                text: targetText,
                from: targetLanguageName,
                to: baseLanguageName
            )
            print("🌐 Translated: \(targetText.prefix(30))... → \(translation.prefix(30))...")
            return translation
        } catch let error as LayRunaAIError {
            print("⚠️ Translation error (AI service): \(error.localizedDescription)")
            return nil
        } catch {
            print("❌ Translation error: \(error)")
            return nil
        }
    }
    
    // MARK: - Voice Recording
    
    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }
    
    func startRecording() {
        // Check if tutor is actually speaking or just stuck (FEB 8 FIX)
        if isTutorSpeaking {
            // If speaking started more than 10 seconds ago, it's stuck - reset it
            if let startTime = speakingStartTime, Date().timeIntervalSince(startTime) > maxSpeakingDuration {
                print("⚠️ Tutor speaking state was stuck (>\(Int(maxSpeakingDuration))s) - forcing reset")
                isTutorSpeaking = false
                isSpeechLocked = false
                speakingStartTime = nil
            } else {
                // Actually speaking right now
                print("⚠️ Cannot record while tutor is speaking")
                return
            }
        }
        
        do {
            try whisperService.startRecording()
            isRecording = true
            tutorMood = .listening
            liveTranscription = ""
            print("🎤 Whisper: Recording started for \(targetLanguageName)")
        } catch {
            print("❌ Failed to start Whisper recording: \(error)")
            recoveryMessage = "cafe.error.recording_failed".localized
            recoveryRetryAction = { [weak self] in self?.startRecording() }
            recoveryAllowsRetry = true
        }
    }
    
    func stopRecording() {
        whisperService.stopRecording()
        isRecording = false
        tutorMood = .neutral
        audioLevel = 0
        
        print("🎤 Whisper: Recording stopped, transcribing...")
        
        // Transcribe with Whisper API
        Task {
            await transcribeWithWhisperAndProcess()
        }
    }
    
    // MARK: - Whisper Transcription with AI Verification
    
    private func transcribeWithWhisperAndProcess() async {
        do {
            // Get language code (remove country suffix)
            let langCode = String(targetLanguageCode.prefix(2)) // "en-US" -> "en"
            
            // Build vocabulary hints for better accuracy
            let vocabHints = vocabularyWords
                .filter { !$0.wasUsed }
                .flatMap { $0.allAcceptableVariants }
                .joined(separator: ", ")
            
            if !vocabHints.isEmpty {
                print("🌐 Whisper: Vocabulary hints - \(vocabHints.prefix(100))...")
            }
            
            // Transcribe audio with Whisper
            let transcribedText = try await whisperService.transcribe(language: langCode, expectedWord: vocabHints)
            
            await MainActor.run {
                if !transcribedText.isEmpty {
                    textInput = transcribedText
                    liveTranscription = transcribedText
                    nextMessageIsSpoken = true
                    sendTextMessage()
                }
            }
        } catch {
            await MainActor.run {
                print("❌ Whisper transcription failed: \(error)")
                recoveryMessage = "cafe.error.transcription_failed".localized
                recoveryRetryAction = nil
                recoveryAllowsRetry = false
            }
        }
        
        // Audio session handled by ElevenLabsService
    }
    
    // Remove old calculateAudioLevel method - Whisper handles audio levels internally
    
    // MARK: - Suggestions
    
    private func updateSuggestions() {
        let unusedWords = vocabularyWords.filter { !$0.wasUsed }
        
        if unusedWords.isEmpty {
            let phrases = TutorPhrases.forLanguage(targetLanguageCode)
            suggestionHintWords = [:]
            suggestions = [phrases.praise[0], phrases.continueLine, phrases.goodbye]
        } else {
            var hints: [String: VocabularyWord] = [:]
            suggestions = Array(unusedWords.prefix(3).map { word in
                let label = "cafe.suggestion_try".localized(with: ["word": word.english])
                hints[label] = word
                return label
            })
            suggestionHintWords = hints
        }
    }

    /// Suggestion chip label → the word it hints at ("Try: …" chips).
    private var suggestionHintWords: [String: VocabularyWord] = [:]
    
    func useSuggestion(_ suggestion: String) {
        if let word = suggestionHintWords[suggestion] {
            let helpMessage = CafeMessage(
                text: "cafe.in_language_hint".localized(with: ["lang": targetLanguageName, "word": word.targetText]),
                isUser: false
            )
            messages.append(helpMessage)
        } else {
            textInput = suggestion
            sendTextMessage()
        }
    }
    
    // MARK: - Speech Permission
    
    private func requestSpeechPermission() {
        // Request microphone permission for Whisper recording (iOS 17+ compatible)
        Task {
            let granted = await AVAudioApplication.requestRecordPermission()
            await MainActor.run {
                if granted {
                    print("✅ Microphone access authorized for Whisper")
                } else {
                    print("⚠️ Microphone access denied - Whisper recording won't work")
                }
            }
        }
    }
    
    // MARK: - Recovery UX
    
    func dismissRecovery() {
        recoveryMessage = nil
        recoveryAllowsRetry = false
        recoveryRetryAction = nil
    }

    func performRecoveryRetry() {
        recoveryRetryAction?()
        recoveryMessage = nil
        recoveryAllowsRetry = false
        recoveryRetryAction = nil
    }

    // MARK: - Cleanup
    
    func endSession() {
        print("🔴 endSession() called")
        
        markSessionEnded()
        
        activeSpeechTask?.cancel()
        activeSpeechTask = nil
        
        elevenLabsService.stop()
        whisperService.stopRecording()
        
        sessionTimer?.invalidate()
        sessionTimer = nil
        speakingAnimationTimer?.invalidate()
        speakingAnimationTimer = nil
        
        isTutorSpeaking = false
        isRecording = false
        
        // Save only words that were actually used this session or previously (do not mark all as used)
        let usedWords = vocabularyWords.filter { $0.wasUsed }
        saveWordsProgressToSupabase(usedWords)
        
        // Persist session summary, mood, and next-time hint for tutor continuity (Supabase-backed)
        let used = wordsUsedThisSessionCount
        let total = totalWordsCount
        let progress = vocabularyProgress
        let topics = Array(topicsDiscussedThisSession)
        let summaryText = total > 0
            ? "Practiced \(used) of \(total) words. \(topics.isEmpty ? "General conversation." : "Topics: \(topics.prefix(5).joined(separator: ", ")).")"
            : "Short conversation."
        let mood: String
        if progress >= 0.9 { mood = "ended_well" }
        else if progress >= 0.5 { mood = "good_progress" }
        else if used == 0 { mood = "short_session" }
        else { mood = "steady_progress" }
        let hint: String
        if progress < 0.5 && total > 0 {
            hint = "Try to use more of the priority words next time."
        } else if let first = topics.first {
            hint = "Next time we can build on: \(first)."
        } else {
            hint = "Keep practicing conversation."
        }
        brainSendProfileUpdate()
        TutorMemoryService.shared.incrementSessionCount()
        TutorMemoryService.shared.setSessionSummary(summaryText)
        TutorMemoryService.shared.setLastSessionMood(mood)
        TutorMemoryService.shared.setNextTimeHint(hint)
        
        print("✅ Session ended cleanly")
    }
    
    deinit {
        sessionTimer?.invalidate()
        speakingAnimationTimer?.invalidate()
    }
}

// MARK: - Tutor brain role-play (ai-tutor `cafe_turn`, `scenario`, `profile_update`)

extension LayRunaCafeViewModel {

    /// Opening line from the brain; falls back to the existing AI greeting.
    func startBrainOrWelcome() async {
        if await brainOpening() { return }
        await sendWelcomeMessage()
    }

    /// "Stage 2 of 4"
    var brainStageProgressText: String {
        guard brainActive, brainStageCount > 0 else { return "" }
        return "brain.cafe.stage_progress".localized(with: [
            "current": "\(min(brainStageIndex + 1, brainStageCount))",
            "total": "\(brainStageCount)"
        ])
    }

    func useBrainSuggestion(_ suggestion: String) {
        let text = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isTutorSpeaking else { return }
        sendMessage(text: text)
    }

    private func brainSharedFields() -> BrainShared? {
        guard let code = currentLayerCode, !brainCards.isEmpty else { return nil }
        return TutorBrainService.shared.sharedFields(layerCode: code, cards: brainCards)
    }

    private func brainOpening() async -> Bool {
        guard !sessionEnded, let shared = brainSharedFields() else { return false }
        isTyping = true
        tutorMood = .thinking
        async let scenarioResult = try? TutorBrainService.shared.scenario(layerCode: shared.layerCode)
        do {
            let turn = try await TutorBrainService.shared.cafeTurn(shared, stageIndex: 0, messages: [], usedWords: [])
            let scenario = await scenarioResult
            isTyping = false
            guard !sessionEnded else { return true }
            brainActive = true
            brainStageIndex = 0
            if let scenario {
                brainScenarioTitle = scenario.title
                brainStageCount = scenario.stages.count
                brainStageTitle = scenario.stages.first?.title ?? ""
            }
            print("🧠 Café brain session: \(brainScenarioTitle) — \(brainStageCount) stages")
            brainApply(turn, previousStage: 0)
            return true
        } catch {
            _ = await scenarioResult
            isTyping = false
            print("⚠️ Café cafe_turn (opening) failed → existing chat path: \(error)")
            return false
        }
    }

    /// One learner turn through the brain. Returns false so the caller can use the existing chat path.
    func brainTurn() async -> Bool {
        guard let shared = brainSharedFields() else { return false }
        isTyping = true
        tutorMood = .thinking
        let history = conversationHistory.suffix(16).map {
            BrainChatMessage(role: $0.role == "user" ? "user" : "assistant", content: $0.content)
        }
        let stageBefore = brainStageIndex
        do {
            let turn = try await TutorBrainService.shared.cafeTurn(
                shared,
                stageIndex: stageBefore,
                messages: Array(history),
                usedWords: Array(wordsUsedThisSession)
            )
            isTyping = false
            guard !sessionEnded else { return true }
            brainFailures = 0
            brainApply(turn, previousStage: stageBefore)
            TutorIntelligenceService.shared.markResponseStart()
            return true
        } catch {
            isTyping = false
            brainFailures += 1
            print("⚠️ Café cafe_turn failed (\(brainFailures)) → existing chat path: \(error)")
            if brainFailures >= 2 {
                // Stop waiting on the brain for the rest of this session.
                brainActive = false
                brainSuggestions = []
            }
            return false
        }
    }

    private func brainApply(_ turn: BrainCafeTurn, previousStage: Int) {
        if turn.stageComplete == true {
            brainCompletedStages.insert(previousStage)
        }
        if let next = turn.nextStageIndex, next > previousStage {
            for i in previousStage..<next { brainCompletedStages.insert(i) }
        }
        if turn.sceneOver == true {
            brainSceneOver = true
            for i in 0..<max(brainStageCount, previousStage + 1) { brainCompletedStages.insert(i) }
        }
        if let next = turn.nextStageIndex, next >= 0 {
            brainStageIndex = brainStageCount > 0 ? min(next, brainStageCount - 1) : next
        }
        if brainStageCount == 0 {
            // Scenario info unavailable: grow the known stage count as the scene moves on.
            brainStageCount = brainStageIndex + 1
        }
        if let title = turn.stageTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            brainStageTitle = title
        }

        let reply = turn.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reply.isEmpty {
            let translation = turn.translation?.trimmingCharacters(in: .whitespacesAndNewlines)
            addTutorMessage(reply, translation: (translation?.isEmpty == false) ? translation : nil)
            let corrections = (turn.corrections ?? []).filter {
                !($0.right ?? "").isEmpty || !($0.tip ?? "").isEmpty
            }
            let coach = turn.coachTip?.trimmingCharacters(in: .whitespacesAndNewlines)
            let coachTip = (coach?.isEmpty == false) ? coach : nil
            if let last = messages.last, !last.isUser, last.text == reply, !corrections.isEmpty || coachTip != nil {
                brainExtras[last.id] = BrainBubbleExtras(corrections: corrections, coachTip: coachTip)
            }
            brainCorrectionsLog.append(contentsOf: corrections)
        }
        brainSuggestions = Array((turn.suggestions ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(3))
        suggestions = brainSuggestions

        // Stage progress can complete the Café (stages + ≥ 90% words).
        checkPerLayerCompletion()
    }

    /// End-of-session learner profile update (called from `endSession`, once).
    func brainSendProfileUpdate() {
        guard !brainProfileSent, userMessageCount > 0, let code = currentLayerCode else { return }
        brainProfileSent = true
        let mistakes = brainCorrectionsLog.prefix(20).compactMap { c -> BrainMistake? in
            guard let right = c.right, !right.isEmpty else { return nil }
            return BrainMistake(expected: right, said: c.wrong ?? "")
        }
        let events = BrainSessionEvents(
            durationSec: Int(sessionTime),
            stagesCompleted: brainCompletedStages.count,
            stagesTotal: max(brainStageCount, brainCompletedStages.count),
            checks: nil,
            retaughtStages: nil,
            mistakes: mistakes,
            inputs: BrainInputs(spoken: spokenMessageCount, typed: typedMessageCount),
            learnerLines: Array(learnerLinesThisSession.suffix(12)),
            reteachHelped: nil
        )
        Task { await TutorBrainService.shared.profileUpdate(source: "cafe", layerCode: code, events: events) }
    }
}
