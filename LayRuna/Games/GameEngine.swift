//
//  GameEngine.swift
//  LayRuna
//
//  Game engine with XP, levels, streaks, and vocabulary fetching
//  NO LIVES - progression based on star ratings instead
//

import Foundation
import SwiftUI
import Combine
import Supabase

// MARK: - Game Progress Manager (Singleton)

@MainActor
class GameProgressManager: ObservableObject {
    static let shared = GameProgressManager()
    
    // MARK: - Published State
    @Published var totalXP: Int = 0
    @Published var currentStreak: Int = 0  // Days in a row
    @Published var longestStreak: Int = 0
    @Published var lastPlayedDate: Date?
    @Published var gamesPlayedToday: Int = 0
    @Published var unlockedLevels: Set<Int> = [1]
    @Published var levelStars: [String: Int] = [:]  // "speedround_1": 3
    @Published var highScores: [String: Int] = [:]
    @Published var totalStars: Int = 0
    
    // MARK: - Constants
    static let starsToUnlock = 2  // Need 2+ stars to unlock next level
    static let dailyBonusMultiplier = 2.0
    static let perfectBonusMultiplier = 1.5
    
    private init() {
        loadProgress()
        checkStreak()
    }
    
    // MARK: - Streak System
    
    private func checkStreak() {
        guard let lastPlayed = lastPlayedDate else { return }
        
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let lastDay = calendar.startOfDay(for: lastPlayed)
        let daysDiff = calendar.dateComponents([.day], from: lastDay, to: today).day ?? 0
        
        if daysDiff > 1 {
            // Missed days - reset streak
            currentStreak = 0
            saveProgress()
        }
    }
    
    func recordGamePlayed() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        
        if let lastPlayed = lastPlayedDate {
            let lastDay = calendar.startOfDay(for: lastPlayed)
            let daysDiff = calendar.dateComponents([.day], from: lastDay, to: today).day ?? 0
            
            if daysDiff >= 1 {
                currentStreak += 1
                longestStreak = max(longestStreak, currentStreak)
                gamesPlayedToday = 1
            } else {
                gamesPlayedToday += 1
            }
        } else {
            currentStreak = 1
            longestStreak = 1
            gamesPlayedToday = 1
        }
        
        lastPlayedDate = Date()
        saveProgress()
        
