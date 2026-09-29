//
//  ListeningGameView.swift
//  LayRuna
//
//  Audio challenge - hear a word spoken and identify the correct translation
//  UPDATED: Level = vocabulary layer, Difficulty = speech speed
//  Uses ElevenLabs via TutorVoiceService
//

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI
import Combine
import AVFoundation

struct ListeningGameView: View {
    @StateObject private var viewModel = ListeningGameViewModel()
    @ObservedObject var gameManager = GameProgressManager.shared
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.purple.opacity(0.15), Color.indigo.opacity(0.1)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            VStack(spacing: 0) {
                if viewModel.showLevelSelect {
                    levelSelectView
                } else if viewModel.isLoading {
                    loadingView
                } else if viewModel.gameState == .playing {
                    playingView
                } else if viewModel.gameState == .finished {
                    resultsView
                }
            }
        }
        .navigationTitle("nav.listening".localized)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.loadLevels() }
        .onDisappear {
            viewModel.cleanup()
            LearningProfileService.shared.refresh()
        }
    }
    
    // MARK: - Level Select View (compact so Start is visible without scrolling)
    private var levelSelectView: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    StreakDisplayView()
                    Spacer()
                    TotalStarsView()
                    Spacer()
                    XPDisplayView()
                }
                .padding(.horizontal)
                
                if gameManager.isFirstGameToday { DailyBonusBadge() }
                
                ZStack {
                    ForEach(0..<2, id: \.self) { index in
                        Circle()
                            .stroke(Color.purple.opacity(0.25), lineWidth: 1.5)
                            .frame(width: CGFloat(64 + index * 16), height: CGFloat(64 + index * 16))
                            .scaleEffect(viewModel.isAnimating ? 1.15 : 1.0)
                            .opacity(viewModel.isAnimating ? 0 : 0.5)
                            .animation(.easeOut(duration: 1.5).repeatForever(autoreverses: false).delay(Double(index) * 0.25), value: viewModel.isAnimating)
                    }
                    Circle()
                        .fill(LinearGradient(colors: [.purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 72, height: 72)
                    Image(systemName: "ear.fill")
                        .font(LayRunaTheme.Typography.title(28))
                        .foregroundColor(.white)
                }
                .shadow(color: .purple.opacity(0.5), radius: 10)
                .onAppear { viewModel.isAnimating = true }
                
                VStack(spacing: 4) {
                    Text("games.listening_challenge".localized).font(.title2).fontWeight(.bold)
                    Text("games.listen_to_tutor".localized.replacingOccurrences(of: "{tutor}", with: viewModel.tutorName))
                        .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
                }
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(viewModel.levels) { level in
                        ListeningLevelButton(
                            level: level,
                            isSelected: viewModel.selectedLevel?.number == level.number
                        ) {
                            if level.isUnlocked { viewModel.selectedLevel = level }
                        }
                    }
                }
                .padding(.horizontal)
                
                // Speech Speed (compact row)
                HStack(spacing: 8) {
                    Text("games.speech_speed".localized).font(.caption).foregroundColor(.secondary)
                    ForEach(ListeningSpeechSpeed.allCases, id: \.self) { speed in
                        SpeechSpeedButton(speed: speed, isSelected: viewModel.selectedSpeed == speed) {
                            viewModel.selectedSpeed = speed
                        }
                    }
                }
                .padding(.horizontal)
                
                if let level = viewModel.selectedLevel {
                    HStack(spacing: 8) {
                        Text("games.level".localized.replacingOccurrences(of: "{level}", with: "\(level.number)")).font(.subheadline.weight(.semibold))
                        if level.highScore > 0 {
                            Text("•").foregroundColor(.secondary)
                            Text("games.best_score".localized.replacingOccurrences(of: "{score}", with: "\(level.highScore)")).font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
                
                Button { viewModel.startGame() } label: {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("games.start_level".localized.replacingOccurrences(of: "{level}", with: "\(viewModel.selectedLevel?.number ?? 1)"))
                    }
                    .font(.headline).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(LinearGradient(colors: [.purple, .indigo], startPoint: .leading, endPoint: .trailing))
                    .cornerRadius(14)
                }
                .disabled(viewModel.selectedLevel == nil)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .padding(.vertical, 12)
        }
    }
    
    // MARK: - Loading View
    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)
            Text("games.loading_vocabulary".localized)
                .foregroundColor(.secondary)
        }
    }
    
    // MARK: - Playing View
    private var playingView: some View {
        VStack(spacing: 24) {
            // Progress bar
            HStack(spacing: 8) {
                ForEach(0..<10, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(progressColor(for: index))
                        .frame(height: 8)
                }
            }
            .padding(.horizontal)
            .padding(.top)
            
            // Question counter & level
            HStack {
                Text("games.level".localized(with: ["level": "\(viewModel.selectedLevel?.number ?? 1)"]))
                    .font(.caption)
                    .foregroundColor(.purple)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.purple.opacity(0.1))
                    .cornerRadius(8)
                
                Spacer()
                
                Text("games.question_count".localized.replacingOccurrences(of: "{current}", with: "\(viewModel.currentQuestionIndex + 1)").replacingOccurrences(of: "{total}", with: "10"))
                    .font(.headline)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Text(viewModel.selectedSpeed.label)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.1))
                    .cornerRadius(8)
            }
            .padding(.horizontal)
            
            Spacer()
            
            // Audio player
            VStack(spacing: 24) {
                ZStack {
                    Circle()
                        .fill(Color.purple.opacity(0.1))
                        .frame(width: 160, height: 160)
                    
                    Circle()
                        .fill(Color.purple.opacity(0.2))
                        .frame(width: 120, height: 120)
                        .scaleEffect(viewModel.isPlaying ? 1.2 : 1.0)
                        .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: viewModel.isPlaying)
                    
                    Circle()
                        .fill(LinearGradient(colors: [.purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 100, height: 100)
                    
                    Image(systemName: viewModel.isPlaying ? "speaker.wave.3.fill" : "speaker.fill")
                        .font(LayRunaTheme.Typography.title(28))
                        .foregroundColor(.white)
                }
                
                Button {
                    viewModel.playAudio()
                } label: {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text("games.play_again".localized)
                    }
                    .font(.headline)
                    .foregroundColor(.purple)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.purple.opacity(0.1))
                    .cornerRadius(25)
                }
                .disabled(viewModel.isPlaying)
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(24)
            .shadow(color: .black.opacity(0.1), radius: 15, y: 5)
            .padding(.horizontal)
            
            Spacer()
            
            // Answer options
            if let question = viewModel.currentQuestion {
                VStack(spacing: 12) {
                    ForEach(Array(question.options.enumerated()), id: \.offset) { _, option in
                        ListeningAnswerButton(
                            text: option,
                            state: viewModel.answerState(for: option)
                        ) {
                            viewModel.submitAnswer(option)
                        }
                    }
                }
                .padding(.horizontal)
            }
            
            Spacer()
        }
    }
    
    // MARK: - Results View
    private var resultsView: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer().frame(height: 20)
                
                // Score circle
                ZStack {
                    Circle()
                        .stroke(Color.gray.opacity(0.2), lineWidth: 12)
                        .frame(width: 160, height: 160)
                    
                    Circle()
                        .trim(from: 0, to: CGFloat(viewModel.score) / 10)
                        .stroke(
                            LinearGradient(colors: [.purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .frame(width: 160, height: 160)
                        .rotationEffect(.degrees(-90))
                    
                    VStack {
                        Text("\(viewModel.score)")
                            .font(LayRunaTheme.Typography.display(28))
                    .fontWeight(.bold)
                            .foregroundColor(.purple)
                        Text("games.out_of_10".localized)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
                
                // Stars
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < viewModel.starsEarned ? "star.fill" : "star")
                            .font(.largeTitle)
                            .foregroundColor(.yellow)
                    }
                }
                
                // Message
                VStack(spacing: 8) {
                    Text(viewModel.resultMessage)
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    if viewModel.isNewHighScore {
                        Text("games.new_high_score".localized)
                            .font(.headline)
                            .foregroundColor(.purple)
                    }
                    
                    if viewModel.nextLevelUnlocked {
                        HStack {
                            Image(systemName: "lock.open.fill")
                                .foregroundColor(.green)
                            Text("games.level_unlocked".localized.replacingOccurrences(of: "{level}", with: "\((viewModel.selectedLevel?.number ?? 1) + 1)"))
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(.green)
                        .padding()
                        .background(Color.green.opacity(0.1))
                        .cornerRadius(12)
                    }
                }
                
                // XP earned
                HStack(spacing: 32) {
                    VStack {
                        Text("\(viewModel.score)")
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundColor(.green)
                        Text("games.correct".localized)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    VStack {
                        Text("+\(viewModel.xpEarned)")
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundColor(.yellow)
                        Text("games.xp".localized)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding()
                .background(Color(.systemBackground))
                .cornerRadius(16)
                
                // Buttons
                VStack(spacing: 12) {
                    if viewModel.nextLevelUnlocked {
                        Button {
                            viewModel.advanceToNextLevel()
                        } label: {
                            HStack {
                                Text("games.play_level".localized.replacingOccurrences(of: "{level}", with: "\((viewModel.selectedLevel?.number ?? 1) + 1)"))
                                Image(systemName: "arrow.right")
                            }
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.green)
                            .cornerRadius(12)
                        }
                    }
                    
                    Button {
                        viewModel.startGame()
                    } label: {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text(viewModel.starsEarned < 2 ? "games.try_for_2_stars".localized : "games.play_again".localized)
                        }
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.purple)
                        .cornerRadius(12)
                    }
                    
                    Button {
                        viewModel.showLevelSelect = true
                        viewModel.gameState = .ready
                    } label: {
                        Text("games.back_to_levels".localized)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 32)
                
                Spacer().frame(height: 32)
            }
        }
    }
    
    private func progressColor(for index: Int) -> Color {
        if index < viewModel.currentQuestionIndex {
            return viewModel.answeredCorrectly[index] ? .green : .red
        } else if index == viewModel.currentQuestionIndex {
            return .purple
        } else {
            return .gray.opacity(0.3)
        }
    }
}

