//
//  NumbersGameView.swift
//  LayRuna
//
//  Numbers game: learn to say and spell numbers. Levels 1–6 (1–10, 20s, 30–99, 100s, 200–999, 1000+).
//  Mix of "say" (numeric only, user speaks the word) and "spell" (numeric only, user types the spelling).
//  Each play uses a new random set of numbers from the level range.
//

import SwiftUI
import Combine

// MARK: - Level Ranges

struct NumbersLevelRanges {
    /// (min, max) for each level. Level 1: 1–10, 2: 20–29, 3: 30–99, 4: 100–199, 5: 200–999, 6: 1000+
    static func range(for level: Int) -> (Int, Int) {
        switch level {
        case 1: return (1, 10)
        case 2: return (20, 29)
        case 3: return (30, 99)
        case 4: return (100, 199)
        case 5: return (200, 999)
        case 6: return (1000, 1999)
        default: return (1, 10)
        }
    }
    
    static func questionCount(for level: Int) -> Int {
        switch level {
        case 1, 2: return 10
        case 3, 4, 5: return 12
        case 6: return 10
        default: return 10
        }
    }
}

// MARK: - Number Words (Spelled) by Language

struct NumbersProvider {
    /// Spelled form of the number in the target language (e.g. "cuarenta y dos" for 42 in Spanish).
    static func spelled(for number: Int, languageCode: String) -> String {
        let code = String(languageCode.prefix(2)).lowercased()
        switch code {
        case "es": return spelledSpanish(number)
        case "en": return spelledEnglish(number)
        default: return spelledSpanish(number)
        }
    }
    
    private static func spelledSpanish(_ n: Int) -> String {
        let n = abs(n)
        if n == 0 { return "cero" }
        if n <= 15 {
            let list = ["", "uno", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez",
                       "once", "doce", "trece", "catorce", "quince"]
            return list[n]
        }
        if n <= 19 {
            let list = [16: "dieciséis", 17: "diecisiete", 18: "dieciocho", 19: "diecinueve"]
            return list[n] ?? "dieci" + spelledSpanish(n - 10)
        }
        if n < 30 {
            if n == 20 { return "veinte" }
            let list = [21: "veintiuno", 22: "veintidós", 23: "veintitrés", 24: "veinticuatro", 25: "veinticinco",
                       26: "veintiséis", 27: "veintisiete", 28: "veintiocho", 29: "veintinueve"]
            return list[n] ?? "veinti" + spelledSpanish(n - 20)
        }
        if n < 100 {
            let tens = [30: "treinta", 40: "cuarenta", 50: "cincuenta", 60: "sesenta", 70: "setenta", 80: "ochenta", 90: "noventa"]
            let t = (n / 10) * 10
            let u = n % 10
            let tenStr = tens[t] ?? "treinta"
            if u == 0 { return tenStr }
            return tenStr + " y " + spelledSpanish(u)
        }
        if n < 200 {
            if n == 100 { return "cien" }
            return "ciento " + spelledSpanish(n - 100)
        }
        if n < 1000 {
            let hundreds = [2: "doscientos", 3: "trescientos", 4: "cuatrocientos", 5: "quinientos", 6: "seiscientos", 7: "setecientos", 8: "ochocientos", 9: "novecientos"]
            let h = n / 100
            let rest = n % 100
            let hStr = h == 1 ? "ciento" : (hundreds[h] ?? "ciento")
            if rest == 0 { return hStr }
            return hStr + " " + spelledSpanish(rest)
        }
        if n < 2000 {
            if n == 1000 { return "mil" }
            return "mil " + spelledSpanish(n - 1000)
        }
        let thousands = n / 1000
        let rest = n % 1000
        if rest == 0 { return spelledSpanish(thousands) + " mil" }
        return spelledSpanish(thousands) + " mil " + spelledSpanish(rest)
    }
    
    private static func spelledEnglish(_ n: Int) -> String {
        let n = abs(n)
        if n == 0 { return "zero" }
        if n <= 19 {
            let list = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                       "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
            return list[n]
        }
        if n < 100 {
            let tens = [2: "twenty", 3: "thirty", 4: "forty", 5: "fifty", 6: "sixty", 7: "seventy", 8: "eighty", 9: "ninety"]
            let t = n / 10
            let u = n % 10
            let tenStr = tens[t] ?? "twenty"
            if u == 0 { return tenStr }
            return tenStr + "-" + spelledEnglish(u)
        }
        if n < 1000 {
            let h = n / 100
            let rest = n % 100
            let hStr = spelledEnglish(h) + " hundred"
            if rest == 0 { return hStr }
            return hStr + " " + spelledEnglish(rest)
        }
        if n < 1000000 {
            let th = n / 1000
            let rest = n % 1000
            let thStr = spelledEnglish(th) + " thousand"
            if rest == 0 { return thStr }
            return thStr + " " + spelledEnglish(rest)
        }
        return "\(n)"
    }
    