        // TRACK GAME for Goal Station
        LearningTracker.shared.recordGamePlayed()
    }
    
    var isFirstGameToday: Bool {
        guard let lastPlayed = lastPlayedDate else { return true }
        return !Calendar.current.isDateInToday(lastPlayed)
    }
    
    var streakMultiplier: Double {
        1.0 + min(Double(currentStreak) * 0.1, 0.5)
    }
    
    // MARK: - XP System
    
    func earnXP(_ baseAmount: Int, isFirstGameToday: Bool = false, isPerfect: Bool = false) -> Int {
        var multiplier = 1.0
        
        if isFirstGameToday { multiplier *= Self.dailyBonusMultiplier }
        if isPerfect { multiplier *= Self.perfectBonusMultiplier }
        multiplier *= streakMultiplier
        
        let finalXP = Int(Double(baseAmount) * multiplier)
        totalXP += finalXP
        saveProgress()
        return finalXP
    }
    
    // MARK: - Level & Star System
    
    func isLevelUnlocked(_ level: Int) -> Bool {
        level == 1 || unlockedLevels.contains(level)
    }
    
    func starsForLevel(game: String, level: Int) -> Int {
        levelStars["\(game)_\(level)"] ?? 0
    }
    
    func highScore(for game: String, level: Int) -> Int {
        highScores["\(game)_\(level)"] ?? 0
    }
    
    func completeLevel(
        game: String,
        level: Int,
        score: Int,
        stars: Int,
        baseXP: Int,
        isPerfect: Bool
    ) -> (xpEarned: Int, isNewHighScore: Bool, unlockedNext: Bool) {
        
        let key = "\(game)_\(level)"
        let wasFirstToday = isFirstGameToday
        
        recordGamePlayed()
        
        let previousHigh = highScores[key] ?? 0
        let isNewHighScore = score > previousHigh
        if isNewHighScore { highScores[key] = score }
        
        let previousStars = levelStars[key] ?? 0
        if stars > previousStars {
            levelStars[key] = stars
            totalStars += (stars - previousStars)
        }
        
        var unlockedNext = false
        let nextLevel = level + 1
        if stars >= Self.starsToUnlock && !unlockedLevels.contains(nextLevel) {
            unlockedLevels.insert(nextLevel)
            unlockedNext = true
        }
        
        let xpEarned = earnXP(baseXP, isFirstGameToday: wasFirstToday, isPerfect: isPerfect)
        saveProgress()
        
        return (xpEarned, isNewHighScore, unlockedNext)
    }
    
    // MARK: - Save/Load
    
    private func loadProgress() {
        totalXP = LocalProgressStore.gameTotalXP
        currentStreak = LocalProgressStore.gameCurrentStreak
        longestStreak = LocalProgressStore.gameLongestStreak
        gamesPlayedToday = LocalProgressStore.gameGamesPlayedToday
        totalStars = LocalProgressStore.gameTotalStars
        lastPlayedDate = LocalProgressStore.gameLastPlayedDate
        unlockedLevels = LocalProgressStore.gameUnlockedLevels
        levelStars = LocalProgressStore.gameLevelStars
        highScores = LocalProgressStore.gameHighScores
        unlockedLevels.insert(1)
    }
    
    private func saveProgress() {
        LocalProgressStore.gameTotalXP = totalXP
        LocalProgressStore.gameCurrentStreak = currentStreak
        LocalProgressStore.gameLongestStreak = longestStreak
        LocalProgressStore.gameGamesPlayedToday = gamesPlayedToday
        LocalProgressStore.gameTotalStars = totalStars
        LocalProgressStore.gameLastPlayedDate = lastPlayedDate
        LocalProgressStore.gameUnlockedLevels = unlockedLevels
        LocalProgressStore.gameLevelStars = levelStars
        LocalProgressStore.gameHighScores = highScores
    }
    
    func resetProgress() {
        totalXP = 0
        currentStreak = 0
        longestStreak = 0
        gamesPlayedToday = 0
        totalStars = 0
        lastPlayedDate = nil
        unlockedLevels = [1]
        levelStars = [:]
        highScores = [:]
        saveProgress()
    }
}

// MARK: - Game Vocabulary Service

@MainActor
class GameVocabularyService {
    static let shared = GameVocabularyService()
    
    // Cache per level - each level should have different vocabulary
    private var cachedVocabulary: [Int: [(front: String, back: String)]] = [:]
    
    private init() {}
    
