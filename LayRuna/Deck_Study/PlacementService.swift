//
//  PlacementService.swift
//  LayRuna
//
//  Placement quiz service with Supabase-backed translations
//

import Foundation
import SwiftUI
import Combine
import Supabase

// MARK: - Placement Level

enum PlacementLevel: String, CaseIterable {
    case beginner = "beginner"
    case elementary = "elementary"
    case intermediate = "intermediate"
    case upperIntermediate = "upper_intermediate"
    case advanced = "advanced"
    
    var displayName: String {
        switch self {
        case .beginner: return "Beginner"
        case .elementary: return "Elementary"
        case .intermediate: return "Intermediate"
        case .upperIntermediate: return "Upper Intermediate"
        case .advanced: return "Advanced"
        }
    }
    
    var layerRange: String {
        switch self {
        case .beginner: return "1-3"
        case .elementary: return "4-6"
        case .intermediate: return "7-9"
        case .upperIntermediate: return "10-11"
        case .advanced: return "12-13"
        }
    }
    
    var startingLayer: String {
        switch self {
        case .beginner: return "1a"
        case .elementary: return "4a"
        case .intermediate: return "7a"
        case .upperIntermediate: return "10a"
        case .advanced: return "12a"
        }
    }
}

// MARK: - Placement Question Model (legacy quiz; CEFR static assessment uses Deck_Study/PlacementAssessmentData types)

struct PlacementQuizQuestion: Identifiable, Equatable {
    let id = UUID()
    let prompt: String
    let correctAnswer: String
    let options: [String]
    let difficulty: Int // 1-5
    
    static func == (lhs: PlacementQuizQuestion, rhs: PlacementQuizQuestion) -> Bool {
        lhs.id == rhs.id
    }
}

struct PlacementQuizResult {
    let level: PlacementLevel
    let score: Int
    let totalQuestions: Int
    let percentageCorrect: Double
}

// MARK: - Placement Service

