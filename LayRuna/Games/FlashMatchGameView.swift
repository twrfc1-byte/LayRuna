//
//  FlashMatchGameView.swift
//  LayRuna
//
//  Memory matching game - find vocabulary pairs
//  NO LIVES - Mismatches are part of the game!
//  Score based on efficiency (fewer moves = better score)
//

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI
import Combine

struct FlashMatchGameView: View {
    @StateObject private var viewModel = FlashMatchViewModel()
    @ObservedObject var gameManager = GameProgressManager.shared
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.blue.opacity(0.15), Color.purple.opacity(0.1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                if let msg = viewModel.loadErrorMessage {
                    GameErrorView(
                        message: msg,
                        onRetry: { viewModel.retryLoad() },
                        onDismiss: { viewModel.dismissLoadError() }
                    )
                } else if viewModel.showLevelSelect {
                    levelSelectView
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
                        isPerfect: viewModel.moves == viewModel.totalPairs,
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
        .navigationTitle("nav.flash_match".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.gameState == .playing {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("button.quit".localized) { dismiss() }
                }
            }
        }
        .onAppear { viewModel.loadLevels() }
        .onDisappear {
            TutorVoiceService.shared.stop()
            LearningProfileService.shared.refresh()
        }
    }
    
    // MARK: - Level Select (compact so Start is visible without scrolling)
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
                    Circle()
                        .fill(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 72, height: 72)
                    Image(systemName: "square.grid.2x2.fill")
                        .font(LayRunaTheme.Typography.title(28))
                        .foregroundColor(LayRunaTheme.Purple.surface)
                }
                .shadow(color: .blue.opacity(0.5), radius: 10)
                
                VStack(spacing: 4) {
                    Text("games.flash_match".localized).font(.title2).fontWeight(.bold)
                    Text("games.match_pairs_fewer_moves_more_stars".localized).font(.caption).foregroundColor(.secondary)
                }
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(viewModel.levels) { level in
                        LevelButton(level: level, color: .blue, isSelected: viewModel.selectedLevel?.number == level.number) {
                            if level.isUnlocked { viewModel.selectedLevel = level }
                        }
                    }
                }
                .padding(.horizontal)
                
                if let level = viewModel.selectedLevel {
                    HStack(spacing: 8) {
                        Text("games.level".localized.replacingOccurrences(of: "{level}", with: "\(level.number)")).font(.subheadline.weight(.semibold))
                        Text("•").foregroundColor(.secondary)
                        Text("games.pairs_to_match".localized.replacingOccurrences(of: "{pairs}", with: "\(level.pairsCount)")).font(.caption).foregroundColor(.secondary)
                    }
                }
                
                Button { viewModel.startGame() } label: {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("games.start_level".localized.replacingOccurrences(of: "{level}", with: "\(viewModel.selectedLevel?.number ?? 1)"))
                    }
                    .font(.headline).foregroundColor(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(LinearGradient(colors: [.blue, .purple], startPoint: .leading, endPoint: .trailing))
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
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: viewModel.gridColumns)
        
        return VStack(spacing: 16) {
            // Stats
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("games.moves".localized).font(.caption).foregroundColor(.secondary)
                    Text("\(viewModel.moves)").font(.title3.bold()).foregroundColor(.blue)
                }
                
                Spacer()
                
                VStack(spacing: 2) {
                    Text("games.level".localized(with: ["level": "\(viewModel.selectedLevel?.number ?? 1)"])).font(.caption).foregroundColor(.purple)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    Text("games.matches".localized).font(.caption).foregroundColor(.secondary)
                    Text("\(viewModel.matchesFound)/\(viewModel.totalPairs)")
                        .font(.title3.bold()).foregroundColor(.green)
                }
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 8)
            .padding(.horizontal)
            
            // Efficiency hint
            Text("games.perfect_moves".localized.replacingOccurrences(of: "{moves}", with: "\(viewModel.totalPairs)"))
                .font(.caption)
                .foregroundColor(.secondary)
            
            // Card Grid
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(viewModel.cards) { card in
                    MatchCardView(
                        card: card,
                        isFlipped: viewModel.isCardFlipped(card),
                        isMatched: card.isMatched
                    ) {
                        withAnimation(.spring(response: 0.3)) {
                            viewModel.flipCard(card)
                        }
                    }
                }
            }
            .padding(.horizontal)
            
            Spacer()
        }
        .padding(.top)
    }
}