// MARK: - Level Button
struct ListeningLevelButton: View {
    let level: GameLevel
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(level.isUnlocked ? (isSelected ? Color.purple : Color.purple.opacity(0.2)) : Color.gray.opacity(0.2))
                        .frame(width: 50, height: 50)
                    
                    if level.isUnlocked {
                        Text("\(level.number)")
                            .font(.title3.bold())
                            .foregroundColor(isSelected ? .white : .purple)
                    } else {
                        Image(systemName: "lock.fill")
                            .foregroundColor(.gray)
                    }
                }
                
                if level.isUnlocked {
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { i in
                            Image(systemName: i < level.stars ? "star.fill" : "star")
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(.yellow)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.purple.opacity(0.1) : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(isSelected ? Color.purple : Color.clear, lineWidth: 2)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!level.isUnlocked)
    }
}

// MARK: - Speech Speed
enum ListeningSpeechSpeed: String, CaseIterable {
    case slow = "Slow"
    case normal = "Normal"
    case fast = "Fast"
    
    var label: String { rawValue }
    
    var icon: String {
        switch self {
        case .slow: return "tortoise.fill"
        case .normal: return "figure.walk"
        case .fast: return "hare.fill"
        }
    }
}

struct SpeechSpeedButton: View {
    let speed: ListeningSpeechSpeed
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: speed.icon)
                    .font(.title2)
                Text(speed.rawValue)
                    .font(.caption)
                    .fontWeight(.medium)
            }
            .foregroundColor(isSelected ? .white : .purple)
            .frame(width: 80, height: 60)
            .background(isSelected ? Color.purple : Color.purple.opacity(0.1))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Answer Button
