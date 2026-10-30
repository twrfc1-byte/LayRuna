//
//  AlphabetGameView.swift
//  LayRuna
//
//  Sound-out-the-alphabet game: user says each letter, gets a point when correct.
//  Levels get faster (less time per letter). Recording is on during each turn.
//

import SwiftUI
import Combine

// MARK: - Alphabet by Language

struct AlphabetProvider {
    /// Letters for the target language (e.g. Spanish 27 including ñ).
    static func letters(for languageCode: String) -> [String] {
        let code = String(languageCode.prefix(2)).lowercased()
        switch code {
        case "es":
            return ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "ñ", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"]
        case "ca":
            return ["a", "b", "c", "ç", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"]
        case "en", "fr", "de", "it", "pt", "nl", "pl", "ru", "tr", "ar", "he", "ja", "ko", "zh", "th", "vi", "id", "hi", "sv", "da", "no", "fi", "uk", "cs", "el", "ro", "hu":
            return (code == "ja" || code == "ko" || code == "zh" || code == "ar" || code == "he")
                ? []  // Non-Latin: could add later; fallback to English
                : Array("abcdefghijklmnopqrstuvwxyz").map { String($0) }
        default:
            return Array("abcdefghijklmnopqrstuvwxyz").map { String($0) }
        }
    }
}

// MARK: - Level Config

struct AlphabetLevelConfig {
    let number: Int
    let letterCount: Int
    let timePerLetter: TimeInterval
    let isUnlocked: Bool
    let highScore: Int
}

// MARK: - View Model

@MainActor
final class AlphabetGameViewModel: ObservableObject {
    enum GameState { case levelSelect, playing, complete }
    
    @Published var gameState: GameState = .levelSelect
    @Published var levels: [AlphabetLevelConfig] = []
    @Published var selectedLevel: AlphabetLevelConfig?
    @Published var currentLetterIndex: Int = 0
    @Published var lettersToPlay: [String] = []
    @Published var score: Int = 0
    @Published var timeRemaining: TimeInterval = 0
    @Published var isRecording: Bool = false
    @Published var isProcessing: Bool = false
    @Published var feedbackMessage: String? = nil
    @Published var showMicPermissionAlert: Bool = false
    @Published var xpEarned: Int = 0
    @Published var starsEarned: Int = 0
    @Published var isNewHighScore: Bool = false
    @Published var nextLevelUnlocked: Bool = false
    @Published var wasFirstGameToday: Bool = false
    
    private var timer: Timer?
    private var letterStartTime: Date?
    private let gameManager = GameProgressManager.shared
    private let targetLanguageCode: String
    
    init() {
        let raw = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
        targetLanguageCode = String(raw.prefix(2)).lowercased()
    }
    
    var currentLetter: String? {
        guard currentLetterIndex < lettersToPlay.count else { return nil }
        return lettersToPlay[currentLetterIndex]
    }
    
    var totalLetters: Int { lettersToPlay.count }
    
    func loadLevels() {
        var allLetters = AlphabetProvider.letters(for: targetLanguageCode)
        if allLetters.isEmpty {
            allLetters = Array("abcdefghijklmnopqrstuvwxyz").map { String($0) }
        }
        let maxLetters = allLetters.count
        levels = (1...5).map { n in
            let count = n == 1 ? min(8, maxLetters) : (n == 2 ? min(12, maxLetters) : (n == 3 ? min(18, maxLetters) : (n == 4 ? min(24, maxLetters) : maxLetters)))
            return AlphabetLevelConfig(
                number: n,
                letterCount: count,
                timePerLetter: 6.0 - Double(n - 1) * 0.6,
                isUnlocked: n == 1 || gameManager.isLevelUnlocked(n),
                highScore: gameManager.highScore(for: "alphabet", level: n)
            )
        }
    }
    
    func startGame() {
        guard let level = selectedLevel else { return }
        var allLetters = AlphabetProvider.letters(for: targetLanguageCode)
        if allLetters.isEmpty {
            allLetters = Array("abcdefghijklmnopqrstuvwxyz").map { String($0) }
        }
        lettersToPlay = Array(allLetters.shuffled().prefix(level.letterCount))
        currentLetterIndex = 0
        score = 0
        timeRemaining = level.timePerLetter
        gameState = .playing
        feedbackMessage = nil
        startTurn()
    }
    