    func getMasteredLevels() -> [Int] {
        var levels = Set<Int>([1])
        
        for layer in ["1a", "1b", "1c", "2a", "2b", "2c", "3a", "3b", "3c",
                      "4a", "4b", "4c", "5a", "5b", "5c", "6a", "6b", "6c"] {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer)")
            if progress >= 0.9, let num = Int(layer.filter { $0.isNumber }) {
                levels.insert(num)
            }
        }
        return Array(levels).sorted()
    }
    
    /// Get the highest unlocked level based on game progress
    func getMaxUnlockedLevel() -> Int {
        let gm = GameProgressManager.shared
        var maxLevel = 1
        for level in 1...13 {
            if gm.isLevelUnlocked(level) {
                maxLevel = level
            }
        }
        return maxLevel
    }

    /// Recommended level for the user (matches their layer progress so games aren't stuck at beginner).
    func recommendedLevel() -> Int {
        let mastered = getMasteredLevels()
        let userLevel = mastered.max() ?? 1
        let maxUnlocked = getMaxUnlockedLevel()
        return min(maxUnlocked, max(userLevel, 1))
    }
    
    /// Fetches vocabulary for a specific level
    /// Level 1 = layers 1a, 1b, 1c
    /// Level 2 = layers 2a, 2b, 2c (NOT cumulative - just that level's words)
    func fetchVocabulary(forLevel level: Int) async -> [(front: String, back: String)] {
        // Check cache first
        if let cached = cachedVocabulary[level], !cached.isEmpty {
            print("📦 Using cached vocabulary for level \(level): \(cached.count) pairs")
            return await mergeDrillWords(into: cached)
        }
        
        // Build layer codes for THIS level only
        let layerCodes = ["\(level)a", "\(level)b", "\(level)c"]
        
        print("🔍 Fetching vocabulary for level \(level), layers: \(layerCodes)")
        
        do {
            let client = LayRunaSupabaseService.shared.client
            let targetLang = UserDefaults.standard.string(forKey: "targetLanguageDbCode") ?? "es"
            let baseLang = UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "en"
            
            print("🌐 Querying decks: language=\(targetLang), base=\(baseLang), layers=\(layerCodes)")
            
            struct DeckRow: Codable { 
                let id: UUID
                let layer_code: String?
            }
            
            let decks: [DeckRow] = try await client
                .from("decks")
                .select("id, layer_code")
                .eq("language_code", value: targetLang)
                .eq("base_language", value: baseLang)
                .in("layer_code", values: layerCodes)
                .execute()
                .value
            
            print("📁 Found \(decks.count) decks for level \(level):")
            for deck in decks {
                print("   • Deck \(deck.id) - layer: \(deck.layer_code ?? "nil")")
            }
            
            guard !decks.isEmpty else {
                print("⚠️ No decks found for level \(level), trying cumulative approach...")
                // Try cumulative - maybe higher levels need lower vocabulary too
                return await fetchVocabularyCumulative(forLevel: level)
            }
            
            struct CardRow: Codable { let front: String; let back: String }
            
            let cards: [CardRow] = try await client
                .from("cards")
                .select("front, back")
                .in("deck_id", values: decks.map { $0.id.uuidString })
                .execute()
                .value
            
            let vocab = cards.map { (front: $0.front, back: $0.back) }
            print("✅ Loaded \(vocab.count) vocabulary pairs for level \(level)")
            
            // Log some sample words
            if !vocab.isEmpty {
                let samples = vocab.prefix(5)
                print("   Sample words: \(samples.map { "\($0.front) = \($0.back)" }.joined(separator: ", "))")
            }
            
            if vocab.isEmpty {
                print("⚠️ No cards found, trying cumulative...")
                return await fetchVocabularyCumulative(forLevel: level)
            }
            
            cachedVocabulary[level] = vocab
            return await mergeDrillWords(into: vocab)
            
        } catch {
            print("❌ Vocab fetch error: \(error)")
            return await fetchVocabularyCumulative(forLevel: level)
        }
    }

    /// Merge in words the user marked as hard (drill words) so games practice them.
    private func mergeDrillWords(into vocab: [(front: String, back: String)]) async -> [(front: String, back: String)] {
        let drill = DrillWordStore.shared.drillWordTuples()
        guard !drill.isEmpty else { return vocab }
        var seen = Set(vocab.map { "\($0.front)|\($0.back)" })
        var result = vocab
        for p in drill {
            let key = "\(p.front)|\(p.back)"
            if !seen.contains(key) {
                seen.insert(key)
                result.append(p)
            }
        }
        if !drill.isEmpty { print("📌 Merged \(drill.count) drill words into game vocab") }
        return result
    }
    
    /// Cumulative fetch - gets vocabulary from level 1 up to the requested level
    /// Used as fallback when specific level has no content
    private func fetchVocabularyCumulative(forLevel level: Int) async -> [(front: String, back: String)] {
        print("🔄 Trying cumulative fetch for levels 1-\(level)")
        
        // Build all layer codes from 1 to level
        var layerCodes: [String] = []
        for l in 1...level {
            layerCodes.append(contentsOf: ["\(l)a", "\(l)b", "\(l)c"])
        }
        
        do {
            let client = LayRunaSupabaseService.shared.client
            let targetLang = UserDefaults.standard.string(forKey: "targetLanguageDbCode") ?? "es"
            let baseLang = UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "en"
            
            struct DeckRow: Codable { let id: UUID }
            
            let decks: [DeckRow] = try await client
                .from("decks")
                .select("id")
                .eq("language_code", value: targetLang)
                .eq("base_language", value: baseLang)
                .in("layer_code", values: layerCodes)
                .execute()
                .value
            
            print("📁 Cumulative: Found \(decks.count) decks for layers 1-\(level)")
            
            guard !decks.isEmpty else {
                print("⚠️ No decks found even cumulatively, using hardcoded samples")
                let sample = hardcodedVocabulary(forLevel: level)
                cachedVocabulary[level] = sample
                return await mergeDrillWords(into: sample)
            }
            
            struct CardRow: Codable { let front: String; let back: String }
            
            let cards: [CardRow] = try await client
                .from("cards")
                .select("front, back")
                .in("deck_id", values: decks.map { $0.id.uuidString })
                .execute()
                .value
            
            let vocab = cards.map { (front: $0.front, back: $0.back) }
            print("✅ Cumulative: Loaded \(vocab.count) vocabulary pairs")
            
            if vocab.isEmpty {
                let sample = hardcodedVocabulary(forLevel: level)
                cachedVocabulary[level] = sample
                return await mergeDrillWords(into: sample)
            }
            
            cachedVocabulary[level] = vocab
            return await mergeDrillWords(into: vocab)
            
        } catch {
            print("❌ Cumulative fetch error: \(error)")
            let sample = hardcodedVocabulary(forLevel: level)
            cachedVocabulary[level] = sample
            return await mergeDrillWords(into: sample)
        }
    }
    
    func clearCache() { 
        cachedVocabulary.removeAll() 
        print("🗑️ Vocabulary cache cleared")
    }
    
    /// Hardcoded vocabulary per level - ONLY used if Supabase fails completely
    /// Each level has progressively harder vocabulary
    private func hardcodedVocabulary(forLevel level: Int) -> [(front: String, back: String)] {
        print("📋 Using hardcoded vocabulary for level \(level)")
        
        let allLevels: [[(front: String, back: String)]] = [
            // Level 1 - Greetings & Basics
            [("Hello", "Hola"), ("Goodbye", "Adiós"), ("Thank you", "Gracias"),
             ("Please", "Por favor"), ("Yes", "Sí"), ("No", "No"),
             ("Good morning", "Buenos días"), ("Good night", "Buenas noches"),
             ("How are you?", "¿Cómo estás?"), ("I'm fine", "Estoy bien"),
             ("My name is", "Me llamo"), ("Nice to meet you", "Mucho gusto")],
            
            // Level 2 - Numbers & Time
            [("One", "Uno"), ("Two", "Dos"), ("Three", "Tres"),
             ("Ten", "Diez"), ("Twenty", "Veinte"), ("Hundred", "Cien"),
             ("Today", "Hoy"), ("Tomorrow", "Mañana"), ("Yesterday", "Ayer"),
             ("Week", "Semana"), ("Month", "Mes"), ("Year", "Año")],
            
            // Level 3 - Family & People
            [("Mother", "Madre"), ("Father", "Padre"), ("Brother", "Hermano"),
             ("Sister", "Hermana"), ("Son", "Hijo"), ("Daughter", "Hija"),
             ("Husband", "Esposo"), ("Wife", "Esposa"), ("Friend", "Amigo"),
             ("Child", "Niño"), ("Man", "Hombre"), ("Woman", "Mujer")],
            
            // Level 4 - Food & Drink
            [("Water", "Agua"), ("Bread", "Pan"), ("Meat", "Carne"),
             ("Fish", "Pescado"), ("Fruit", "Fruta"), ("Vegetable", "Verdura"),
             ("Coffee", "Café"), ("Wine", "Vino"), ("Beer", "Cerveza"),
             ("Breakfast", "Desayuno"), ("Lunch", "Almuerzo"), ("Dinner", "Cena")],
            
            // Level 5 - Places
            [("House", "Casa"), ("Street", "Calle"), ("City", "Ciudad"),
             ("Country", "País"), ("Restaurant", "Restaurante"), ("Hotel", "Hotel"),
             ("Airport", "Aeropuerto"), ("Beach", "Playa"), ("Mountain", "Montaña"),
             ("Church", "Iglesia"), ("Hospital", "Hospital"), ("Bank", "Banco")],
            
            // Level 6 - Common Verbs
            [("To be", "Ser/Estar"), ("To have", "Tener"), ("To go", "Ir"),
             ("To come", "Venir"), ("To eat", "Comer"), ("To drink", "Beber"),
             ("To sleep", "Dormir"), ("To work", "Trabajar"), ("To study", "Estudiar"),
             ("To speak", "Hablar"), ("To read", "Leer"), ("To write", "Escribir")],
            
            // Level 7 - Adjectives
            [("Big", "Grande"), ("Small", "Pequeño"), ("Good", "Bueno"),
             ("Bad", "Malo"), ("Hot", "Caliente"), ("Cold", "Frío"),
             ("New", "Nuevo"), ("Old", "Viejo"), ("Fast", "Rápido"),
             ("Slow", "Lento"), ("Easy", "Fácil"), ("Difficult", "Difícil")],
            
            // Level 8 - Travel
            [("Ticket", "Billete"), ("Passport", "Pasaporte"), ("Luggage", "Equipaje"),
             ("Flight", "Vuelo"), ("Train", "Tren"), ("Bus", "Autobús"),
             ("Taxi", "Taxi"), ("Map", "Mapa"), ("Guide", "Guía"),
             ("Reservation", "Reserva"), ("Trip", "Viaje"), ("Vacation", "Vacaciones")],
            
            // Level 9 - Shopping
            [("Money", "Dinero"), ("Price", "Precio"), ("Expensive", "Caro"),
             ("Cheap", "Barato"), ("Store", "Tienda"), ("Market", "Mercado"),
             ("To buy", "Comprar"), ("To sell", "Vender"), ("To pay", "Pagar"),
             ("Receipt", "Recibo"), ("Cash", "Efectivo"), ("Card", "Tarjeta")],
            
            // Level 10 - Health
            [("Doctor", "Médico"), ("Nurse", "Enfermera"), ("Medicine", "Medicina"),
             ("Pain", "Dolor"), ("Sick", "Enfermo"), ("Healthy", "Sano"),
             ("Head", "Cabeza"), ("Stomach", "Estómago"), ("Heart", "Corazón"),
             ("Appointment", "Cita"), ("Emergency", "Emergencia"), ("Pharmacy", "Farmacia")],
            
            // Level 11 - Work & Business
            [("Job", "Trabajo"), ("Office", "Oficina"), ("Boss", "Jefe"),
             ("Employee", "Empleado"), ("Meeting", "Reunión"), ("Contract", "Contrato"),
             ("Salary", "Salario"), ("Company", "Empresa"), ("Client", "Cliente"),
             ("Project", "Proyecto"), ("Deadline", "Fecha límite"), ("Success", "Éxito")],
            
            // Level 12 - Technology
            [("Computer", "Ordenador"), ("Phone", "Teléfono"), ("Internet", "Internet"),
             ("Email", "Correo"), ("Password", "Contraseña"), ("Screen", "Pantalla"),
             ("Keyboard", "Teclado"), ("Website", "Sitio web"), ("Download", "Descargar"),
             ("Upload", "Subir"), ("Application", "Aplicación"), ("Network", "Red")],
            
            // Level 13 - Abstract & Advanced
            [("Freedom", "Libertad"), ("Justice", "Justicia"), ("Truth", "Verdad"),
             ("Peace", "Paz"), ("War", "Guerra"), ("Government", "Gobierno"),
             ("Law", "Ley"), ("Right", "Derecho"), ("Duty", "Deber"),
             ("Future", "Futuro"), ("Past", "Pasado"), ("Present", "Presente")]
        ]
        
        // Get vocabulary for requested level (1-indexed)
        let index = min(level - 1, allLevels.count - 1)
        return allLevels[max(0, index)]
    }
}