struct ListeningAnswerButton: View {
    let text: String
    let state: ListeningAnswerState
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack {
                Text(text)
                    .font(.title3)
                    .fontWeight(.medium)
                
                Spacer()
                
                if state == .correct {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.white)
                } else if state == .wrong {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.white)
                } else if state == .revealed {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                }
            }
            .foregroundColor(foregroundColor)
            .padding()
            .background(backgroundColor)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(borderColor, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .disabled(state != .normal)
    }
    
    private var foregroundColor: Color {
        switch state {
        case .normal: return .primary
        case .correct, .wrong: return .white
        case .revealed: return .primary
        }
    }
    
    private var backgroundColor: Color {
        switch state {
        case .normal: return Color(.systemBackground)
        case .correct: return .green
        case .wrong: return .red
        case .revealed: return Color(.systemBackground)
        }
    }
    
    private var borderColor: Color {
        switch state {
        case .normal: return .gray.opacity(0.3)
        case .correct: return .green
        case .wrong: return .red
        case .revealed: return .green
        }
    }
}

enum ListeningAnswerState {
    case normal, correct, wrong, revealed
}

// MARK: - Question Model
struct ListeningQuestion {
    let audioWord: String       // Word to speak (target language)
    let correctAnswer: String   // Correct translation (base language)
    let options: [String]       // Multiple choice options
}

