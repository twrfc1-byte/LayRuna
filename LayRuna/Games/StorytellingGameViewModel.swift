//
//  StorytellingGameViewModel.swift
//  LayRuna
//
//  Immersive story game: choose category → listen to story (TTS segments) → engage → quiz.
//  Content is layer-based: vocabulary and playable levels from completed layers.
//

import Foundation
import SwiftUI
import Combine

// MARK: - Story Category

enum StoryCategory: String, CaseIterable, Identifiable {
    case history
    case popCulture
    case fantasy
    case travel
    case dailyLife
    
    var id: String { rawValue }
    
    var iconName: String {
        switch self {
        case .history: return "book.closed.fill"
        case .popCulture: return "star.fill"
        case .fantasy: return "wand.and.stars"
        case .travel: return "airplane"
        case .dailyLife: return "house.fill"
        }
    }
    
    var color: Color {
        switch self {
        case .history: return .brown
        case .popCulture: return .pink
        case .fantasy: return .purple
        case .travel: return .blue
        case .dailyLife: return .green
        }
    }
}

// MARK: - Phase

enum StorytellingPhase: Equatable {
    case categorySelect
    case levelSelect
    case loading
    case listening(segmentIndex: Int)
    case engagement(segmentIndex: Int)
    case quiz(questionIndex: Int)
    case complete
}

// MARK: - Quiz Question

enum StoryQuizQuestionKind {
    case multipleChoice(question: String, options: [String], correctIndex: Int)
    /// Ordered items = correct order (user drags to match).
    case sequence(question: String, orderedItems: [String])
}

struct StoryQuizQuestion: Identifiable {
    let id = UUID()
    let kind: StoryQuizQuestionKind
    
    var question: String {
        switch kind {
        case .multipleChoice(let q, _, _), .sequence(let q, _): return q
        }
    }
    var isSequence: Bool {
        if case .sequence = kind { return true }
        return false
    }
    var options: [String] {
        switch kind {
        case .multipleChoice(_, let opts, _): return opts
        case .sequence(_, let items): return items
        }
    }
    var correctIndex: Int {
        switch kind {
        case .multipleChoice(_, _, let idx): return idx
        case .sequence: return 0
        }
    }
    /// For sequence questions: the correct order (same as options but in correct order).
    var orderedItems: [String] {
        switch kind {
        case .sequence(_, let items): return items
        case .multipleChoice: return []
        }
    }
}

// MARK: - ViewModel

@MainActor
final class StorytellingGameViewModel: ObservableObject {
    @Published var phase: StorytellingPhase = .categorySelect
    @Published var selectedCategory: StoryCategory?
    @Published var selectedLevel: GameLevel?
    @Published var levels: [GameLevel] = []
    @Published var segments: [StorySegment] = []
    @Published var quizQuestions: [StoryQuizQuestion] = []
    @Published var currentSegmentText: String = ""
    @Published var currentSegmentImageKey: String = ""
    @Published var isSpeaking = false
    
    var storySegments: [String] { segments.map(\.text) }
    
    /// AI-generated image for the current segment (when available).
    var currentSegmentImageData: Data? {
        let index: Int
        switch phase {
        case .listening(let i), .engagement(let i): index = i
        default: index = 0
        }
        guard index < segments.count else { return nil }
        return segments[index].generatedImageData
    }
    @Published var score = 0
    @Published var correctAnswers = 0
    @Published var xpEarned = 0
    @Published var starsEarned = 0
    @Published var isNewHighScore = false
    @Published var nextLevelUnlocked = false
    @Published var wasFirstGameToday = false
    @Published var errorMessage: String?
    /// For level complete: what was correct / wrong so user can review
    @Published var quizReviewItems: [GameQuizReviewItem] = []
    /// Current order for sequence (drag-drop) question; updated when entering a sequence question.
    @Published var sequenceAnswerOrder: [String] = []
    
    private var vocabulary: [(front: String, back: String)] = []
    private let gameManager = GameProgressManager.shared
    private let vocabService = GameVocabularyService.shared
    
    private var targetLanguageCode: String {
        UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
    }
    
    private var targetLanguageShort: String {
        String(targetLanguageCode.prefix(2))
    }
    
    // MARK: - Level loading (layer-based)
    