// MARK: - Tutor Voice Service
// The selected tutor's voice for the games. A thin wrapper over the core VoiceService (server
// ElevenLabs, cached, played through AudioEngine). No fallback voice: if the voice can't be reached
// `unavailableMessage` is set and `.voiceUnavailableBanner()` shows "Connection lost — try again".

@MainActor
final class TutorVoiceService: ObservableObject {
    static let shared = TutorVoiceService()
    
    /// Set when the last line couldn't be spoken; cleared by the banner or the next successful line.
    @Published var unavailableMessage: String?
    @Published private(set) var isSpeaking = false
    
    private init() {}
    
    /// Get the currently selected tutor's personality ID
    var currentTutorId: String {
        UserSession.shared.activeTutor.id
    }
    
    /// Get the current tutor's display name
    var currentTutorName: String {
        TutorPersonalityLibrary.get(by: currentTutorId)?.displayName ?? "tutor.friendly.name".localized
    }
    
    /// Speaks text in the active tutor's native voice for the language being learned and returns when
    /// she has finished. `language` is kept for call-site compatibility: VoiceService always uses the
    /// learner's target dialect. Returns false (and sets `unavailableMessage`) if the voice is unavailable.
    @discardableResult
    func speak(_ text: String, language: String = "") async -> Bool {
        isSpeaking = true
        defer { isSpeaking = false }
        do {
            try await VoiceService.shared.speak(text, kind: text.count <= 80 ? .phrase : .explanation)
            unavailableMessage = nil
            return true
        } catch {
            print("⚠️ TutorVoiceService: \(error.localizedDescription)")
            unavailableMessage = LearnerTurn.message(for: error)
            return false
        }
    }
    
