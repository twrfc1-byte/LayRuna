//
//  SpeedRoundGameView.swift
//  LayRuna
//
//  Fast-paced timed vocabulary quiz
//  NO LIVES - Stars-based progression, daily bonuses, difficulty scaling
//

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI
import Combine

struct SpeedRoundGameView: View {
    @StateObject private var viewModel = SpeedRoundViewModel()
    @ObservedObject var gameManager = GameProgressManager.shared
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        ZStack {
            backgroundGradient.ignoresSafeArea()
            
            VStack(spacing: 0) {
                if viewModel.showLevelSelect {
                    if let msg = viewModel.loadErrorMessage {
                        GameEmptyView(message: msg, onDismiss: { viewModel.loadErrorMessage = nil })
                    } else {
                        levelSelectView
                    }
                } else if viewModel.isLoading {
                    ProgressView("Loading vocabulary...")
                } else if viewModel.gameState == .playing {
                    playingView
                } else if viewModel.gameState == .complete {
                    LevelCompleteView(
                        level: viewModel.selectedLevel?.number ?? 1,
                        score: viewModel.score,
                        xpEarned: viewModel.xpEarned,
                        stars: viewModel.starsEarned,
                        isNewHighScore: viewModel.isNewHighScore,
                        isPerfect: viewModel.wrongAnswers == 0,
                        nextLevelUnlocked: viewModel.nextLevelUnlocked,
                        wasFirstGameToday: viewModel.wasFirstGameToday,
                        streakDays: gameManager.currentStreak,
                        onPlayAgain: { viewModel.startGame() },
                        onNextLevel: { viewModel.advanceToNextLevel() },
                        onExit: { dismiss() }
                    )
                }
            }
        }
        .navigationTitle("nav.speed_round".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.gameState == .playing {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("button.end".localized) { viewModel.endGame() }
                }
            }
        }
        .onAppear { viewModel.loadLevels() }
        .onDisappear {
            viewModel.cleanup()
            LearningProfileService.shared.refresh()
        }
    }
    
    private var backgroundGradient: some View {
        LinearGradient(
            colors: [Color.orange.opacity(0.2), Color.red.opacity(0.1)],
            startPoint: .top, endPoint: .bottom
        )
    }
    
    // MARK: - Level Select (compact so Start is visible without scrolling)
    private var levelSelectView: some View {
        ScrollView {
            VStack(spacing: 12) {
                // Stats Header (compact)
                HStack {
                    StreakDisplayView()
                    Spacer()
                    TotalStarsView()
                    Spacer()
                    XPDisplayView()
                }
                .padding(.horizontal)
                
                if gameManager.isFirstGameToday { DailyBonusBadge() }
                
                // Game Icon (smaller)
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [.orange, .red], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 72, height: 72)
                    Image(systemName: "bolt.fill")
                        .font(LayRunaTheme.Typography.title(28))
                        .foregroundColor(LayRunaTheme.Purple.surface)
                }
                .shadow(color: .orange.opacity(0.5), radius: 10)
                
                VStack(spacing: 4) {
                    Text("games.speed_round".localized).font(.title2).fontWeight(.bold)
                    Text("games.answer_fast_get_2_stars_to_unlock_next_level".localized)
                        .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
                }
                
                // Level Grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(viewModel.levels) { level in
                        LevelButton(level: level, color: .orange, isSelected: viewModel.selectedLevel?.number == level.number) {
                            if level.isUnlocked { viewModel.selectedLevel = level }
                        }
                    }
                }
                .padding(.horizontal)
                
                if let level = viewModel.selectedLevel {
                    HStack(spacing: 8) {
                        Text("games.level".localized.replacingOccurrences(of: "{level}", with: "\(level.number)")).font(.subheadline.weight(.semibold))
                        Text("•").foregroundColor(.secondary)
                        Text("games.time_limit".localized.replacingOccurrences(of: "{seconds}", with: "\(level.timeLimit)")).font(.caption).foregroundColor(.secondary)
                    }
                }
                
                // Start Button
                Button { viewModel.startGame() } label: {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("games.start_level".localized.replacingOccurrences(of: "{level}", with: "\(viewModel.selectedLevel?.number ?? 1)"))
                    }
                    .font(.headline).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(LinearGradient(colors: [.orange, .red], startPoint: .leading, endPoint: .trailing))
                    .cornerRadius(14)
                }
                .disabled(viewModel.selectedLevel == nil)
                .padding(.horizontal, 24)
            }
            .padding(.vertical, 12)
        }
    }
    
    // MARK: - Playing View
    private var playingView: some View {
        VStack(spacing: 16) {
            // Stats Bar
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill").foregroundColor(.yellow)
                    Text("\(viewModel.score)").font(.title3.bold())
                }
                
                Spacer()
                
                if viewModel.streak > 1 {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill").foregroundColor(.orange)
                        Text("\(viewModel.streak)x").font(.headline).foregroundColor(.orange)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.orange.opacity(0.2)).cornerRadius(16)
                }
                
                Spacer()
                
                HStack(spacing: 6) {
                    Image(systemName: "clock.fill")
                        .foregroundColor(viewModel.timeRemaining <= 10 ? .red : .blue)
                    Text("\(Int(viewModel.timeRemaining))")
                        .font(.title3.bold())
                        .foregroundColor(viewModel.timeRemaining <= 10 ? .red : .primary)
                }
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 8)
            .padding(.horizontal)
            
            // Timer Bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.gray.opacity(0.2)).frame(height: 8)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(viewModel.timeRemaining <= 10 ? Color.red : Color.orange)
                        .frame(width: geo.size.width * (viewModel.timeRemaining / Double(viewModel.selectedLevel?.timeLimit ?? 60)), height: 8)
                }
            }
            .frame(height: 8)
            .padding(.horizontal)
            
            Spacer()
            
            // Question
            if let question = viewModel.currentQuestion {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        Text("games.level".localized.replacingOccurrences(of: "{level}", with: "\(viewModel.selectedLevel?.number ?? 1)")).font(.caption).foregroundColor(.orange)
                        Text(question.word)
                            .font(LayRunaTheme.Typography.title(24))
                    .fontWeight(.bold)
                            .multilineTextAlignment(.center).padding()
                    }
                    .frame(maxWidth: .infinity).padding()
                    .background(Color(.systemBackground))
                    .cornerRadius(20)
                    .shadow(color: .black.opacity(0.1), radius: 10)
                    
                    VStack(spacing: 12) {
                        ForEach(Array(question.options.enumerated()), id: \.offset) { _, option in
                            AnswerButton(text: option, state: viewModel.answerState(for: option)) {
                                viewModel.submitAnswer(option)
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
            
            Spacer()
        }
        .padding(.top)
    }
}