    private func startTurn() {
        guard currentLetterIndex < lettersToPlay.count else {
            endGame()
            return
        }
        timeRemaining = selectedLevel?.timePerLetter ?? 5
        letterStartTime = Date()
        feedbackMessage = nil
        startTimer()
        startRecording()
    }
    
    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let start = self.letterStartTime else { return }
                let elapsed = Date().timeIntervalSince(start)
                let limit = self.selectedLevel?.timePerLetter ?? 5
                self.timeRemaining = max(0, limit - elapsed)
                if self.timeRemaining <= 0 {
                    self.timer?.invalidate()
                    self.timer = nil
                    self.submitAnswer()
                }
            }
        }
        RunLoop.current.add(timer!, forMode: .common)
    }
    
    /// Opens the mic for this letter (AudioEngine hands-free turn). The turn ends on silence, on
    /// "I said it", or when time runs out — then it is recognised by SpeechService.
    func startRecording() {
        let turn = currentLetterIndex
        isRecording = true
        Task {
            let outcome: Result<Utterance, Error>
            do { outcome = .success(try await LearnerTurn.shared.listen(waitForSpeech: 60)) } catch { outcome = .failure(error) }
            guard turn == currentLetterIndex, gameState == .playing else { return }
            isRecording = false
            if case .failure(let error) = outcome {
                if error is CancellationError { return }
                if case AudioEngineError.microphoneDenied = error {
                    timer?.invalidate()
                    timer = nil
                    showMicPermissionAlert = true
                    feedbackMessage = "alphabet.mic_error".localized
                    return
                }
            }
            timer?.invalidate()
            timer = nil
            isProcessing = true
            feedbackMessage = "alphabet.checking".localized
            await evaluateAndAdvance(outcome)
        }
    }
    
    /// User taps "I said it" or time runs out – end the turn and evaluate.
    func submitAnswer() {
        guard !isProcessing else { return }
        if LearnerTurn.shared.isActive {
            LearnerTurn.shared.end()   // the listening task evaluates what was said
        } else if !isRecording {
            // Mic wasn't open (e.g. permission was just granted in Settings): open it now.
            if timer == nil { letterStartTime = Date(); startTimer() }
            startRecording()
        }
    }
    
    private func evaluateAndAdvance(_ outcome: Result<Utterance, Error>) async {
        defer { isProcessing = false }
        guard let letter = currentLetter else { return }
        
        let transcribed: String
        do {
            // No reference: the expected letter never primes recognition.
            transcribed = try await SpeechService.shared.recognize(try outcome.get(), locale: UserSession.shared.targetLanguage.code).text
        } catch SpeechError.nothingHeard {
            feedbackMessage = "alphabet.hear_you".localized
            currentLetterIndex += 1
            try? await Task.sleep(nanoseconds: 800_000_000)
            feedbackMessage = nil
            if currentLetterIndex < lettersToPlay.count {
                startTurn()
            } else {
                endGame()
            }
            return
        } catch {
            // Speech service unreachable: say so and replay the same letter (no score either way).
            feedbackMessage = LearnerTurn.message(for: error)
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            feedbackMessage = nil
            if gameState == .playing { startTurn() }
            return
        }
        
        let correct = isMatch(transcribed: transcribed, expectedLetter: letter)
        if correct {
            score += 1
            feedbackMessage = "alphabet.correct".localized
            HapticHelper.correctAnswer()
        } else {
            feedbackMessage = "alphabet.try_next".localized
        }
        currentLetterIndex += 1
        
        try? await Task.sleep(nanoseconds: 600_000_000)
        
        feedbackMessage = nil
        if currentLetterIndex < lettersToPlay.count {
            startTurn()
        } else {
            endGame()
        }
    }
    
    private func isMatch(transcribed: String, expectedLetter: String) -> Bool {
        let t = transcribed.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let e = expectedLetter.lowercased()
        if t.isEmpty { return false }
        if t == e { return true }
        if t.prefix(1) == e { return true }
        if t.contains(e) && t.count <= 3 { return true }
        if e == "ñ" && (t.contains("ñ") || t.contains("ni") || t.contains("ny")) { return true }
        return false
    }
    
    private func endGame() {
        guard let level = selectedLevel else { return }
        let total = lettersToPlay.count
        let pct = total > 0 ? Double(score) / Double(total) : 0
        starsEarned = pct >= 0.9 ? 3 : (pct >= 0.7 ? 2 : (pct >= 0.5 ? 1 : 0))
        let baseXP = 5 + level.number * 2
        let (xp, isNew, unlocked) = gameManager.completeLevel(
            game: "alphabet",
            level: level.number,
            score: score,
            stars: starsEarned,
            baseXP: baseXP,
            isPerfect: starsEarned == 3
        )
        xpEarned = xp
        isNewHighScore = isNew
        nextLevelUnlocked = unlocked
        wasFirstGameToday = gameManager.isFirstGameToday
        gameState = .complete
    }
    
    func endGameEarly() {
        timer?.invalidate()
        timer = nil
        LearnerTurn.shared.cancel()
        isRecording = false
        endGame()
    }
    
    func advanceToNextLevel() {
        guard let level = selectedLevel else { return }
        selectedLevel = levels.first { $0.number == level.number + 1 }
        gameState = .levelSelect
        loadLevels()
    }
    
    func cleanup() {
        timer?.invalidate()
        timer = nil
        LearnerTurn.shared.cancel()
        isRecording = false
    }
}

// MARK: - View