    /// Speak with completion callback
    func speak(_ text: String, language: String = "", completion: @escaping () -> Void) async {
        await speak(text, language: language)
        completion()
    }
    
    /// Starts fetching a line so it plays instantly later.
    func prefetch(_ text: String) {
        VoiceService.shared.prefetch(text)
    }
    
    /// Stop any current speech
    func stop() {
        VoiceService.shared.stop()
        isSpeaking = false
    }
}

/// Shows the shared "Connection lost — try again" banner when the tutor's voice is unavailable.
private struct VoiceUnavailableBanner: ViewModifier {
    @ObservedObject private var voice = TutorVoiceService.shared
    
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let message = voice.unavailableMessage {
                RecoveryBannerView(message: message, onDismiss: { voice.unavailableMessage = nil })
            }
        }
    }
}

extension View {
    /// Overlays the voice-unavailable banner (games and drills that speak through TutorVoiceService).
    func voiceUnavailableBanner() -> some View { modifier(VoiceUnavailableBanner()) }
}

// MARK: - Game Level Model

struct GameLevel: Identifiable, Equatable {
    let id = UUID()
    let number: Int
    var isUnlocked: Bool
    var stars: Int
    var highScore: Int
    
    var pairsCount: Int { min(6 + (number - 1) / 2, 10) }
    var timeLimit: Int { max(60 - ((number - 1) / 2) * 2, 40) }
    