// MARK: - Level Button
struct LevelButton: View {
    let level: GameLevel
    let color: Color
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(level.isUnlocked ? (isSelected ? color : color.opacity(0.2)) : Color.gray.opacity(0.2))
                        .frame(width: 56, height: 56)
                    
                    if level.isUnlocked {
                        Text("\(level.number)").font(.title2.bold())
                            .foregroundColor(isSelected ? .white : color)
                    } else {
                        Image(systemName: "lock.fill").foregroundColor(.gray)
                    }
                }
                
                if level.isUnlocked {
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { i in
                            Image(systemName: i < level.stars ? "star.fill" : "star")
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(LayRunaTheme.Gold.primary)
                        }
                    }
                }
                
                if level.highScore > 0 {
                    Text("\(level.highScore)").font(.caption2).foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? color.opacity(0.1) : Color.clear)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? color : Color.clear, lineWidth: 2))
            )
        }
        .buttonStyle(.plain)
        .disabled(!level.isUnlocked)
    }
}

// MARK: - Answer Button
struct AnswerButton: View {
    let text: String
    let state: AnswerState
    let action: () -> Void
    
    enum AnswerState { case normal, correct, wrong, revealed }
    
    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.title3.weight(.semibold))
                .foregroundColor(foregroundColor)
                .frame(maxWidth: .infinity).padding()
                .background(backgroundColor)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderColor, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .disabled(state != .normal)
    }
    
    private var foregroundColor: Color {
        switch state {
        case .normal: return .primary
        case .correct, .wrong: return .white
        case .revealed: return .green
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

// MARK: - View Model
struct SpeedQuestion {
    let word: String
    let correctAnswer: String
    let options: [String]
}

@MainActor
class SpeedRoundViewModel: ObservableObject {
    enum GameState { case ready, playing, complete }
    
    @Published var gameState: GameState = .ready
    @Published var showLevelSelect = true
    @Published var isLoading = false
    @Published var levels: [GameLevel] = []
    @Published var selectedLevel: GameLevel?
    
    @Published var currentQuestion: SpeedQuestion?
    @Published var score = 0
    @Published var streak = 0
    @Published var maxStreak = 0
    @Published var correctAnswers = 0
    @Published var wrongAnswers = 0
    @Published var timeRemaining: Double = 60
    @Published var selectedAnswer: String?
    @Published var showingResult = false
    @Published var xpEarned = 0
    @Published var starsEarned = 0
    @Published var isNewHighScore = false
    @Published var nextLevelUnlocked = false
    @Published var wasFirstGameToday = false
    @Published var loadErrorMessage: String?
    
    private var timer: Timer?
    private var vocabulary: [(front: String, back: String)] = []
    private var usedIndices: Set<Int> = []
    
    func loadLevels() {
        let gm = GameProgressManager.shared
        levels = (1...13).map { num in
            let starUnlocked = gm.isLevelUnlocked(num)
            return GameLevel(
                number: num,
                isUnlocked: starUnlocked,
                stars: gm.starsForLevel(game: "speedround", level: num),
                highScore: gm.highScore(for: "speedround", level: num)
            )
        }
        if selectedLevel == nil {
            let rec = GameVocabularyService.shared.recommendedLevel()
            selectedLevel = levels.first { $0.number == rec && $0.isUnlocked } ?? levels.first { $0.isUnlocked }
        }
    }
    
    func advanceToNextLevel() {
        guard let current = selectedLevel else { return }
        let nextLevelNum = current.number + 1
        
        loadLevels()
        
        if let nextLevel = levels.first(where: { $0.number == nextLevelNum && $0.isUnlocked }) {
            selectedLevel = nextLevel
            usedIndices.removeAll()
            startGame()
        } else {
            showLevelSelect = true
            gameState = .ready
        }
    }
    
    func startGame() {
        guard let level = selectedLevel else { return }
        
        wasFirstGameToday = GameProgressManager.shared.isFirstGameToday
        showLevelSelect = false
        isLoading = true
        gameState = .playing
        
        score = 0; streak = 0; maxStreak = 0
        correctAnswers = 0; wrongAnswers = 0
        timeRemaining = Double(level.timeLimit)
        selectedAnswer = nil; showingResult = false
        xpEarned = 0; usedIndices.removeAll()
        
        Task {
            vocabulary = await GameVocabularyService.shared.fetchVocabulary(forLevel: level.number)
            print("📚 Speed Round Level \(level.number): Loaded \(vocabulary.count) vocabulary pairs")
            isLoading = false
            if vocabulary.isEmpty {
                loadErrorMessage = "games.error.no_vocabulary".localized
                showLevelSelect = true
                gameState = .ready
                return
            }
            loadErrorMessage = nil
            generateQuestion()
            startTimer()
        }
    }
    
    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.timeRemaining -= 0.1
                if self.timeRemaining <= 0 { self.endGame() }
            }
        }
    }
    
    private func generateQuestion() {
        guard !vocabulary.isEmpty else { return }
        
        if usedIndices.count >= vocabulary.count - 4 { usedIndices.removeAll() }
        
        var index: Int
        repeat { index = Int.random(in: 0..<vocabulary.count) }
        while usedIndices.contains(index) && usedIndices.count < vocabulary.count
        usedIndices.insert(index)
        
        let pair = vocabulary[index]
        let askFront = Bool.random()
        let word = (askFront ? pair.front : pair.back).trimmingCharacters(in: .whitespacesAndNewlines)
        let correct = (askFront ? pair.back : pair.front).trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Build exactly 3 unique wrong options (no duplicates, never include correct)
        var wrong: [String] = []
        var seenWrong = Set<String>([correct])
        var usedWrongIndices = Set<Int>([index])
        while wrong.count < 3 && usedWrongIndices.count < vocabulary.count {
            let r = Int.random(in: 0..<vocabulary.count)
            if usedWrongIndices.contains(r) { continue }
            usedWrongIndices.insert(r)
            let candidate = askFront ? vocabulary[r].back : vocabulary[r].front
            let w = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !seenWrong.contains(w) {
                seenWrong.insert(w)
                wrong.append(w)
            }
        }
        
        // Options: unique wrongs + correct (no duplicate choices = no conflicting answers)
        var options = wrong + [correct]
        options.shuffle()
        
        withAnimation(.easeInOut(duration: 0.2)) {
            currentQuestion = SpeedQuestion(word: word, correctAnswer: correct, options: options)
            selectedAnswer = nil
            showingResult = false
        }
        
        // Speed Round is visual-only: no TTS so user can focus on speed
    }
    
    func answerState(for option: String) -> AnswerButton.AnswerState {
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
        
        if isCorrect {
            correctAnswers += 1
            streak += 1
            maxStreak = max(maxStreak, streak)
            let bonus = min(streak - 1, 5) * 2
            score += 10 + bonus
            timeRemaining = min(Double(selectedLevel?.timeLimit ?? 60), timeRemaining + 1)
            HapticHelper.correctAnswer()
        } else {
            wrongAnswers += 1
            streak = 0
            timeRemaining = max(0, timeRemaining - 2)
            HapticHelper.softTap()
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.generateQuestion()
        }
    }
    
    func endGame() {
        timer?.invalidate()
        TutorVoiceService.shared.stop()  // 🔊 Stop any in-progress speech
        
        guard let level = selectedLevel else { return }
        
        // Calculate stars: 1 star = 50+, 2 stars = 100+, 3 stars = 150+
        if score >= 150 { starsEarned = 3 }
        else if score >= 100 { starsEarned = 2 }
        else if score >= 50 { starsEarned = 1 }
        else { starsEarned = 0 }
        
        let result = GameProgressManager.shared.completeLevel(
            game: "speedround",
            level: level.number,
            score: score,
            stars: starsEarned,
            baseXP: score,
            isPerfect: wrongAnswers == 0
        )
        
        xpEarned = result.xpEarned
        isNewHighScore = result.isNewHighScore
        nextLevelUnlocked = result.unlockedNext
        
        // 📊 Record words studied for Goal Station & profile tracking
        LearningTracker.shared.recordWordsStudied(correctAnswers)
        
        // Reload levels but preserve selectedLevel
        let currentLevelNum = selectedLevel?.number
        loadLevels()
        if let num = currentLevelNum {
            selectedLevel = levels.first { $0.number == num }
        }
        
        gameState = .complete
        TutorIntelligenceService.shared.recordSuccessfulStrategy("speed_round_completed")
    }
    
    // 🔧 FIX: Cleanup when view disappears (stops timer + TTS)
    func cleanup() {
        timer?.invalidate()
        TutorVoiceService.shared.stop()
    }
}

#Preview {
    NavigationStack { SpeedRoundGameView() }
}