// MARK: - Match Card View
struct MatchCardView: View {
    let card: MatchCard
    let isFlipped: Bool
    let isMatched: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            ZStack {
                // Back
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        Image(systemName: "questionmark")
                            .font(.title3).foregroundColor(.white.opacity(0.5))
                    )
                    .opacity(isFlipped || isMatched ? 0 : 1)
                
                // Front
                RoundedRectangle(cornerRadius: 10)
                    .fill(isMatched ? Color.green.opacity(0.2) : Color(.systemBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(isMatched ? Color.green : Color.gray.opacity(0.3), lineWidth: 2)
                    )
                    .overlay(
                        VStack(spacing: 2) {
                            Text(card.text)
                                .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.semibold)
                                .multilineTextAlignment(.center)
                                .foregroundColor(isMatched ? .green : .primary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.6)
                            
                            if card.isTarget {
                                Text("games.text".localized).font(.caption2)
                            }
                        }
                        .padding(4)
                    )
                    .opacity(isFlipped || isMatched ? 1 : 0)
            }
            .frame(height: 65)
            .rotation3DEffect(.degrees(isFlipped || isMatched ? 0 : 180), axis: (x: 0, y: 1, z: 0))
        }
        .buttonStyle(.plain)
        .disabled(isMatched || isFlipped)
    }
}

// MARK: - Match Card Model
struct MatchCard: Identifiable, Equatable {
    let id: UUID
    let text: String
    let pairId: String
    let isTarget: Bool
    var isMatched = false
    
    static func == (lhs: MatchCard, rhs: MatchCard) -> Bool { lhs.id == rhs.id }
}

// MARK: - View Model
@MainActor
class FlashMatchViewModel: ObservableObject {
    enum GameState { case ready, playing, complete }
    
    @Published var gameState: GameState = .ready
    @Published var showLevelSelect = true
    @Published var isLoading = false
    @Published var levels: [GameLevel] = []
    @Published var selectedLevel: GameLevel?
    
    @Published var cards: [MatchCard] = []
    @Published var flippedCards: [MatchCard] = []
    @Published var moves = 0
    @Published var matchesFound = 0
    @Published var totalPairs = 6
    @Published var score = 0
    @Published var xpEarned = 0
    @Published var starsEarned = 0
    @Published var isNewHighScore = false
    @Published var nextLevelUnlocked = false
    @Published var wasFirstGameToday = false
    
    private var vocabulary: [(front: String, back: String)] = []
    private var usedPairsThisSession: Set<String> = []  // Track within session only

    /// Shown when vocabulary fails to load (network fallback failed). Retry = startGame().
    @Published var loadErrorMessage: String?
    
    var gridColumns: Int {
        totalPairs <= 6 ? 3 : 4
    }
    