    /// Normalize typed spelling for comparison (lowercase, trim, collapse spaces, strip common punctuation).
    static func normalizeSpelledInput(_ s: String) -> String {
        let lower = s.lowercased()
            .folding(options: .diacriticInsensitive, locale: .current)
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "–", with: " ")
        let parts = lower
            .components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }
}

// MARK: - Question Model

enum NumbersQuestionType {
    case say   // Show number only, user speaks the word (no spelling hint)
    case spell // Show number only, user types the spelling
}

struct NumbersQuestion: Identifiable {
    let id = UUID()
    let number: Int
    let type: NumbersQuestionType
    let spelled: String
}

// MARK: - Level Config

struct NumbersLevelConfig {
    let number: Int
    let rangeDescription: String
    let isUnlocked: Bool
    let highScore: Int
}

// MARK: - View Model

@MainActor
final class NumbersGameViewModel: ObservableObject {
    enum GameState { case levelSelect, playing, complete }
    
    @Published var gameState: GameState = .levelSelect
    @Published var levels: [NumbersLevelConfig] = []
    @Published var selectedLevel: NumbersLevelConfig?
    @Published var questions: [NumbersQuestion] = []
    @Published var currentIndex: Int = 0
    @Published var score: Int = 0
    @Published var isRecording: Bool = false
    @Published var isProcessing: Bool = false
    @Published var feedbackMessage: String? = nil
    @Published var spellInput: String = ""
    @Published var showMicPermissionAlert: Bool = false
    @Published var xpEarned: Int = 0
    @Published var starsEarned: Int = 0
    @Published var isNewHighScore: Bool = false
    @Published var nextLevelUnlocked: Bool = false
    @Published var wasFirstGameToday: Bool = false
    
    private let gameManager = GameProgressManager.shared
    private let targetLanguageCode: String
    
    init() {
        let raw = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
        targetLanguageCode = String(raw.prefix(2)).lowercased()
    }
    
    var currentQuestion: NumbersQuestion? {
        guard currentIndex < questions.count else { return nil }
        return questions[currentIndex]
    }
    
    var totalQuestions: Int { questions.count }
    
    func loadLevels() {
        let rangeLabels = [
            1: "numbers.level1_range".localized,
            2: "numbers.level2_range".localized,
            3: "numbers.level3_range".localized,
            4: "numbers.level4_range".localized,
            5: "numbers.level5_range".localized,
            6: "numbers.level6_range".localized
        ]
        levels = (1...6).map { n in
            NumbersLevelConfig(
                number: n,
                rangeDescription: rangeLabels[n] ?? "\(n)",
                isUnlocked: n == 1 || gameManager.isLevelUnlocked(n),
                highScore: gameManager.highScore(for: "numbers", level: n)
            )
        }
    }
    
    func startGame() {
        guard let level = selectedLevel else { return }
        let (minN, maxN) = NumbersLevelRanges.range(for: level.number)
        let count = NumbersLevelRanges.questionCount(for: level.number)
        var numbers: [Int] = []
        while numbers.count < count {
            let r = Int.random(in: minN...maxN)
            if !numbers.contains(r) { numbers.append(r) }
        }
        questions = numbers.map { num in
            let type: NumbersQuestionType = Bool.random() ? .say : .spell
            let spelled = NumbersProvider.spelled(for: num, languageCode: targetLanguageCode)
            return NumbersQuestion(number: num, type: type, spelled: spelled)
        }
        currentIndex = 0
        score = 0
        spellInput = ""
        gameState = .playing
        feedbackMessage = nil
    }
    
    /// Tap to say: opens the mic (AudioEngine hands-free turn). The turn ends on silence or on
    /// "I said it", then SpeechService recognises it.
    func startRecording() {
        guard !isRecording, !isProcessing else { return }
        let question = currentIndex
        isRecording = true
        feedbackMessage = nil
        Task {
            let outcome: Result<Utterance, Error>
            do { outcome = .success(try await LearnerTurn.shared.listen()) } catch { outcome = .failure(error) }
            guard question == currentIndex, gameState == .playing else { return }
            isRecording = false
            if case .failure(let error) = outcome {
                if error is CancellationError { return }
                if case AudioEngineError.microphoneDenied = error {
                    showMicPermissionAlert = true
                    feedbackMessage = "numbers.mic_error".localized
                    return
                }
            }
            isProcessing = true
            feedbackMessage = "numbers.checking".localized
            await evaluateSpokenAndAdvance(outcome)
        }
    }
    