@MainActor
class PlacementService: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published var currentQuestion: PlacementQuizQuestion?
    @Published var questionIndex: Int = 0
    @Published var score: Int = 0
    @Published var isComplete: Bool = false
    @Published var result: PlacementQuizResult?
    @Published var isLoading: Bool = false
    
    // MARK: - Private Properties
    
    private var questions: [PlacementQuizQuestion] = []
    private let totalQuestions = 15
    
    // Translation cache: [languageCode: [english: translated]]
    private var translationCache: [String: [String: String]] = [:]
    
    // MARK: - Question Bank (English)
    
    private let questionBank: [(prompt: String, correct: String, options: [String], difficulty: Int)] = [
        // Difficulty 1 - Absolute Beginner
        ("Hello! How are you?", "¡Hola! ¿Cómo estás?", ["¡Hola! ¿Cómo estás?", "Buenos días, señor", "Mucho gusto", "¿Qué tal?"], 1),
        ("Good morning! How are you?", "¡Buenos días! ¿Cómo estás?", ["¡Buenos días! ¿Cómo estás?", "Buenas tardes", "¿Qué pasa?", "Hasta luego"], 1),
        ("Good day! How are you?", "¡Buen día! ¿Cómo estás?", ["¡Buen día! ¿Cómo estás?", "¡Hola amigo!", "Nos vemos", "¿Cómo te llamas?"], 1),
        ("Good afternoon! Who are you?", "¡Buenas tardes! ¿Quién eres?", ["¡Buenas tardes! ¿Quién eres?", "Buenos días, ¿verdad?", "¿Cuántos años tienes?", "Hasta mañana"], 1),
        ("Good night! Sleep well!", "¡Buenas noches! ¡Duerme bien!", ["¡Buenas noches! ¡Duerme bien!", "¡Buenos días!", "¡Hasta pronto!", "¿Qué hora es?"], 1),
        
        // Difficulty 2 - Elementary
        ("I'm hungry", "Tengo hambre", ["Tengo hambre", "Tengo sed", "Tengo frío", "Tengo calor"], 2),
        ("I'm thirsty", "Tengo sed", ["Tengo sed", "Tengo hambre", "Tengo sueño", "Tengo miedo"], 2),
        ("I'm tired", "Estoy cansado", ["Estoy cansado", "Estoy feliz", "Estoy triste", "Estoy enfermo"], 2),
        ("I'm cold", "Tengo frío", ["Tengo frío", "Tengo calor", "Tengo prisa", "Tengo razón"], 2),
        ("The beach", "La playa", ["La playa", "La montaña", "El bosque", "El desierto"], 2),
        
        // Difficulty 3 - Intermediate
        ("The cat", "El gato", ["El gato", "El perro", "El pájaro", "El pez"], 3),
        ("The dog", "El perro", ["El perro", "El gato", "El ratón", "El caballo"], 3),
        ("The car", "El coche", ["El coche", "El autobús", "El tren", "El avión"], 3),
        ("Where is the bathroom?", "¿Dónde está el baño?", ["¿Dónde está el baño?", "¿Cuánto cuesta?", "¿Qué hora es?", "¿Cómo te llamas?"], 3),
        ("Where is the restaurant?", "¿Dónde está el restaurante?", ["¿Dónde está el restaurante?", "¿Dónde está el hotel?", "¿Dónde está la estación?", "¿Dónde está el museo?"], 3),
        
        // Difficulty 4 - Upper Intermediate
        ("Doctor", "Médico", ["Médico", "Profesor", "Ingeniero", "Chef"], 4),
        ("Teacher", "Profesor", ["Profesor", "Médico", "Abogado", "Arquitecto"], 4),
        ("Engineer", "Ingeniero", ["Ingeniero", "Científico", "Programador", "Diseñador"], 4),
        ("Fruits and vegetables", "Frutas y verduras", ["Frutas y verduras", "Carne y pescado", "Pan y leche", "Dulces y refrescos"], 4),
        ("Bread and milk", "Pan y leche", ["Pan y leche", "Café y té", "Agua y jugo", "Sopa y ensalada"], 4),
        
        // Difficulty 5 - Advanced
        ("Mondays", "Los lunes", ["Los lunes", "Los martes", "Los miércoles", "Los jueves"], 5),
        ("Saturdays", "Los sábados", ["Los sábados", "Los domingos", "Los viernes", "Los jueves"], 5),
        ("Sundays", "Los domingos", ["Los domingos", "Los sábados", "Los lunes", "Los martes"], 5),
        ("Never", "Nunca", ["Nunca", "Siempre", "A veces", "Frecuentemente"], 5),
    ]
    
    // MARK: - Public API
    
    func startPlacement(targetLanguage: LayRunaLanguage, baseLanguage: LayRunaLanguage) async {
        isLoading = true
        defer { isLoading = false }
        
        // Use 'name' instead of 'displayName' - this is the correct LayRunaLanguage property
        print("🎯 Starting placement quiz: \(baseLanguage.name) → \(targetLanguage.name)")
        
        // Load translations from Supabase
        let languageCode = String(baseLanguage.code.prefix(2).lowercased())
        await loadTranslations(for: languageCode)
        
        // Generate questions
        questions = await generateQuestions(for: targetLanguage, baseLanguage: baseLanguage)
        
        // Reset state
        questionIndex = 0
        score = 0
        isComplete = false
        result = nil
        
        // Load first question
        loadNextQuestion()
        
        print("✅ Placement quiz ready with \(questions.count) questions")
    }
    
    func submitAnswer(_ selectedAnswer: String) {
        guard let current = currentQuestion else { return }
        
        let isCorrect = selectedAnswer == current.correctAnswer
        
        if isCorrect {
            score += 1
            print("✅ Correct! Score: \(score)/\(questionIndex + 1)")
        } else {
            print("❌ Incorrect. Expected: \(current.correctAnswer)")
        }
        
        // Move to next question
        questionIndex += 1
        
        if questionIndex < questions.count {
            loadNextQuestion()
        } else {
            completeQuiz()
        }
    }
    
    func skipQuestion() {
        questionIndex += 1
        
        if questionIndex < questions.count {
            loadNextQuestion()
        } else {
            completeQuiz()
        }
    }
    
    func reset() {
        questions = []
        currentQuestion = nil
        questionIndex = 0
        score = 0
        isComplete = false
        result = nil
    }
    
    // MARK: - Private Methods
    
    private func loadNextQuestion() {
        guard questionIndex < questions.count else { return }
        currentQuestion = questions[questionIndex]
    }
    
    private func completeQuiz() {
        isComplete = true
        
        let percentage = Double(score) / Double(questions.count) * 100.0
        let level = determineLevel(percentage: percentage)
        
        result = PlacementQuizResult(
            level: level,
            score: score,
            totalQuestions: questions.count,
            percentageCorrect: percentage
        )
        
        print("🏆 Quiz complete! Level: \(level.displayName) (\(Int(percentage))%)")
    }
    
    private func determineLevel(percentage: Double) -> PlacementLevel {
        switch percentage {
        case 0..<30:
            return .beginner
        case 30..<50:
            return .elementary
        case 50..<70:
            return .intermediate
        case 70..<85:
            return .upperIntermediate
        default:
            return .advanced
        }
    }
    
    // MARK: - Translation Loading
    
    private func loadTranslations(for languageCode: String) async {
        // Check cache first
        if translationCache[languageCode] != nil {
            print("✅ Using cached translations for \(languageCode)")
            return
        }
        
        // If English, no translations needed
        if languageCode == "en" {
            translationCache[languageCode] = [:]
            return
        }
        
        do {
            let client = LayRunaSupabaseService.shared.client
            
            print("🔄 Loading placement translations for \(languageCode)...")
            
            // Fetch all translations for this language
            let response: [[String: String]] = try await client
                .from("placement_translations")
                .select("english_text, translated_text")
                .eq("language_code", value: languageCode)
                .execute()
                .value
            
            // Build dictionary
            var translations: [String: String] = [:]
            for row in response {
                if let english = row["english_text"],
                   let translated = row["translated_text"] {
                    translations[english] = translated
                }
            }
            
            // Cache it
            translationCache[languageCode] = translations
            print("✅ Loaded \(translations.count) placement translations for \(languageCode)")
            
        } catch {
            print("❌ Failed to load placement translations: \(error)")
            print("⚠️ Falling back to English")
            // Fall back to empty dictionary (will use English)
            translationCache[languageCode] = [:]
        }
    }
    
    private func translate(_ text: String, to languageCode: String) -> String {
        // If English, return as-is
        if languageCode == "en" {
            return text
        }
        
        // Check cache
        if let translation = translationCache[languageCode]?[text] {
            return translation
        }
        
        // If not in cache, return English as fallback
        print("⚠️ Missing translation for '\(text)' in \(languageCode)")
        return text
    }
    
    // MARK: - Question Generation
    
    private func generateQuestions(for targetLanguage: LayRunaLanguage, baseLanguage: LayRunaLanguage) async -> [PlacementQuizQuestion] {
        let languageCode = String(baseLanguage.code.prefix(2).lowercased())
        
        var generated: [PlacementQuizQuestion] = []
        
        // Select a balanced mix of difficulties
        let difficultyDistribution = [
            1: 3,  // 3 beginner questions
            2: 3,  // 3 elementary questions
            3: 3,  // 3 intermediate questions
            4: 3,  // 3 upper intermediate questions
            5: 3   // 3 advanced questions
        ]
        
        for (difficulty, count) in difficultyDistribution.sorted(by: { $0.key < $1.key }) {
            let questionsForDifficulty = questionBank.filter { $0.difficulty == difficulty }
            let selected = questionsForDifficulty.shuffled().prefix(count)
            
            for question in selected {
                // Translate prompt to base language
                let translatedPrompt = translate(question.prompt, to: languageCode)
                
                // Translate options (but keep correct answer in target language)
                let translatedOptions = question.options // Keep in target language (Spanish)
                
                let placementQuestion = PlacementQuizQuestion(
                    prompt: translatedPrompt,
                    correctAnswer: question.correct,
                    options: translatedOptions.shuffled(),
                    difficulty: difficulty
                )
                
                generated.append(placementQuestion)
            }
        }
        
        return generated.shuffled()
    }

    // MARK: - CEFR static assessment: persist result to Supabase

    /// Updates profiles table with CEFR placement result (used by PlacementAssessmentView).
    func savePlacementResult(level: String, startingLayer: String, userId: String) async throws {
        let updateData: [String: AnyEncodable] = [
            "has_completed_placement": AnyEncodable(true),
            "placement_level": AnyEncodable(level),
            "current_layer": AnyEncodable(startingLayer),
            "updated_at": AnyEncodable(ISO8601DateFormatter().string(from: Date()))
        ]
        try await SupabaseClientManager.shared.client
            .from("profiles")
            .update(updateData)
            .eq("id", value: userId)
            .execute()
    }
}