    func loadLevels() {
        var list: [GameLevel] = []
        for levelNum in 1...13 {
            let isUnlockedByStars = gameManager.isLevelUnlocked(levelNum)
            list.append(GameLevel(
                number: levelNum,
                isUnlocked: isUnlockedByStars,
                stars: gameManager.starsForLevel(game: "storytelling", level: levelNum),
                highScore: gameManager.highScore(for: "storytelling", level: levelNum)
            ))
        }
        levels = list
        if selectedLevel == nil {
            let rec = GameVocabularyService.shared.recommendedLevel()
            selectedLevel = list.first { $0.number == rec && $0.isUnlocked } ?? list.first(where: { $0.isUnlocked })
        }
    }
    
    func selectCategory(_ category: StoryCategory) {
        selectedCategory = category
        loadLevels()
        phase = .levelSelect
    }
    
    func selectLevel(_ level: GameLevel) {
        guard level.isUnlocked else { return }
        selectedLevel = level
    }
    
    func startStory() async {
        guard let level = selectedLevel, let category = selectedCategory else { return }
        phase = .loading
        errorMessage = nil
        
        vocabulary = await vocabService.fetchVocabulary(forLevel: level.number)
        guard !vocabulary.isEmpty else {
            errorMessage = "games.error.no_vocabulary".localized
            phase = .levelSelect
            return
        }
        
        let targetWords = vocabulary.map { $0.back }
        let baseLang = UserDefaults.standard.string(forKey: "baseLanguageName") ?? "English"
        let generated = await StoryGeneratorService.generateStory(
            category: category,
            targetWords: targetWords,
            targetLanguageCode: targetLanguageCode,
            baseLanguageName: baseLang
        )
        segments = generated
        let segmentTexts = generated.map(\.text)
        quizQuestions = buildQuizQuestions(vocabulary: vocabulary, segmentTexts: segmentTexts)
        
        if segments.isEmpty {
            segments = [StorySegment(text: "\(category.rawValue) story.", imageKey: "scene")]
        }
        
        quizReviewItems = []
        phase = .listening(segmentIndex: 0)
        currentSegmentText = segments[0].text
        currentSegmentImageKey = segments[0].imageKey
        speakCurrentSegment()
        
        // Generate AI images in background (chain-link visuals to vocabulary)
        startGeneratingImagesForSegments()
    }
    
    /// Generates images for segments that have imagePrompt; updates segments when each image is ready.
    private func startGeneratingImagesForSegments() {
        Task { @MainActor in
            for (index, segment) in segments.enumerated() {
                guard let prompt = segment.imagePrompt, !prompt.isEmpty else { continue }
                if let data = await LayRunaAIService.shared.generateImage(prompt: prompt) {
                    guard index < segments.count else { return }
                    segments[index] = segments[index].withGeneratedImage(data)
                }
            }
        }
    }
    