    func submitSpokenAnswer() {
        guard isRecording else { return }
        LearnerTurn.shared.end()   // the listening task evaluates what was said
    }
    
    private func evaluateSpokenAndAdvance(_ outcome: Result<Utterance, Error>) async {
        defer { isProcessing = false }
        guard let q = currentQuestion, q.type == .say else { return }
        let transcribed: String
        do {
            // No hint: the expected number never primes recognition.
            transcribed = try await SpeechService.shared.recognize(try outcome.get(), locale: UserSession.shared.targetLanguage.code).text
        } catch {
            // Didn't catch it / connection lost: say so and let them try the same number again.
            feedbackMessage = LearnerTurn.message(for: error)
            return
        }
        let match = isSpokenMatch(transcribed: transcribed, expected: q.spelled, number: q.number)
        if !match {
            print("🔢 Numbers (say): no match — heard: \"\(transcribed)\" | expected: \"\(q.spelled)\" (\(q.number))")
        }
        if match {
            score += 1
            feedbackMessage = "numbers.correct".localized
            HapticHelper.correctAnswer()
        } else {
            feedbackMessage = "numbers.try_next".localized
        }
        advanceToNext()
    }
    
    /// Normalize speech text for comparison (accents, punctuation; hyphens → space).
    private func normalizeNumberSpeech(_ raw: String) -> String {
        var s = raw.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: targetLanguageCode))
        s = s.map { ch -> Character in
            if ch == "-" || ch == "–" || ch == "," || ch == "." || ch == "!" || ch == "?" { return " " }
            return ch
        }.reduce("") { $0 + String($1) }
        return s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func isSpokenMatch(transcribed: String, expected: String, number: Int) -> Bool {
        let t = normalizeNumberSpeech(transcribed)
        let e = normalizeNumberSpeech(expected)
        if t.isEmpty { return false }
        if t == e || t.contains(e) || e.contains(t) { return true }
        
        // Whisper often returns digits ("42") when it hears number speech
        let digitRun = t.filter { $0.isNumber }
        if let asInt = Int(digitRun), asInt == number { return true }
        
        // Spanish "y" / English "and" between tens and ones — optional for scoring
        let skip: Set<String> = targetLanguageCode == "es" ? ["y"] : ["and"]
        let eTokens = e.split(separator: " ").map(String.init).filter { !$0.isEmpty && !skip.contains($0) }
        guard !eTokens.isEmpty else { return false }
        let allContentFound = eTokens.allSatisfy { token in
            let nt = normalizeNumberSpeech(token)
            return t.contains(nt) || t.split(separator: " ").contains(where: { normalizeNumberSpeech(String($0)) == nt })
        }
        if allContentFound { return true }
        
        let tWords = Set(t.split(separator: " ").map { normalizeNumberSpeech(String($0)) }.filter { !$0.isEmpty && !skip.contains($0) })
        let eWords = Set(eTokens.map { normalizeNumberSpeech($0) })
        guard !eWords.isEmpty else { return false }
        let hit = eWords.intersection(tWords).count
        return Double(hit) / Double(eWords.count) >= 0.55
    }
    
    func submitTypedSpelling() {
        guard let q = currentQuestion, q.type == .spell else { return }
        let typed = NumbersProvider.normalizeSpelledInput(spellInput)
        let answer = NumbersProvider.normalizeSpelledInput(q.spelled)
        let correct = !typed.isEmpty && (typed == answer || isCloseSpelledGuess(typed: typed, answer: answer))
        if correct {
            score += 1
            HapticHelper.correctAnswer()
            feedbackMessage = "numbers.correct".localized
        } else {
            feedbackMessage = "numbers.try_next".localized
        }
        spellInput = ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
            self?.feedbackMessage = nil
            self?.advanceToNext()
        }
    }
    
    private func advanceToNext() {
        currentIndex += 1
        feedbackMessage = nil
        spellInput = ""
        if currentIndex >= questions.count {
            endGame()
        }
    }
    
    private func endGame() {
        guard let level = selectedLevel else { return }
        let total = questions.count
        let pct = total > 0 ? Double(score) / Double(total) : 0
        starsEarned = pct >= 0.9 ? 3 : (pct >= 0.7 ? 2 : (pct >= 0.5 ? 1 : 0))
        let baseXP = 5 + level.number * 2
        let (xp, isNew, unlocked) = gameManager.completeLevel(
            game: "numbers",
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
        LearnerTurn.shared.cancel()
        isRecording = false
    }
    
    /// Allow one small typo on longer answers (keyboard learners).
    private func isCloseSpelledGuess(typed: String, answer: String) -> Bool {
        guard answer.count >= 6, typed.count >= 6 else { return false }
        let maxDist = max(1, answer.count / 8)
        return levenshteinDistance(typed, answer) <= maxDist
    }
    
    private func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
        let a = Array(s1)
        let b = Array(s2)
        var dp = (0...b.count).map { $0 }
        for i in 1...a.count {
            var prev = dp[0]
            dp[0] = i
            for j in 1...b.count {
                let temp = dp[j]
                if a[i - 1] == b[j - 1] {
                    dp[j] = prev
                } else {
                    dp[j] = min(prev + 1, min(dp[j] + 1, dp[j - 1] + 1))
                }
                prev = temp
            }
        }
        return dp[b.count]
    }
}