    static func == (lhs: GameLevel, rhs: GameLevel) -> Bool { lhs.number == rhs.number }
}

// MARK: - UI Components

struct XPDisplayView: View {
    @ObservedObject var gameManager = GameProgressManager.shared
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "star.fill").foregroundColor(LayRunaDesignSystem.rewardAmber)
            Text("games.total_xp".localized.replacingOccurrences(of: "{xp}", with: "\(gameManager.totalXP)")).font(.headline.bold())
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(LayRunaDesignSystem.rewardAmber.opacity(0.15)).cornerRadius(16)
    }
}

struct StreakDisplayView: View {
    @ObservedObject var gameManager = GameProgressManager.shared
    var body: some View {
        if gameManager.currentStreak > 0 {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill").foregroundColor(LayRunaDesignSystem.accentCoral)
                Text(gameManager.currentStreak == 1 ? "games.one_day".localized : "stats.days_count".localized(with: ["count": "\(gameManager.currentStreak)"]))
                    .font(.subheadline.bold())
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(LayRunaDesignSystem.accentCoral.opacity(0.15)).cornerRadius(16)
        }
    }
}

struct TotalStarsView: View {
    @ObservedObject var gameManager = GameProgressManager.shared
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.circle.fill").foregroundColor(LayRunaDesignSystem.primaryIndigo)
            Text("\(gameManager.totalStars)").font(.headline.bold())
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(LayRunaDesignSystem.primaryIndigo.opacity(0.15)).cornerRadius(16)
    }
}

struct DailyBonusBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "gift.fill").foregroundColor(.green)
            Text("games.2x_xp".localized).font(.caption.bold()).foregroundColor(.green)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.green.opacity(0.15)).cornerRadius(12)
    }
}