    func loadLevels() {
        let gm = GameProgressManager.shared
        levels = (1...13).map { num in
            let starUnlocked = gm.isLevelUnlocked(num)
            return GameLevel(
                number: num,
                isUnlocked: starUnlocked,
                stars: gm.starsForLevel(game: "flashmatch", level: num),
                highScore: gm.highScore(for: "flashmatch", level: num)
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
        
        // Reload levels to get fresh unlock status
        loadLevels()
        
        // Find and select the next level
        if let nextLevel = levels.first(where: { $0.number == nextLevelNum && $0.isUnlocked }) {
            selectedLevel = nextLevel
            // Clear used pairs so new level gets fresh words
            usedPairsThisSession.removeAll()
            startGame()
        } else {
            // Next level not unlocked, go back to selection
            showLevelSelect = true
            gameState = .ready
        }
    }
    
    func startGame() {
        guard let level = selectedLevel else { return }
        
        wasFirstGameToday = GameProgressManager.shared.isFirstGameToday
        totalPairs = level.pairsCount
        showLevelSelect = false
        isLoading = true
        gameState = .playing
        
        moves = 0
        matchesFound = 0
        flippedCards = []
        score = 0
        xpEarned = 0
        
        Task {
            loadErrorMessage = nil
            vocabulary = await GameVocabularyService.shared.fetchVocabulary(forLevel: level.number)
            print("📚 Level \(level.number): Loaded \(vocabulary.count) vocabulary pairs")
            if vocabulary.isEmpty {
                loadErrorMessage = "games.error.load_failed".localized
            } else {
                setupCards()
            }
            isLoading = false
        }
    }

    func dismissLoadError() { loadErrorMessage = nil }
    func retryLoad() { loadErrorMessage = nil; startGame() }
    
    private func setupCards() {
        // Filter out pairs used this session to ensure variety
        var available = vocabulary.filter { pair in
            let pairKey = "\(pair.front)|\(pair.back)"
            return !usedPairsThisSession.contains(pairKey)
        }
        
        // If we've used most pairs, reset (but keep playing)
        if available.count < totalPairs {
            print("🔄 Resetting used pairs - not enough available")
            usedPairsThisSession.removeAll()
            available = vocabulary
        }
        
        // Shuffle and select pairs for this game
        let selected = Array(available.shuffled().prefix(totalPairs))
        
        // Mark these as used
        for pair in selected {
            usedPairsThisSession.insert("\(pair.front)|\(pair.back)")
        }
        
        print("🎴 Selected \(selected.count) pairs for this game")
        
        // Create card pairs
        var newCards: [MatchCard] = []
        for (i, pair) in selected.enumerated() {
            let pairId = "pair_\(i)"
            newCards.append(MatchCard(id: UUID(), text: pair.front, pairId: pairId, isTarget: false))
            newCards.append(MatchCard(id: UUID(), text: pair.back, pairId: pairId, isTarget: true))
        }
        cards = newCards.shuffled()
    }
    
    func isCardFlipped(_ card: MatchCard) -> Bool {
        flippedCards.contains(card)
    }
    
    func flipCard(_ card: MatchCard) {
        guard !card.isMatched, !flippedCards.contains(card), flippedCards.count < 2 else { return }
        
        flippedCards.append(card)
        
        // 🔊 Speak target-language words when flipped via ElevenLabs
        if card.isTarget {
            let targetLang = String((UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES").prefix(2))
            Task { await TutorVoiceService.shared.speak(card.text, language: targetLang) }
        }
        
        if flippedCards.count == 2 {
            moves += 1
            checkForMatch()
        }
    }
    
    private func checkForMatch() {
        guard flippedCards.count == 2 else { return }
        
        let card1 = flippedCards[0]
        let card2 = flippedCards[1]
        
        if card1.pairId == card2.pairId {
            // Match!
            matchesFound += 1
            
            if let i1 = cards.firstIndex(where: { $0.id == card1.id }) { cards[i1].isMatched = true }
            if let i2 = cards.firstIndex(where: { $0.id == card2.id }) { cards[i2].isMatched = true }
            
            flippedCards = []
            HapticHelper.correctAnswer()
            
            if matchesFound == totalPairs { completeGame() }
        } else {
            HapticHelper.softTap()
            // No match - flip back
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                withAnimation(.spring(response: 0.3)) {
                    self?.flippedCards = []
                }
            }
        }
    }
    
    private func completeGame() {
        guard let level = selectedLevel else { return }
        
        // Score based on efficiency
        let perfectMoves = totalPairs
        let extraMoves = max(0, moves - perfectMoves)
        score = max(10, 100 + (perfectMoves * 10) - (extraMoves * 5))
        
        // Stars based on efficiency
        let efficiency = Double(perfectMoves) / Double(moves)
        if efficiency >= 0.8 { starsEarned = 3 }
        else if efficiency >= 0.5 { starsEarned = 2 }
        else if efficiency >= 0.3 { starsEarned = 1 }
        else { starsEarned = 0 }
        
        let result = GameProgressManager.shared.completeLevel(
            game: "flashmatch",
            level: level.number,
            score: score,
            stars: starsEarned,
            baseXP: matchesFound * 15 + score / 2,
            isPerfect: moves == totalPairs
        )
        
        xpEarned = result.xpEarned
        isNewHighScore = result.isNewHighScore
        nextLevelUnlocked = result.unlockedNext
        
        // 📊 Record words studied for Goal Station & profile tracking
        LearningTracker.shared.recordWordsStudied(matchesFound)
        
        // Reload levels but don't change selectedLevel
        let currentLevelNum = selectedLevel?.number
        loadLevels()
        if let num = currentLevelNum {
            selectedLevel = levels.first { $0.number == num }
        }
        
        gameState = .complete
        TutorIntelligenceService.shared.recordSuccessfulStrategy("flash_match_completed")
    }
}

#Preview {
    NavigationStack { FlashMatchGameView() }
}