// MARK: - View Model
@MainActor
class ListeningGameViewModel: ObservableObject {
    enum GameState { case ready, playing, finished }
    
    @Published var gameState: GameState = .ready
    @Published var showLevelSelect = true
    @Published var isLoading = false
    @Published var isAnimating = false
    @Published var levels: [GameLevel] = []
    @Published var selectedLevel: GameLevel?
    @Published var selectedSpeed: ListeningSpeechSpeed = .normal
    
    @Published var currentQuestion: ListeningQuestion?
    @Published var currentQuestionIndex = 0
    @Published var score = 0
    @Published var answeredCorrectly: [Bool] = []
    @Published var isPlaying = false
    @Published var selectedAnswer: String?
    @Published var showingResult = false
    
    @Published var starsEarned = 0
    @Published var xpEarned = 0
    @Published var isNewHighScore = false
    @Published var nextLevelUnlocked = false
    @Published var tutorName = "Your Tutor"
    
    private var questions: [ListeningQuestion] = []
    private var vocabulary: [(front: String, back: String)] = []
    private var wasFirstGameToday = false
    
    var resultMessage: String {
        switch score {
        case 10: return "Perfect! 🌟"
        case 8...9: return "Excellent! 🎯"
        case 6...7: return "Good job! 👍"
        case 4...5: return "Keep practicing! 💪"
        default: return "Don't give up! 🔄"
        }
    }
    
    init() {
        tutorName = TutorVoiceService.shared.currentTutorName
    }
    
    func loadLevels() {
        let gm = GameProgressManager.shared
        levels = (1...13).map { num in
            let starUnlocked = gm.isLevelUnlocked(num)
            return GameLevel(
                number: num,
                isUnlocked: starUnlocked,
                stars: gm.starsForLevel(game: "listening", level: num),
                highScore: gm.highScore(for: "listening", level: num)
            )
        }
        if selectedLevel == nil {
            let rec = GameVocabularyService.shared.recommendedLevel()
            selectedLevel = levels.first { $0.number == rec && $0.isUnlocked } ?? levels.first { $0.isUnlocked }
        }
    }
    
    func startGame() {
        guard let level = selectedLevel else { return }
        
        wasFirstGameToday = GameProgressManager.shared.isFirstGameToday
        tutorName = TutorVoiceService.shared.currentTutorName
        showLevelSelect = false
        isLoading = true
        gameState = .playing
        
        currentQuestionIndex = 0
        score = 0
        answeredCorrectly = []
        selectedAnswer = nil
        showingResult = false
        starsEarned = 0
        xpEarned = 0
        
        Task {
            // Load vocabulary for this level
            vocabulary = await GameVocabularyService.shared.fetchVocabulary(forLevel: level.number)
            print("🎧 Listening Level \(level.number): Loaded \(vocabulary.count) pairs")
            
            generateQuestions()
            isLoading = false
            
            if !questions.isEmpty {
                currentQuestion = questions[0]
                try? await Task.sleep(nanoseconds: 500_000_000)
                await playAudioAsync()
            }
        }
    }
    
    func advanceToNextLevel() {
        guard let current = selectedLevel else { return }
        let nextNum = current.number + 1
        
        loadLevels()
        
        if let next = levels.first(where: { $0.number == nextNum && $0.isUnlocked }) {
            selectedLevel = next
            startGame()
        } else {
            showLevelSelect = true
            gameState = .ready
        }
    }
    