    /// Build quiz questions that are relevant to the story: only use words that actually appear in the story for MC; sequence stays story events.
    private func buildQuizQuestions(vocabulary: [(front: String, back: String)], segmentTexts: [String] = []) -> [StoryQuizQuestion] {
        let storyText = segmentTexts.joined(separator: " ").lowercased()
        var inStoryPairs = vocabulary.filter { pair in
            storyText.contains(pair.back.lowercased()) || storyText.contains(pair.front.lowercased())
        }
        var seenBack = Set<String>()
        inStoryPairs = inStoryPairs.shuffled().filter { seenBack.insert($0.back).inserted }
        if inStoryPairs.count < 3 {
            seenBack.removeAll()
            inStoryPairs = vocabulary.shuffled().filter { seenBack.insert($0.back).inserted }
        }
        guard inStoryPairs.count >= 3 else { return [] }
        let pool = Array(inStoryPairs.prefix(8))
        var questions: [StoryQuizQuestion] = []
        let questionCount = min(5, pool.count)
        for index in 0..<questionCount {
            let pair = pool[index]
            // Alternate: "What does [target] mean?" (answer in base) vs "Which word means '[base]'?" (answer in target)
            let useTargetAsPrompt = (index % 2 == 0)
            if useTargetAsPrompt {
                // Question in base language: "What does 'hola' mean?" → options in base, correct = pair.front
                let correct = pair.front
                var options = [correct]
                let others = Array(Set(pool.compactMap { $0.front != correct ? $0.front : nil })).shuffled()
                options.append(contentsOf: others.prefix(3))
                options = Array(options.prefix(4))
                while options.count < 4, let more = pool.randomElement(), !options.contains(more.front) {
                    options.append(more.front)
                }
                options.shuffle()
                let correctIndex = options.firstIndex(of: correct) ?? 0
                let question = "games.story_quiz_what_does_mean".localized(with: ["word": pair.back])
                questions.append(StoryQuizQuestion(kind: .multipleChoice(question: question, options: options, correctIndex: correctIndex)))
            } else {
                // Question in base language: "Which word means 'hello'?" → options in target, correct = pair.back
                let correct = pair.back
                var options = [correct]
                let others = Array(Set(pool.compactMap { $0.back != correct ? $0.back : nil })).shuffled()
                options.append(contentsOf: others.prefix(3))
                options = Array(options.prefix(4))
                while options.count < 4, let more = pool.randomElement(), !options.contains(more.back) {
                    options.append(more.back)
                }
                options.shuffle()
                let correctIndex = options.firstIndex(of: correct) ?? 0
                let question = "games.story_quiz_which_means".localized(with: ["word": pair.front])
                questions.append(StoryQuizQuestion(kind: .multipleChoice(question: question, options: options, correctIndex: correctIndex)))
            }
        }
        // Add one sequence question: put story events in order (immersive situation recall).
        if segmentTexts.count >= 2 {
            let maxWords = 12
            let orderedItems = segmentTexts.map { trimToWords($0, maxWords: maxWords) }
            let prompt = "games.story_quiz_sequence".localized
            questions.append(StoryQuizQuestion(kind: .sequence(question: prompt, orderedItems: orderedItems)))
        }
        return questions
    }
    