// MARK: - Shared Empty / Error Views (Games)

/// Shown when there is no vocabulary for the selected level (user should complete more layers).
struct GameEmptyView: View {
    var message: String = "games.error.no_vocabulary".localized
    var onDismiss: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "book.closed.fill")
                .font(LayRunaTheme.Typography.display(28))
                .foregroundColor(.secondary)
            Text(message)
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if let onDismiss = onDismiss {
                Button(action: onDismiss) {
                    Text("games.back_to_levels".localized)
                        .font(.subheadline)
                }
                .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

/// Shown when vocabulary load failed (network/server); supports retry + get help.
struct GameErrorView: View {
    let message: String
    var onRetry: (() -> Void)? = nil
    var onDismiss: (() -> Void)? = nil
    var supportURL: URL? = LayRunaConfig.supportURL
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(LayRunaTheme.Typography.display(28))
                .foregroundColor(LayRunaDesignSystem.accentCoral)
            Text(message)
                .font(.body)
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if let onRetry = onRetry {
                Button(action: onRetry) {
                    Label("common.retry".localized, systemImage: "arrow.clockwise")
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .tint(LayRunaDesignSystem.accentCoral)
            }
            if let url = supportURL {
                Link(destination: url) {
                    Label("common.get_help".localized, systemImage: "questionmark.circle")
                        .font(.subheadline)
                }
            }
            if let onDismiss = onDismiss {
                Button(action: onDismiss) {
                    Text("common.close".localized)
                        .font(.subheadline)
                }
                .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

// MARK: - Quiz Review (correct / wrong after game)

struct GameQuizReviewItem: Identifiable {
    let id = UUID()
    let question: String
    let userAnswer: String
    let correctAnswer: String
    let wasCorrect: Bool
}

// MARK: - Level Complete View

struct LevelCompleteView: View {
    let level: Int
    let score: Int
    let xpEarned: Int
    let stars: Int
    let isNewHighScore: Bool
    let isPerfect: Bool
    let nextLevelUnlocked: Bool
    let wasFirstGameToday: Bool
    let streakDays: Int
    var reviewItems: [GameQuizReviewItem]? = nil
    let onPlayAgain: () -> Void
    let onNextLevel: () -> Void
    let onExit: () -> Void
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer().frame(height: 20)
                
                ZStack {
                    Circle()
                        .fill(LayRunaDesignSystem.xpGradient)
                        .frame(width: 120, height: 120)
                    Image(systemName: isPerfect ? "crown.fill" : "trophy.fill")
                        .font(LayRunaTheme.Typography.display(28))
                        .foregroundColor(LayRunaTheme.Purple.surface)
                }
                .shadow(color: LayRunaDesignSystem.accentCoral.opacity(0.5), radius: 20)
                
                VStack(spacing: 8) {
                    Text(isPerfect ? "games.perfect".localized : "games.level_n_complete".localized(with: ["level": "\(level)"]))
                        .font(.title).fontWeight(.bold)
                    if isNewHighScore {
                        Text("games.new_high_score".localized).font(.headline).foregroundColor(LayRunaDesignSystem.accentCoral)
                    }
                }
                
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < stars ? "star.fill" : "star")
                            .font(.largeTitle).foregroundColor(LayRunaDesignSystem.rewardAmber)
                    }
                }
                
                VStack(spacing: 16) {
                    HStack(spacing: 32) {
                        VStack {
                            Text("\(score)").font(.title).fontWeight(.bold).foregroundColor(.blue)
                            Text("games.score".localized).font(.caption).foregroundColor(.secondary)
                        }
                        VStack {
                            Text("games.xp_earned".localized.replacingOccurrences(of: "{xp}", with: "\(xpEarned)")).font(.title).fontWeight(.bold).foregroundColor(LayRunaDesignSystem.rewardAmber)
                            Text("games.xp".localized).font(.caption).foregroundColor(.secondary)
                        }
                    }
                    
                    if wasFirstGameToday || isPerfect || streakDays > 1 {
                        Divider()
                        VStack(spacing: 8) {
                            Text("games.bonuses".localized).font(.caption).foregroundColor(.secondary)
                            HStack(spacing: 12) {
                                if wasFirstGameToday {
                                    Label("games.daily_bonus".localized, systemImage: "gift.fill").font(.caption).foregroundColor(.green)
                                }
                                if isPerfect {
                                    Label("games.perfect_bonus".localized, systemImage: "crown.fill").font(.caption).foregroundColor(LayRunaDesignSystem.primaryIndigo)
                                }
                                if streakDays > 1 {
                                    Label("games.streak_bonus".localized(with: ["count": "\(streakDays)"]), systemImage: "flame.fill").font(.caption).foregroundColor(LayRunaDesignSystem.accentCoral)
                                }
                            }
                        }
                    }
                }
                .padding()
                .background(Color(.systemBackground))
                .cornerRadius(16)
                .padding(.horizontal)
                
                if nextLevelUnlocked {
                    HStack {
                        Image(systemName: "lock.open.fill").foregroundColor(.green)
                        Text("games.level_unlocked".localized.replacingOccurrences(of: "{level}", with: "\(level + 1)")).fontWeight(.semibold)
                    }
                    .foregroundColor(.green).padding()
                    .background(Color.green.opacity(0.1)).cornerRadius(12)
                } else if stars < 2 {
                    HStack {
                        Image(systemName: "star.fill").foregroundColor(LayRunaDesignSystem.rewardAmber)
                        Text("games.unlock_requirement".localized).font(.subheadline)
                    }
                    .foregroundColor(.secondary).padding()
                    .background(Color.gray.opacity(0.1)).cornerRadius(12)
                }
                
                if let items = reviewItems, !items.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("games.review_answers".localized)
                            .font(.headline)
                        let correct = items.filter { $0.wasCorrect }
                        let wrong = items.filter { !$0.wasCorrect }
                        if !correct.isEmpty {
                            Label("games.correct_count".localized.replacingOccurrences(of: "{count}", with: "\(correct.count)"), systemImage: "checkmark.circle.fill")
                                .font(.subheadline).foregroundColor(.green)
                            ForEach(correct.prefix(5)) { item in
                                reviewRow(item: item, correct: true)
                            }
                            if correct.count > 5 {
                                Text("games.and_more".localized.replacingOccurrences(of: "{n}", with: "\(correct.count - 5)"))
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        if !wrong.isEmpty {
                            Label("games.wrong_count".localized.replacingOccurrences(of: "{count}", with: "\(wrong.count)"), systemImage: "xmark.circle.fill")
                                .font(.subheadline).foregroundColor(.red)
                            ForEach(wrong) { item in
                                reviewRow(item: item, correct: false)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.systemBackground))
                    .cornerRadius(16)
                    .padding(.horizontal)
                }
                
                VStack(spacing: 12) {
                    if nextLevelUnlocked {
                        Button(action: onNextLevel) {
                            HStack {
                                Text("games.play_level".localized.replacingOccurrences(of: "{level}", with: "\(level + 1)"))
                                Image(systemName: "arrow.right")
                            }
                            .font(.headline).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding()
                            .background(Color.green).cornerRadius(12)
                        }
                    }
                    
                    Button(action: onPlayAgain) {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text(stars < 2 ? "games.try_for_2_stars".localized : "games.play_again".localized)
                        }
                        .font(.headline).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding()
                        .background(Color.blue).cornerRadius(12)
                    }
                    
                    Button(action: onExit) {
                        Text("games.back_to_levels".localized).font(.subheadline).foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 32)
                
                Spacer().frame(height: 32)
            }
        }
    }
    
    private func reviewRow(item: GameQuizReviewItem, correct: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.question)
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 6) {
                if correct {
                    Text(item.userAnswer).font(.subheadline).foregroundColor(.green)
                } else {
                    Text(item.userAnswer).font(.subheadline).strikethrough().foregroundColor(.red)
                    Text("→").font(.caption).foregroundColor(.secondary)
                    Text(item.correctAnswer).font(.subheadline).foregroundColor(.green)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((correct ? Color.green : Color.red).opacity(0.08))
        .cornerRadius(8)
    }
}