// MARK: - View

struct NumbersGameView: View {
    @StateObject private var viewModel = NumbersGameViewModel()
    @ObservedObject private var gameManager = GameProgressManager.shared
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.orange.opacity(0.2), Color.red.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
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
        .navigationTitle("games.numbers".localized)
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
        .alert("numbers.mic_required".localized, isPresented: $viewModel.showMicPermissionAlert) {
            Button("common.ok".localized) { }
        } message: {
            Text("numbers.mic_message".localized)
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
                        .fill(LinearGradient(colors: [.orange, .red], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 72, height: 72)
                    Image(systemName: "number.circle.fill")
                        .font(.system(size: 36))
                        .foregroundColor(.white)
                }
                .shadow(color: .orange.opacity(0.5), radius: 10)
                
                Text("games.numbers".localized)
                    .font(.title2)
                    .fontWeight(.bold)
                Text("games.numbers_subtitle".localized)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(viewModel.levels, id: \.number) { level in
                        NumbersLevelButton(level: level, isSelected: viewModel.selectedLevel?.number == level.number) {
                            if level.isUnlocked { viewModel.selectedLevel = level }
                        }
                    }
                }
                .padding(.horizontal)
                
                if let level = viewModel.selectedLevel {
                    Text(level.rangeDescription)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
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
                    .background(LinearGradient(colors: [.orange, .red], startPoint: .leading, endPoint: .trailing))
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
                    Image(systemName: "star.fill").foregroundColor(.yellow)
                    Text("\(viewModel.score)/\(viewModel.totalQuestions)")
                        .font(.title3.bold())
                }
                Spacer()
                Text("\(viewModel.currentIndex + 1)/\(viewModel.totalQuestions)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .padding(.horizontal)
            
            if let q = viewModel.currentQuestion {
                Text(q.type == .say ? "numbers.say_this_number".localized : "numbers.spell_this_number".localized)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                
                Text("\(q.number)")
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [.orange, .red], startPoint: .topLeading, endPoint: .bottomTrailing))
                
                if q.type == .say {
                    if let msg = viewModel.feedbackMessage {
                        Text(msg).font(.caption).foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    Button {
                        if viewModel.isRecording { viewModel.submitSpokenAnswer() }
                        else { viewModel.startRecording() }
                    } label: {
                        HStack(spacing: 12) {
                            if viewModel.isProcessing {
                                ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Image(systemName: viewModel.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                                    .font(.system(size: 28))
                                Text(viewModel.isRecording ? "numbers.i_said_it".localized : "numbers.tap_to_say".localized)
                                    .font(.headline)
                            }
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(RoundedRectangle(cornerRadius: 16).fill(viewModel.isRecording ? Color.red.opacity(0.9) : Color.orange))
                    }
                    .disabled(viewModel.isProcessing)
                } else {
                    Text("numbers.type_spelling_hint".localized)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    
                    if let msg = viewModel.feedbackMessage {
                        Text(msg).font(.caption).foregroundColor(.secondary)
                    }
                    
                    TextField("numbers.type_spelling_placeholder".localized, text: $viewModel.spellInput)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(false)
                        .padding(.horizontal, 24)
                        .submitLabel(.done)
                        .onSubmit { viewModel.submitTypedSpelling() }
                    
                    Button {
                        viewModel.submitTypedSpelling()
                    } label: {
                        Text("numbers.check_spelling".localized)
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange))
                    }
                    .padding(.horizontal, 24)
                    .disabled(viewModel.spellInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct NumbersLevelButton: View {
    let level: NumbersLevelConfig
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text("\(level.number)")
                    .font(.title2.bold())
                    .foregroundColor(isSelected ? .white : (level.isUnlocked ? .orange : .gray))
                if level.highScore > 0 {
                    Text("\(level.highScore)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 12).fill(isSelected ? Color.orange : (level.isUnlocked ? Color.orange.opacity(0.15) : Color.gray.opacity(0.1))))
        }
        .buttonStyle(.plain)
        .disabled(!level.isUnlocked)
    }
}

#Preview {
    NavigationStack { NumbersGameView() }
}