    private func trimToWords(_ text: String, maxWords: Int) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace })
        if words.count <= maxWords { return text.trimmingCharacters(in: .whitespaces) }
        return words.prefix(maxWords).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
    
    /// Call when entering or advancing quiz so sequence question has initial shuffled order.
    func updateSequenceOrderForCurrentQuizQuestion() {
        guard case .quiz(let i) = phase, i < quizQuestions.count else {
            sequenceAnswerOrder = []
            return
        }
        let q = quizQuestions[i]
        if q.isSequence {
            sequenceAnswerOrder = q.orderedItems.shuffled()
        } else {
            sequenceAnswerOrder = []
        }
    }
    
    func speakCurrentSegment() {
        isSpeaking = true
        Task { @MainActor in
            await TutorVoiceService.shared.speak(currentSegmentText, language: targetLanguageShort)
            isSpeaking = false
        }
    }
    
    func stopSpeaking() {
        TutorVoiceService.shared.stop()
        isSpeaking = false
    }
    
    func onSegmentTapped() {
        if isSpeaking {
            stopSpeaking()
        } else {
            guard case .listening(let index) = phase else { return }
            if index + 1 < segments.count {
                phase = .listening(segmentIndex: index + 1)
                currentSegmentText = segments[index + 1].text
                currentSegmentImageKey = segments[index + 1].imageKey
                speakCurrentSegment()
            } else {
                phase = .quiz(questionIndex: 0)
                updateSequenceOrderForCurrentQuizQuestion()
            }
        }
    }
    
    func answerQuiz(selectedIndex: Int) {
        guard case .quiz(let qIndex) = phase, qIndex < quizQuestions.count else { return }
        let question = quizQuestions[qIndex]
        guard !question.isSequence else { return }
        let opts = question.options
        let userAnswer = (selectedIndex >= 0 && selectedIndex < opts.count) ? opts[selectedIndex] : ""
        let correctAnswer = (question.correctIndex < opts.count) ? opts[question.correctIndex] : ""
        quizReviewItems.append(GameQuizReviewItem(question: question.question, userAnswer: userAnswer, correctAnswer: correctAnswer, wasCorrect: selectedIndex == question.correctIndex))
        if selectedIndex == question.correctIndex {
            correctAnswers += 1
            score += 25
            HapticHelper.correctAnswer()
        } else {
            HapticHelper.softTap()
        }
        if qIndex + 1 < quizQuestions.count {
            phase = .quiz(questionIndex: qIndex + 1)
            updateSequenceOrderForCurrentQuizQuestion()
        } else {
            finishGame()
        }
    }
    
    func moveSequenceItems(from source: IndexSet, to destination: Int) {
        var order = sequenceAnswerOrder
        order.move(fromOffsets: source, toOffset: destination)
        sequenceAnswerOrder = order
    }
    
    func answerSequenceQuiz(orderedItems: [String]) {
        guard case .quiz(let qIndex) = phase, qIndex < quizQuestions.count else { return }
        let question = quizQuestions[qIndex]
        guard question.isSequence else { return }
        let correct = question.orderedItems
        let isCorrect = orderedItems.count == correct.count && zip(orderedItems, correct).allSatisfy { $0.0 == $0.1 }
        let userStr = orderedItems.joined(separator: " → ")
        let correctStr = correct.joined(separator: " → ")
        quizReviewItems.append(GameQuizReviewItem(question: question.question, userAnswer: userStr, correctAnswer: correctStr, wasCorrect: isCorrect))
        if isCorrect {
            correctAnswers += 1
            score += 25
            HapticHelper.correctAnswer()
        } else {
            HapticHelper.softTap()
        }
        if qIndex + 1 < quizQuestions.count {
            phase = .quiz(questionIndex: qIndex + 1)
            updateSequenceOrderForCurrentQuizQuestion()
        } else {
            finishGame()
        }
    }
    
    private func finishGame() {
        phase = .complete
        wasFirstGameToday = gameManager.isFirstGameToday
        let level = selectedLevel?.number ?? 1
        let totalQuestions = quizQuestions.count
        let pct = totalQuestions > 0 ? Double(correctAnswers) / Double(totalQuestions) : 0
        starsEarned = pct >= 1.0 ? 3 : (pct >= 0.75 ? 2 : (pct >= 0.5 ? 1 : 0))
        let baseXP = 30 + correctAnswers * 10
        let result = gameManager.completeLevel(
            game: "storytelling",
            level: level,
            score: score,
            stars: starsEarned,
            baseXP: baseXP,
            isPerfect: correctAnswers == totalQuestions
        )
        xpEarned = result.xpEarned
        isNewHighScore = result.isNewHighScore
        nextLevelUnlocked = result.unlockedNext
        TutorIntelligenceService.shared.recordSuccessfulStrategy("storytelling_completed")
    }
    
    func playAgain() {
        score = 0
        correctAnswers = 0
        quizReviewItems = []
        phase = .listening(segmentIndex: 0)
        if !segments.isEmpty {
            currentSegmentText = segments[0].text
            currentSegmentImageKey = segments[0].imageKey
        }
        speakCurrentSegment()
    }
    
    func advanceToNextLevel() {
        if let level = selectedLevel, level.number < 13 {
            selectedLevel = levels.first { $0.number == level.number + 1 }
        }
        phase = .levelSelect
    }
    
    func backToCategory() {
        selectedCategory = nil
        selectedLevel = nil
        phase = .categorySelect
    }
    
    func backToLevel() {
        phase = .levelSelect
    }
    
    // MARK: - Segment image (immersive: asset or SF Symbol fallback)
    
    /// Use in view: try Image("story_\(currentSegmentImageKey)") then fall back to this symbol.
    var currentSegmentImageName: String {
        guard let category = selectedCategory else { return "book.closed.fill" }
        let index: Int
        switch phase {
        case .listening(let i), .engagement(let i): index = i
        default: index = 0
        }
        return Self.segmentImageName(for: category, segmentIndex: index)
    }
    
    private static func segmentImageName(for category: StoryCategory, segmentIndex: Int) -> String {
        let symbols: [String]
        switch category {
        case .history:
            symbols = ["book.closed.fill", "building.columns.fill", "clock.arrow.circlepath", "scroll.fill"]
        case .popCulture:
            symbols = ["star.fill", "music.note", "film.fill", "theatermasks.fill"]
        case .fantasy:
            symbols = ["wand.and.stars", "crown.fill", "castle.fill", "sparkles"]
        case .travel:
            symbols = ["airplane", "map.fill", "car.fill", "ferry.fill"]
        case .dailyLife:
            symbols = ["house.fill", "cup.and.saucer.fill", "figure.walk", "cart.fill"]
        }
        return symbols[min(segmentIndex, symbols.count - 1)]
    }
}