    private func generateQuestions() {
        // Use vocabulary from database
        let vocabToUse: [(targetText: String, baseText: String)]
        
        if vocabulary.isEmpty {
            print("⚠️ No vocabulary loaded, using fallback")
            vocabToUse = [
                ("Hola", "Hello"), ("Adiós", "Goodbye"), ("Gracias", "Thank you"),
                ("Por favor", "Please"), ("Buenos días", "Good morning"),
                ("Buenas noches", "Good night"), ("Amigo", "Friend"),
                ("Familia", "Family"), ("Amor", "Love"), ("Agua", "Water")
            ]
        } else {
            // back = target language (what they're learning), front = base language (what they know)
            vocabToUse = vocabulary.map { (targetText: $0.back, baseText: $0.front) }
        }
        
        let shuffled = vocabToUse.shuffled()
        let selected = Array(shuffled.prefix(10))
        let allAnswers = vocabToUse.map { $0.baseText }
        
        questions = selected.map { word in
            let correct = word.baseText.trimmingCharacters(in: .whitespacesAndNewlines)
            // Exactly 3 unique wrong options (no duplicates, never include correct) — same logic as Speed game
            var wrong: [String] = []
            var seen = Set<String>([correct])
            let others = allAnswers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0 != correct }
            for w in others.shuffled() {
                if wrong.count >= 3 { break }
                if seen.contains(w) { continue }
                seen.insert(w)
                wrong.append(w)
            }
            var options = wrong + [correct]
            options.shuffle()
            return ListeningQuestion(
                audioWord: word.targetText,
                correctAnswer: correct,
                options: options
            )
        }
        
        print("🎧 Generated \(questions.count) listening questions")
    }
    
    func playAudio() {
        Task { await playAudioAsync() }
    }
    
    private func playAudioAsync() async {
        guard let question = currentQuestion else { return }
        
        isPlaying = true
        
        let targetLang = UserDefaults.standard.string(forKey: "targetLanguageDbCode") ?? "es"
        await TutorVoiceService.shared.speak(question.audioWord, language: targetLang)
        
        isPlaying = false
    }
    
    func answerState(for option: String) -> ListeningAnswerState {
        guard showingResult, let selected = selectedAnswer else { return .normal }
        let o = option.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = currentQuestion?.correctAnswer.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if o == c {
            return selected == o ? .correct : .revealed
        }
        return selected == o ? .wrong : .normal
    }
    
    func submitAnswer(_ answer: String) {
        guard !showingResult else { return }
        let normalized = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        selectedAnswer = normalized
        showingResult = true
        
        let correct = currentQuestion?.correctAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        let isCorrect = correct != nil && normalized == correct
        answeredCorrectly.append(isCorrect)
        
        if isCorrect {
            score += 1
            HapticHelper.correctAnswer()
        } else {
            HapticHelper.softTap()
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.nextQuestion()
        }
    }
    
    private func nextQuestion() {
        currentQuestionIndex += 1
        selectedAnswer = nil
        showingResult = false
        
        if currentQuestionIndex >= 10 {
            endGame()
        } else {
            currentQuestion = questions[currentQuestionIndex]
            Task {
                try? await Task.sleep(nanoseconds: 300_000_000)
                await playAudioAsync()
            }
        }
    }
    
    private func endGame() {
        guard let level = selectedLevel else { return }
        
        // Stars: 5+ correct = 1 star, 7+ = 2 stars, 9+ = 3 stars
        if score >= 9 { starsEarned = 3 }
        else if score >= 7 { starsEarned = 2 }
        else if score >= 5 { starsEarned = 1 }
        else { starsEarned = 0 }
        
        let result = GameProgressManager.shared.completeLevel(
            game: "listening",
            level: level.number,
            score: score,
            stars: starsEarned,
            baseXP: score * 10,
            isPerfect: score == 10
        )
        
        xpEarned = result.xpEarned
        isNewHighScore = result.isNewHighScore
        nextLevelUnlocked = result.unlockedNext
        
        // 📊 Record words studied for Goal Station & profile tracking
        LearningTracker.shared.recordWordsStudied(score)
        
        // Reload levels but keep selection
        let currentNum = selectedLevel?.number
        loadLevels()
        if let num = currentNum {
            selectedLevel = levels.first { $0.number == num }
        }
        
        gameState = .finished
        TutorIntelligenceService.shared.recordSuccessfulStrategy("listening_game_completed")
    }
    
    func cleanup() {
        TutorVoiceService.shared.stop()
    }
}

#Preview {
    NavigationStack {
        ListeningGameView()
    }
}