struct AlphabetGameView: View {
    @StateObject private var viewModel = AlphabetGameViewModel()
    @ObservedObject private var gameManager = GameProgressManager.shared
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.teal.opacity(0.2), Color.cyan.opacity(0.15)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            VStack(spacing: 0) {
                if viewModel.gameState == .levelSelect {
                    levelSelectView
                } else if viewModel.gameState == .playing {
                    playingView
                } else if viewModel.gameState == .complete {
                    LevelCompleteView(
                        level: viewModel.selectedLevel?.number ?? 1,
                        score: viewModel.score,
                        xpEarned: viewModel.xpEarned,
                        stars: viewModel.starsEarned,
                        isNewHighScore: viewModel.isNewHighScore,
                        isPerfect: viewModel.starsEarned == 3,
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
        .navigationTitle("games.alphabet".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.gameState == .playing {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("button.end".localized) { viewModel.endGameEarly() }
                }
            }
        }
        .onAppear { viewModel.loadLevels() }
        .onDisappear { viewModel.cleanup() }
        .alert("alphabet.mic_required".localized, isPresented: $viewModel.showMicPermissionAlert) {
            Button("common.ok".localized) { }
        } message: {
            Text("alphabet.mic_message".localized)
        }
    }
    
    private var levelSelectView: some View {
        ScrollView {
            VStack(spacing: 16) {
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
                    Circle()
                        .fill(LinearGradient(colors: [.teal, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 72, height: 72)
                    Image(systemName: "character.bubble.fill")
                        .font(.system(size: 32))
                        .foregroundColor(.white)
                }
                .shadow(color: .teal.opacity(0.5), radius: 10)
                
                Text("games.alphabet".localized)
                    .font(.title2)
                    .fontWeight(.bold)
                Text("games.alphabet_subtitle".localized)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(viewModel.levels, id: \.number) { level in
                        AlphabetLevelButton(
                            level: level,
                            isSelected: viewModel.selectedLevel?.number == level.number
                        ) {
                            if level.isUnlocked { viewModel.selectedLevel = level }
                        }
                    }
                }
                .padding(.horizontal)
                
                if let level = viewModel.selectedLevel {
                    HStack(spacing: 8) {
                        Text("games.level".localized.replacingOccurrences(of: "{level}", with: "\(level.number)"))
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Text("•")
                            .foregroundColor(.secondary)
                        Text("alphabet.letters_count".localized.replacingOccurrences(of: "{count}", with: "\(level.letterCount)"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text("•")
                            .foregroundColor(.secondary)
                        Text("alphabet.seconds_per_letter".localized.replacingOccurrences(of: "{sec}", with: String(format: "%.1f", level.timePerLetter)))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Button { viewModel.startGame() } label: {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("games.start_level".localized.replacingOccurrences(of: "{level}", with: "\(viewModel.selectedLevel?.number ?? 1)"))
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(LinearGradient(colors: [.teal, .cyan], startPoint: .leading, endPoint: .trailing))
                    .cornerRadius(14)
                }
                .disabled(viewModel.selectedLevel == nil)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .padding(.vertical, 16)
        }
    }
    
    private var playingView: some View {
        VStack(spacing: 24) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill")
                        .foregroundColor(.yellow)
                    Text("\(viewModel.score)/\(viewModel.totalLetters)")
                        .font(.title3.bold())
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "clock.fill")
                        .foregroundColor(viewModel.timeRemaining <= 2 ? .red : .teal)
                    Text(String(format: "%.1f", viewModel.timeRemaining))
                        .font(.title3.bold())
                        .foregroundColor(viewModel.timeRemaining <= 2 ? .red : .primary)
                }
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 8)
            .padding(.horizontal)
            
            Text("alphabet.say_this_letter".localized)
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Text(viewModel.currentLetter ?? "")
                .font(.system(size: 120, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [.teal, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                .contentTransition(.numericText())
            
            if let msg = viewModel.feedbackMessage {
                Text(msg)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            
            Spacer()
            
            Button {
                viewModel.submitAnswer()
            } label: {
                HStack(spacing: 12) {
                    if viewModel.isProcessing {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: viewModel.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                            .font(.system(size: 32))
                        Text(viewModel.isRecording ? "alphabet.i_said_it".localized : "alphabet.tap_to_speak".localized)
                            .font(.headline)
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(viewModel.isRecording ? Color.red.opacity(0.9) : Color.teal)
                )
            }
            .disabled(viewModel.isProcessing)
            .padding(.horizontal, 32)
            .padding(.bottom, 40)
        }
        .padding(.top, 8)
    }
}

// MARK: - Level Button

private struct AlphabetLevelButton: View {
    let level: AlphabetLevelConfig
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text("\(level.number)")
                    .font(.title2.bold())
                    .foregroundColor(isSelected ? .white : (level.isUnlocked ? .teal : .gray))
                if level.highScore > 0 {
                    Text("\(level.highScore)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.teal : (level.isUnlocked ? Color.teal.opacity(0.15) : Color.gray.opacity(0.1)))
            )
        }
        .buttonStyle(.plain)
        .disabled(!level.isUnlocked)
    }
}

#Preview {
    NavigationStack {
        AlphabetGameView()
    }
}
