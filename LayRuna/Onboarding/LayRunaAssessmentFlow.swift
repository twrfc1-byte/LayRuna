// LayRunaAssessmentFlow.swift
// LayRuna - Placement Assessment with AI-Generated Questions
// Questions are dynamically generated based on target language
// Supports: Listening, Vocabulary, Grammar, Reading, Speaking

import SwiftUI
import Combine

// MARK: - Assessment Container

struct LayRunaAssessmentContainer: View {
    @Binding var didCompletePlacement: Bool
    
    @StateObject private var viewModel = AssessmentViewModel()
    @State private var showResults = false
    
    // ✅ LOCALIZATION: Observe for UI refresh
    @ObservedObject private var localization = LocalizationService.shared
    var body: some View {
        ZStack {
            AmbientBackgroundView(theme: .gold)
            
            if viewModel.isLoadingQuestions {
                // Loading state while AI generates questions
                VStack(spacing: 24) {
                    ProgressView()
                        .scaleEffect(1.5)
                        .tint(LayRunaTheme.Gold.primary)
                    
                    Text("assessment.preparing".localized(with: ["language": viewModel.targetLanguageName]))
                        .font(.headline)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    
                    Text("assessment.generating".localized)
                        .font(.subheadline)
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                }
                .padding(40)
                .background(.ultraThinMaterial)
                .cornerRadius(20)
            } else if showResults {
            AssessmentResultsView(
                viewModel: viewModel,
                onContinue: {
                    // Use viewModel level (source of truth from calculateResults) so we never sync a stale value
                    let level = viewModel.finalLevelCode ?? viewModel.placementLevelCode
                    let targetLang = UserDefaults.standard.string(forKey: "targetLanguageDbCode") ?? "es"
                    UserDefaults.standard.set(level, forKey: "placementLevelCode")
                    Task {
                        await LayRunaAuthService.shared.savePlacementStatus(
                            completed: true,
                            level: level,
                            language: targetLang
                        )
                        print("☁️ Assessment complete: Synced placement to cloud (\(level))")
                    }
                    didCompletePlacement = true
                }
            )
            } else {
                AssessmentQuestionView(
                    viewModel: viewModel,
                    onComplete: {
                        withAnimation(.easeInOut(duration: 0.5)) {
                            showResults = true
                        }
                        // Sync placement to cloud immediately so restore never overwrites with older value
                        let level = viewModel.finalLevelCode ?? UserDefaults.standard.string(forKey: "placementLevelCode") ?? "L1"
                        let targetLang = UserDefaults.standard.string(forKey: "targetLanguageDbCode") ?? "es"
                        Task {
                            await LayRunaAuthService.shared.savePlacementStatus(
                                completed: true,
                                level: level,
                                language: targetLang
                            )
                            print("☁️ Placement synced to cloud: \(level)")
                        }
                    },
                    onExit: {
                        // User cancelled - set beginner level
                        UserDefaults.standard.set("L0", forKey: "placementLevelCode")
                        // FIXED: Sync to cloud
                        Task {
                            let targetLang = UserDefaults.standard.string(forKey: "targetLanguageDbCode") ?? "es"
                            await LayRunaAuthService.shared.savePlacementStatus(
                                completed: true,
                                level: "L0",
                                language: targetLang
                            )
                            print("☁️ Assessment exit: Synced placement to cloud")
                        }
                        didCompletePlacement = true
                    }
                )
            }
        }
        .onAppear {
            viewModel.prepare()
        }
        .onDisappear {
            viewModel.stopAudio()
        }
        .id(localization.languageChangeID)  // ✅ Force re-render when strings change
    }
}

// MARK: - Assessment View Model

@MainActor
class AssessmentViewModel: ObservableObject {
    @Published var currentQuestionIndex = 0
    @Published var answers: [String: String] = [:]
    @Published var speakingResults: [String: SpeakingResult] = [:]
    @Published var isRecording = false
    @Published var isProcessing = false
    @Published var recordingComplete = false
    
    // Loading state for AI question generation
    @Published var isLoadingQuestions = true
    
    // Audio for listening questions
    @Published var isPlayingAudio = false
    @Published var hasPlayedAudio = false
    /// Short message when the voice or speech service fails ("Connection lost — try again").
    @Published var voiceMessage: String?
    
    // Final results
    @Published var finalLevelCode: String?
    @Published var finalScore: Int = 0
    /// Per-question results for showing what was incorrect
    @Published var questionResults: [QuestionResultItem] = []
    /// Optional AI-generated placement reason (set after refineLevelWithAI())
    @Published var placementReason: String?
    
    // Language settings
    @AppStorage("targetLanguageName") var targetLanguageName: String = "Spanish"
    @AppStorage("targetLanguageCode") private var targetLanguageCode: String = "es-ES"
    @AppStorage("placementLevelCode") var placementLevelCode: String = "L0"
    
    // Questions - fixed 9-question staircase (3 L2 + 2 L3 + 2 L4 + 2 L5)
    @Published var questions: [AssessmentQuestion] = []
    
    var currentQuestion: AssessmentQuestion? {
        guard currentQuestionIndex < questions.count else { return nil }
        return questions[currentQuestionIndex]
    }
    
    var progress: Double {
        guard !questions.isEmpty else { return 0 }
        return Double(currentQuestionIndex + 1) / Double(questions.count)
    }
    
    var canContinue: Bool {
        guard let question = currentQuestion else { return false }
        
        switch question.type {
        case .speaking:
            return recordingComplete || speakingResults[question.id] != nil
        default:
            return answers[question.id] != nil
        }
    }
    
    // MARK: - Setup
    
    func prepare() {
        isLoadingQuestions = true
        
        let baseLanguageCode = UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "en-US"
        
        Task {
            print("🌍 Staircase placement — base: \(baseLanguageCode), target: \(targetLanguageCode)")
            
            let list = await UniversalAssessmentQuestionGenerator.generateStaircaseQuestions(
                baseLanguageCode: baseLanguageCode,
                targetLanguageCode: targetLanguageCode
            )
            
            await MainActor.run {
                self.questions = list
                self.currentQuestionIndex = 0
                self.isLoadingQuestions = false
                print("✅ Staircase ready: \(list.count) questions")
            }
        }
    }
    
    // MARK: - Actions
    
    func selectAnswer(_ answerId: String) {
        guard let question = currentQuestion else { return }
        answers[question.id] = answerId
    }
    
    /// Play audio for listening questions in the tutor's voice (VoiceService)
    func playAudio() {
        guard let question = currentQuestion,
              let audioText = question.audioText else { return }
        
        isPlayingAudio = true
        hasPlayedAudio = true
        voiceMessage = nil
        
        Task {
            do {
                try await VoiceService.shared.speak(audioText, kind: .phrase)
            } catch {
                print("❌ VoiceService error: \(error)")
                voiceMessage = LearnerTurn.message(for: error)
            }
            isPlayingAudio = false
        }
    }
    
    /// Opens the mic for one hands-free turn (AudioEngine asks for permission itself). The turn ends
    /// on silence or on tap; then SpeechService recognises it in the target language.
    func startRecording() {
        guard !isProcessing, !isRecording, let question = currentQuestion else { return }
        VoiceService.shared.stop()
        isRecording = true
        recordingComplete = false
        voiceMessage = nil
        
        Task {
            let utterance: Utterance
            do {
                utterance = try await LearnerTurn.shared.listen()
            } catch {
                isRecording = false
                if !(error is CancellationError) { voiceMessage = LearnerTurn.message(for: error) }
                return
            }
            isRecording = false
            isProcessing = true
            defer { isProcessing = false }
            
            let expected = question.prompt ?? question.audioText ?? ""
            let langCode = String(targetLanguageCode.prefix(2))
            do {
                // The sentence is the pronunciation reference only — it never primes recognition.
                let result = try await SpeechService.shared.recognize(utterance, locale: targetLanguageCode,
                                                                      reference: expected.isEmpty ? nil : expected)
                let recognizedText = result.text
                let assessed = result.pronunciation.map { min(max($0.overall / 100, 0), 1) }
                var score = recognizedText.isEmpty ? 0.0 : (assessed ?? 1.0)
                if !expected.isEmpty, let evaluation = await LayRunaAIService.shared.evaluateSpeaking(expectedPhrase: expected, transcript: recognizedText, languageCode: langCode) {
                    score = (evaluation.wordAccuracy * 0.6 + (assessed ?? evaluation.pronunciationScore) * 0.4)
                }
                speakingResults[question.id] = SpeakingResult(
                    recognizedText: recognizedText,
                    score: score
                )
                recordingComplete = true
            } catch {
                // Didn't catch it / connection lost: say so and let them record again.
                voiceMessage = LearnerTurn.message(for: error)
            }
        }
    }
    
    /// Tap while recording: end the turn now.
    func stopRecording() {
        guard isRecording else { return }
        LearnerTurn.shared.end()
    }
    
    /// Screen closed or question changed: close the mic and stop the voice.
    func stopAudio() {
        LearnerTurn.shared.cancel()
        VoiceService.shared.stop()
        isRecording = false
    }
    
    func nextQuestion() {
        stopAudio()
        voiceMessage = nil
        if currentQuestionIndex < questions.count - 1 {
            currentQuestionIndex += 1
            hasPlayedAudio = false
            recordingComplete = false
        }
    }
    
    func previousQuestion() {
        if currentQuestionIndex > 0 {
            currentQuestionIndex -= 1
        }
    }
    
    func skipQuestion() {
        nextQuestion()
    }
    
    // MARK: - Calculate Results
    
    func calculateResults() {
        var correctCount = 0
        var results: [QuestionResultItem] = []
        
        for (index, question) in questions.enumerated() {
            let questionNumber = index + 1
            let promptSummary = question.prompt ?? question.passage ?? question.instruction
            let truncatedPrompt = String(promptSummary.prefix(60)) + (promptSummary.count > 60 ? "…" : "")
            
            if question.type == .speaking {
                let result = speakingResults[question.id]
                let attempted = result != nil
                let userSpoke = result?.recognizedText ?? ""
                let userAnswerDisplay = attempted ? (userSpoke.isEmpty ? "assessment.recorded".localized : userSpoke) : nil
                let correct = (result?.score ?? 0) > 0.5
                if correct { correctCount += 1 }
                results.append(QuestionResultItem(
                    id: question.id,
                    questionNumber: questionNumber,
                    promptSummary: truncatedPrompt,
                    userAnswerText: userAnswerDisplay,
                    correctAnswerText: question.translation ?? question.prompt,
                    isCorrect: correct
                ))
            } else {
                let userAnswerId = answers[question.id]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let correctId = question.correctAnswer?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let isCorrect = userAnswerId == correctId
                if isCorrect { correctCount += 1 }
                let userText = question.options?.first(where: { $0.id.lowercased() == userAnswerId })?.text
                let correctText = question.options?.first(where: { $0.id.lowercased() == correctId })?.text
                results.append(QuestionResultItem(
                    id: question.id,
                    questionNumber: questionNumber,
                    promptSummary: truncatedPrompt,
                    userAnswerText: userText,
                    correctAnswerText: correctText,
                    isCorrect: isCorrect
                ))
            }
        }
        
        questionResults = results
        finalScore = correctCount
        
        // Staircase placement: full range L1→L5. 20 questions. Block 1 (4) → L2, block 2 (8) → L3, block 3 (12) → L4, block 4 (16) → L5.
        func isCorrect(at index: Int) -> Bool {
            guard index < questions.count else { return false }
            let q = questions[index]
            if q.type == .speaking {
                return (speakingResults[q.id]?.score ?? 0) > 0.5
            }
            let uid = answers[q.id]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cid = q.correctAnswer?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return uid == cid
        }
        let block1 = questions.count >= 4 && (0..<4).allSatisfy { isCorrect(at: $0) }   // L1 block
        let block2 = questions.count >= 8 && (0..<8).allSatisfy { isCorrect(at: $0) }   // L1+L2
        let block3 = questions.count >= 12 && (0..<12).allSatisfy { isCorrect(at: $0) }   // through L3
        let block4 = questions.count >= 16 && (0..<16).allSatisfy { isCorrect(at: $0) }   // through L4 → L5
        
        let levelCode: String
        if block4 { levelCode = "L5" }   // passed through level 4 block → place at 5
        else if block3 { levelCode = "L4" }
        else if block2 { levelCode = "L3" }
        else if block1 { levelCode = "L2" }   // passed level 1 block
        else { levelCode = "L1" }
        
        finalLevelCode = levelCode
        placementLevelCode = levelCode
    }
    
    /// Optional: use AI to refine placement level and get a short reason. Updates finalLevelCode and placementReason.
    /// Runs on the `ai-tutor` edge function (`refine_placement`).
    func refineLevelWithAI() async {
        let current = finalLevelCode ?? "L1"
        var easyC = 0, easyT = 0, medC = 0, medT = 0, hardC = 0, hardT = 0
        for (i, q) in questions.enumerated() {
            let correct = i < questionResults.count && questionResults[i].isCorrect
            switch q.difficulty {
            case .easy: easyT += 1; if correct { easyC += 1 }
            case .medium: medT += 1; if correct { medC += 1 }
            case .hard: hardT += 1; if correct { hardC += 1 }
            case .none: break
            }
        }
        let results = AssistPlacementResults(
            correct: finalScore,
            total: questions.count,
            easy: easyT > 0 ? AssistScore(correct: easyC, total: easyT) : nil,
            medium: medT > 0 ? AssistScore(correct: medC, total: medT) : nil,
            hard: hardT > 0 ? AssistScore(correct: hardC, total: hardT) : nil
        )
        let refined: AssistPlacement
        do {
            refined = try await AssistService.shared.refinePlacement(currentLevel: current, results: results)
        } catch {
            print("⚠️ AI placement refinement failed: \(error)")
            return
        }
        await MainActor.run {
            finalLevelCode = refined.level
            placementLevelCode = refined.level
            placementReason = refined.reason
            print("🤖 AI placement: \(refined.level) — \(refined.reason)")
        }
    }
}

// MARK: - AI Question Generator

actor AssessmentQuestionGenerator {
    
    /// Generate assessment questions for any target language
    static func generateQuestions(for language: String, languageCode: String) async -> [AssessmentQuestion] {
        // Use pre-built questions based on language
        // TODO: Add AI generation in future version
        return getFallbackQuestions(for: language, languageCode: languageCode)
    }
    
    /// Get questions for the target language
    private static func getFallbackQuestions(for language: String, languageCode: String) -> [AssessmentQuestion] {
        let langCode = String(languageCode.prefix(2))
        
        switch langCode {
        case "es":
            return spanishQuestions()
        case "fr":
            return frenchQuestions()
        case "de":
            return germanQuestions()
        case "it":
            return italianQuestions()
        case "pt":
            return portugueseQuestions()
        case "ca":
            return catalanQuestions()
        default:
            // Default to Spanish if language not found
            return spanishQuestions()
        }
    }
    
    // MARK: - Fallback Question Sets
    
    private static func spanishQuestions() -> [AssessmentQuestion] {
        return [
            AssessmentQuestion(
                id: "q1", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "¡Buenos días! ¿Cómo estás?",
                options: [
                    AnswerOption(id: "a", text: "Good morning! How are you?"),
                    AnswerOption(id: "b", text: "Good night! Where are you?"),
                    AnswerOption(id: "c", text: "Good afternoon! Who are you?"),
                    AnswerOption(id: "d", text: "Hello! What are you doing?"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q2", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "La playa",
                options: [
                    AnswerOption(id: "a", text: "The mountain"),
                    AnswerOption(id: "b", text: "The beach"),
                    AnswerOption(id: "c", text: "The city"),
                    AnswerOption(id: "d", text: "The forest"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q3", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Yo _____ estudiante.",
                options: [
                    AnswerOption(id: "a", text: "es"),
                    AnswerOption(id: "b", text: "soy"),
                    AnswerOption(id: "c", text: "está"),
                    AnswerOption(id: "d", text: "son"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q4", type: .reading,
                instruction: "Read and answer",
                passage: "María va al supermercado todos los días. Ella compra frutas y verduras para su familia.",
                question: "What does María buy?",
                options: [
                    AnswerOption(id: "a", text: "Meat and fish"),
                    AnswerOption(id: "b", text: "Fruits and vegetables"),
                    AnswerOption(id: "c", text: "Bread and milk"),
                    AnswerOption(id: "d", text: "Candy and soda"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q5", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Tengo hambre",
                options: [
                    AnswerOption(id: "a", text: "I'm tired"),
                    AnswerOption(id: "b", text: "I'm thirsty"),
                    AnswerOption(id: "c", text: "I'm hungry"),
                    AnswerOption(id: "d", text: "I'm cold"),
                ],
                correctAnswer: "c"
            ),
            AssessmentQuestion(
                id: "q6", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "¿Dónde está el baño?",
                options: [
                    AnswerOption(id: "a", text: "Where is the restaurant?"),
                    AnswerOption(id: "b", text: "Where is the bathroom?"),
                    AnswerOption(id: "c", text: "Where is the hotel?"),
                    AnswerOption(id: "d", text: "Where is the bank?"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q7", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Ellos _____ a la escuela.",
                options: [
                    AnswerOption(id: "a", text: "vamos"),
                    AnswerOption(id: "b", text: "vas"),
                    AnswerOption(id: "c", text: "van"),
                    AnswerOption(id: "d", text: "voy"),
                ],
                correctAnswer: "c"
            ),
            AssessmentQuestion(
                id: "q8", type: .speaking,
                instruction: "Read the sentence aloud",
                prompt: "Me gustaría una mesa para dos personas, por favor.",
                translation: "I would like a table for two people, please."
            ),
            AssessmentQuestion(
                id: "q9", type: .reading,
                instruction: "Read and answer",
                passage: "El restaurante abre a las ocho de la mañana y cierra a las diez de la noche. Los domingos está cerrado.",
                question: "When is the restaurant closed?",
                options: [
                    AnswerOption(id: "a", text: "Saturdays"),
                    AnswerOption(id: "b", text: "Sundays"),
                    AnswerOption(id: "c", text: "Mondays"),
                    AnswerOption(id: "d", text: "Never"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q10", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "El trabajo",
                options: [
                    AnswerOption(id: "a", text: "The house"),
                    AnswerOption(id: "b", text: "The school"),
                    AnswerOption(id: "c", text: "The work/job"),
                    AnswerOption(id: "d", text: "The car"),
                ],
                correctAnswer: "c"
            ),
        ]
    }
    
    private static func frenchQuestions() -> [AssessmentQuestion] {
        return [
            AssessmentQuestion(
                id: "q1", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Bonjour! Comment allez-vous?",
                options: [
                    AnswerOption(id: "a", text: "Hello! How are you?"),
                    AnswerOption(id: "b", text: "Goodbye! See you later!"),
                    AnswerOption(id: "c", text: "Good night! Sleep well!"),
                    AnswerOption(id: "d", text: "Thank you! You're welcome!"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q2", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Le chat",
                options: [
                    AnswerOption(id: "a", text: "The dog"),
                    AnswerOption(id: "b", text: "The cat"),
                    AnswerOption(id: "c", text: "The bird"),
                    AnswerOption(id: "d", text: "The fish"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q3", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Je _____ français.",
                options: [
                    AnswerOption(id: "a", text: "suis"),
                    AnswerOption(id: "b", text: "parle"),
                    AnswerOption(id: "c", text: "mange"),
                    AnswerOption(id: "d", text: "bois"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q4", type: .reading,
                instruction: "Read and answer",
                passage: "Marie habite à Paris. Elle travaille dans un café près de la Tour Eiffel. Elle aime son travail.",
                question: "Where does Marie work?",
                options: [
                    AnswerOption(id: "a", text: "In a restaurant"),
                    AnswerOption(id: "b", text: "In a café"),
                    AnswerOption(id: "c", text: "In a museum"),
                    AnswerOption(id: "d", text: "In a hotel"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q5", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "J'ai faim",
                options: [
                    AnswerOption(id: "a", text: "I'm tired"),
                    AnswerOption(id: "b", text: "I'm thirsty"),
                    AnswerOption(id: "c", text: "I'm hungry"),
                    AnswerOption(id: "d", text: "I'm cold"),
                ],
                correctAnswer: "c"
            ),
            AssessmentQuestion(
                id: "q6", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Où est la gare?",
                options: [
                    AnswerOption(id: "a", text: "Where is the restaurant?"),
                    AnswerOption(id: "b", text: "Where is the train station?"),
                    AnswerOption(id: "c", text: "Where is the hotel?"),
                    AnswerOption(id: "d", text: "Where is the airport?"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q7", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Nous _____ au cinéma.",
                options: [
                    AnswerOption(id: "a", text: "allons"),
                    AnswerOption(id: "b", text: "allez"),
                    AnswerOption(id: "c", text: "vont"),
                    AnswerOption(id: "d", text: "vas"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q8", type: .speaking,
                instruction: "Read the sentence aloud",
                prompt: "Je voudrais une table pour deux personnes, s'il vous plaît.",
                translation: "I would like a table for two people, please."
            ),
            AssessmentQuestion(
                id: "q9", type: .reading,
                instruction: "Read and answer",
                passage: "Le musée ouvre à neuf heures du matin et ferme à six heures du soir. Le lundi, il est fermé.",
                question: "When is the museum closed?",
                options: [
                    AnswerOption(id: "a", text: "Sundays"),
                    AnswerOption(id: "b", text: "Mondays"),
                    AnswerOption(id: "c", text: "Saturdays"),
                    AnswerOption(id: "d", text: "Never"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q10", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "La maison",
                options: [
                    AnswerOption(id: "a", text: "The house"),
                    AnswerOption(id: "b", text: "The school"),
                    AnswerOption(id: "c", text: "The office"),
                    AnswerOption(id: "d", text: "The car"),
                ],
                correctAnswer: "a"
            ),
        ]
    }
    
    private static func germanQuestions() -> [AssessmentQuestion] {
        return [
            AssessmentQuestion(
                id: "q1", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Guten Tag! Wie geht es Ihnen?",
                options: [
                    AnswerOption(id: "a", text: "Good day! How are you?"),
                    AnswerOption(id: "b", text: "Good night! Sleep well!"),
                    AnswerOption(id: "c", text: "Goodbye! See you!"),
                    AnswerOption(id: "d", text: "Thank you! You're welcome!"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q2", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Der Hund",
                options: [
                    AnswerOption(id: "a", text: "The cat"),
                    AnswerOption(id: "b", text: "The dog"),
                    AnswerOption(id: "c", text: "The bird"),
                    AnswerOption(id: "d", text: "The mouse"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q3", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Ich _____ Deutsch.",
                options: [
                    AnswerOption(id: "a", text: "bin"),
                    AnswerOption(id: "b", text: "spreche"),
                    AnswerOption(id: "c", text: "esse"),
                    AnswerOption(id: "d", text: "trinke"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q4", type: .reading,
                instruction: "Read and answer",
                passage: "Hans wohnt in Berlin. Er arbeitet als Lehrer in einer Schule. Er mag seine Arbeit sehr.",
                question: "What is Hans's job?",
                options: [
                    AnswerOption(id: "a", text: "Doctor"),
                    AnswerOption(id: "b", text: "Teacher"),
                    AnswerOption(id: "c", text: "Engineer"),
                    AnswerOption(id: "d", text: "Chef"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q5", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Ich habe Hunger",
                options: [
                    AnswerOption(id: "a", text: "I'm tired"),
                    AnswerOption(id: "b", text: "I'm thirsty"),
                    AnswerOption(id: "c", text: "I'm hungry"),
                    AnswerOption(id: "d", text: "I'm cold"),
                ],
                correctAnswer: "c"
            ),
            AssessmentQuestion(
                id: "q6", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Wo ist der Bahnhof?",
                options: [
                    AnswerOption(id: "a", text: "Where is the restaurant?"),
                    AnswerOption(id: "b", text: "Where is the train station?"),
                    AnswerOption(id: "c", text: "Where is the hotel?"),
                    AnswerOption(id: "d", text: "Where is the airport?"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q7", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Wir _____ ins Kino.",
                options: [
                    AnswerOption(id: "a", text: "gehen"),
                    AnswerOption(id: "b", text: "gehst"),
                    AnswerOption(id: "c", text: "geht"),
                    AnswerOption(id: "d", text: "gehe"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q8", type: .speaking,
                instruction: "Read the sentence aloud",
                prompt: "Ich möchte einen Tisch für zwei Personen, bitte.",
                translation: "I would like a table for two people, please."
            ),
            AssessmentQuestion(
                id: "q9", type: .reading,
                instruction: "Read and answer",
                passage: "Das Museum öffnet um neun Uhr morgens und schließt um sechs Uhr abends. Am Montag ist es geschlossen.",
                question: "When is the museum closed?",
                options: [
                    AnswerOption(id: "a", text: "Sundays"),
                    AnswerOption(id: "b", text: "Mondays"),
                    AnswerOption(id: "c", text: "Saturdays"),
                    AnswerOption(id: "d", text: "Never"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q10", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Das Haus",
                options: [
                    AnswerOption(id: "a", text: "The house"),
                    AnswerOption(id: "b", text: "The school"),
                    AnswerOption(id: "c", text: "The office"),
                    AnswerOption(id: "d", text: "The car"),
                ],
                correctAnswer: "a"
            ),
        ]
    }
    
    private static func italianQuestions() -> [AssessmentQuestion] {
        return [
            AssessmentQuestion(
                id: "q1", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Buongiorno! Come stai?",
                options: [
                    AnswerOption(id: "a", text: "Good morning! How are you?"),
                    AnswerOption(id: "b", text: "Good night! Sleep well!"),
                    AnswerOption(id: "c", text: "Goodbye! See you later!"),
                    AnswerOption(id: "d", text: "Thank you! You're welcome!"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q2", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Il gatto",
                options: [
                    AnswerOption(id: "a", text: "The dog"),
                    AnswerOption(id: "b", text: "The cat"),
                    AnswerOption(id: "c", text: "The bird"),
                    AnswerOption(id: "d", text: "The fish"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q3", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Io _____ italiano.",
                options: [
                    AnswerOption(id: "a", text: "sono"),
                    AnswerOption(id: "b", text: "parlo"),
                    AnswerOption(id: "c", text: "mangio"),
                    AnswerOption(id: "d", text: "bevo"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q4", type: .reading,
                instruction: "Read and answer",
                passage: "Marco abita a Roma. Lavora in un ristorante vicino al Colosseo. Gli piace il suo lavoro.",
                question: "Where does Marco work?",
                options: [
                    AnswerOption(id: "a", text: "In a café"),
                    AnswerOption(id: "b", text: "In a restaurant"),
                    AnswerOption(id: "c", text: "In a museum"),
                    AnswerOption(id: "d", text: "In a hotel"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q5", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Ho fame",
                options: [
                    AnswerOption(id: "a", text: "I'm tired"),
                    AnswerOption(id: "b", text: "I'm thirsty"),
                    AnswerOption(id: "c", text: "I'm hungry"),
                    AnswerOption(id: "d", text: "I'm cold"),
                ],
                correctAnswer: "c"
            ),
            AssessmentQuestion(
                id: "q6", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Dov'è la stazione?",
                options: [
                    AnswerOption(id: "a", text: "Where is the restaurant?"),
                    AnswerOption(id: "b", text: "Where is the station?"),
                    AnswerOption(id: "c", text: "Where is the hotel?"),
                    AnswerOption(id: "d", text: "Where is the airport?"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q7", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Noi _____ al cinema.",
                options: [
                    AnswerOption(id: "a", text: "andiamo"),
                    AnswerOption(id: "b", text: "andate"),
                    AnswerOption(id: "c", text: "vanno"),
                    AnswerOption(id: "d", text: "vai"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q8", type: .speaking,
                instruction: "Read the sentence aloud",
                prompt: "Vorrei un tavolo per due persone, per favore.",
                translation: "I would like a table for two people, please."
            ),
            AssessmentQuestion(
                id: "q9", type: .reading,
                instruction: "Read and answer",
                passage: "Il museo apre alle nove di mattina e chiude alle sei di sera. Il lunedì è chiuso.",
                question: "When is the museum closed?",
                options: [
                    AnswerOption(id: "a", text: "Sundays"),
                    AnswerOption(id: "b", text: "Mondays"),
                    AnswerOption(id: "c", text: "Saturdays"),
                    AnswerOption(id: "d", text: "Never"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q10", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "La casa",
                options: [
                    AnswerOption(id: "a", text: "The house"),
                    AnswerOption(id: "b", text: "The school"),
                    AnswerOption(id: "c", text: "The office"),
                    AnswerOption(id: "d", text: "The car"),
                ],
                correctAnswer: "a"
            ),
        ]
    }
    
    private static func portugueseQuestions() -> [AssessmentQuestion] {
        return [
            AssessmentQuestion(
                id: "q1", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Bom dia! Como está?",
                options: [
                    AnswerOption(id: "a", text: "Good morning! How are you?"),
                    AnswerOption(id: "b", text: "Good night! Sleep well!"),
                    AnswerOption(id: "c", text: "Goodbye! See you later!"),
                    AnswerOption(id: "d", text: "Thank you! You're welcome!"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q2", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "O gato",
                options: [
                    AnswerOption(id: "a", text: "The dog"),
                    AnswerOption(id: "b", text: "The cat"),
                    AnswerOption(id: "c", text: "The bird"),
                    AnswerOption(id: "d", text: "The fish"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q3", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Eu _____ português.",
                options: [
                    AnswerOption(id: "a", text: "sou"),
                    AnswerOption(id: "b", text: "falo"),
                    AnswerOption(id: "c", text: "como"),
                    AnswerOption(id: "d", text: "bebo"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q4", type: .reading,
                instruction: "Read and answer",
                passage: "Ana mora em Lisboa. Ela trabalha num café perto do rio. Ela gosta do seu trabalho.",
                question: "Where does Ana work?",
                options: [
                    AnswerOption(id: "a", text: "In a restaurant"),
                    AnswerOption(id: "b", text: "In a café"),
                    AnswerOption(id: "c", text: "In a museum"),
                    AnswerOption(id: "d", text: "In a hotel"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q5", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Tenho fome",
                options: [
                    AnswerOption(id: "a", text: "I'm tired"),
                    AnswerOption(id: "b", text: "I'm thirsty"),
                    AnswerOption(id: "c", text: "I'm hungry"),
                    AnswerOption(id: "d", text: "I'm cold"),
                ],
                correctAnswer: "c"
            ),
            AssessmentQuestion(
                id: "q6", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Onde fica a estação?",
                options: [
                    AnswerOption(id: "a", text: "Where is the restaurant?"),
                    AnswerOption(id: "b", text: "Where is the station?"),
                    AnswerOption(id: "c", text: "Where is the hotel?"),
                    AnswerOption(id: "d", text: "Where is the airport?"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q7", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Nós _____ ao cinema.",
                options: [
                    AnswerOption(id: "a", text: "vamos"),
                    AnswerOption(id: "b", text: "vais"),
                    AnswerOption(id: "c", text: "vão"),
                    AnswerOption(id: "d", text: "vou"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q8", type: .speaking,
                instruction: "Read the sentence aloud",
                prompt: "Queria uma mesa para duas pessoas, por favor.",
                translation: "I would like a table for two people, please."
            ),
            AssessmentQuestion(
                id: "q9", type: .reading,
                instruction: "Read and answer",
                passage: "O museu abre às nove da manhã e fecha às seis da tarde. À segunda-feira está fechado.",
                question: "When is the museum closed?",
                options: [
                    AnswerOption(id: "a", text: "Sundays"),
                    AnswerOption(id: "b", text: "Mondays"),
                    AnswerOption(id: "c", text: "Saturdays"),
                    AnswerOption(id: "d", text: "Never"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q10", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "A casa",
                options: [
                    AnswerOption(id: "a", text: "The house"),
                    AnswerOption(id: "b", text: "The school"),
                    AnswerOption(id: "c", text: "The office"),
                    AnswerOption(id: "d", text: "The car"),
                ],
                correctAnswer: "a"
            ),
        ]
    }
    
    private static func catalanQuestions() -> [AssessmentQuestion] {
        return [
            AssessmentQuestion(
                id: "q1", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "Bon dia! Com estàs?",
                options: [
                    AnswerOption(id: "a", text: "Good morning! How are you?"),
                    AnswerOption(id: "b", text: "Good night! Sleep well!"),
                    AnswerOption(id: "c", text: "Goodbye! See you later!"),
                    AnswerOption(id: "d", text: "Thank you! You're welcome!"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q2", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "El gat",
                options: [
                    AnswerOption(id: "a", text: "The dog"),
                    AnswerOption(id: "b", text: "The cat"),
                    AnswerOption(id: "c", text: "The bird"),
                    AnswerOption(id: "d", text: "The fish"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q3", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Jo _____ català.",
                options: [
                    AnswerOption(id: "a", text: "sóc"),
                    AnswerOption(id: "b", text: "parlo"),
                    AnswerOption(id: "c", text: "menjo"),
                    AnswerOption(id: "d", text: "bec"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q4", type: .reading,
                instruction: "Read and answer",
                passage: "La Maria viu a Barcelona. Treballa en un restaurant prop de la platja. Li agrada la seva feina.",
                question: "Where does Maria work?",
                options: [
                    AnswerOption(id: "a", text: "In a café"),
                    AnswerOption(id: "b", text: "In a restaurant"),
                    AnswerOption(id: "c", text: "In a museum"),
                    AnswerOption(id: "d", text: "In a hotel"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q5", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "Tinc gana",
                options: [
                    AnswerOption(id: "a", text: "I'm tired"),
                    AnswerOption(id: "b", text: "I'm thirsty"),
                    AnswerOption(id: "c", text: "I'm hungry"),
                    AnswerOption(id: "d", text: "I'm cold"),
                ],
                correctAnswer: "c"
            ),
            AssessmentQuestion(
                id: "q6", type: .listening,
                instruction: "Listen and select what you hear",
                audioText: "On és l'estació?",
                options: [
                    AnswerOption(id: "a", text: "Where is the restaurant?"),
                    AnswerOption(id: "b", text: "Where is the station?"),
                    AnswerOption(id: "c", text: "Where is the hotel?"),
                    AnswerOption(id: "d", text: "Where is the airport?"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q7", type: .grammar,
                instruction: "Complete the sentence",
                prompt: "Nosaltres _____ al cinema.",
                options: [
                    AnswerOption(id: "a", text: "anem"),
                    AnswerOption(id: "b", text: "aneu"),
                    AnswerOption(id: "c", text: "van"),
                    AnswerOption(id: "d", text: "vas"),
                ],
                correctAnswer: "a"
            ),
            AssessmentQuestion(
                id: "q8", type: .speaking,
                instruction: "Read the sentence aloud",
                prompt: "Voldria una taula per a dues persones, si us plau.",
                translation: "I would like a table for two people, please."
            ),
            AssessmentQuestion(
                id: "q9", type: .reading,
                instruction: "Read and answer",
                passage: "El museu obre a les nou del matí i tanca a les sis de la tarda. El dilluns està tancat.",
                question: "When is the museum closed?",
                options: [
                    AnswerOption(id: "a", text: "Sundays"),
                    AnswerOption(id: "b", text: "Mondays"),
                    AnswerOption(id: "c", text: "Saturdays"),
                    AnswerOption(id: "d", text: "Never"),
                ],
                correctAnswer: "b"
            ),
            AssessmentQuestion(
                id: "q10", type: .vocabulary,
                instruction: "Select the correct translation",
                prompt: "La casa",
                options: [
                    AnswerOption(id: "a", text: "The house"),
                    AnswerOption(id: "b", text: "The school"),
                    AnswerOption(id: "c", text: "The office"),
                    AnswerOption(id: "d", text: "The car"),
                ],
                correctAnswer: "a"
            ),
        ]
    }
}

// MARK: - Data Models

struct AssessmentQuestion: Identifiable {
    let id: String
    let type: QuestionType
    let instruction: String
    var prompt: String?
    var audioText: String?
    var passage: String?
    var question: String?
    var translation: String?
    var options: [AnswerOption]?
    var correctAnswer: String?
    /// Used for adaptive assessment and weighted scoring
    var difficulty: PlacementDifficulty?
}

enum QuestionType: String, Codable {
    case listening
    case vocabulary
    case grammar
    case reading
    case speaking
}

struct AnswerOption: Identifiable {
    let id: String
    let text: String
}

struct SpeakingResult {
    let recognizedText: String
    let score: Double
}

/// Per-question result for showing what the user got wrong
struct QuestionResultItem: Identifiable {
    let id: String
    let questionNumber: Int
    let promptSummary: String
    let userAnswerText: String?
    let correctAnswerText: String?
    let isCorrect: Bool
}

// MARK: - Assessment Question View

struct AssessmentQuestionView: View {
    @ObservedObject var viewModel: AssessmentViewModel
    @ObservedObject private var localization = LocalizationService.shared
    
    // Helper to localize instruction text
    private func localizedInstruction(_ instruction: String) -> String {
        switch instruction {
        case "Listen and select what you hear":
            return "assessment.instruction_listen".localized
        case "Select the correct translation":
            return "assessment.instruction_translate".localized
        case "Complete the sentence":
            return "assessment.instruction_complete".localized
        case "Read and answer":
            return "assessment.instruction_read".localized
        case "Read the sentence aloud":
            return "assessment.instruction_speak".localized
        default:
            return instruction
        }
    }

    // Fallback: template key → base language (when option text is still in canonical form)
    // Universal generator already outputs options in base language; this supports legacy/edge cases.
    private let answerTranslations: [String: String] = [
        // Greetings
        "Hello! How are you?": "¡Hola! ¿Cómo estás?",
        "Good morning! How are you?": "¡Buenos días! ¿Cómo estás?",
        "Good day! How are you?": "¡Buen día! ¿Cómo estás?",
        "Good afternoon! Who are you?": "¡Buenas tardes! ¿Quién eres?",
        "Good night! Sleep well!": "¡Buenas noches! ¡Que duermas bien!",
        "Good night! Where are you?": "¡Buenas noches! ¿Dónde estás?",
        "Goodbye! See you later!": "¡Adiós! ¡Hasta luego!",
        "Goodbye! See you!": "¡Adiós! ¡Nos vemos!",
        "Hello! What are you doing?": "¡Hola! ¿Qué haces?",
        "Thank you! You're welcome!": "¡Gracias! ¡De nada!",
        
        // Feelings
        "I'm hungry": "Tengo hambre",
        "I'm thirsty": "Tengo sed",
        "I'm tired": "Estoy cansado",
        "I'm cold": "Tengo frío",
        
        // Places
        "The beach": "La playa",
        "The mountain": "La montaña",
        "The city": "La ciudad",
        "The forest": "El bosque",
        "The house": "La casa",
        "The school": "La escuela",
        "The office": "La oficina",
        "The work/job": "El trabajo",
        "In a restaurant": "En un restaurante",
        "In a hotel": "En un hotel",
        "In a café": "En un café",
        "In a museum": "En un museo",
        
        // Animals/Objects
        "The cat": "El gato",
        "The dog": "El perro",
        "The bird": "El pájaro",
        "The fish": "El pez",
        "The mouse": "El ratón",
        "The car": "El coche",
        
        // Questions
        "Where is the bathroom?": "¿Dónde está el baño?",
        "Where is the restaurant?": "¿Dónde está el restaurante?",
        "Where is the hotel?": "¿Dónde está el hotel?",
        "Where is the station?": "¿Dónde está la estación?",
        "Where is the train station?": "¿Dónde está la estación de tren?",
        "Where is the airport?": "¿Dónde está el aeropuerto?",
        "Where is the bank?": "¿Dónde está el banco?",
        
        // Professions
        "Doctor": "Médico",
        "Teacher": "Profesor",
        "Engineer": "Ingeniero",
        "Chef": "Chef",
        
        // Food
        "Fruits and vegetables": "Frutas y verduras",
        "Bread and milk": "Pan y leche",
        "Meat and fish": "Carne y pescado",
        "Candy and soda": "Dulces y refrescos",
        
        // Days
        "Mondays": "Los lunes",
        "Saturdays": "Los sábados",
        "Sundays": "Los domingos",
        "Never": "Nunca",
    ]
    
    // Ensure option text is shown in base language (when it arrives in canonical/template form)
    private func translateAnswer(_ text: String) -> String {
        let baseLanguage = UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "en-US"
        if baseLanguage.hasPrefix("es") {
            return answerTranslations[text] ?? text
        }
        // Options from universal generator are already in base language; return as-is.
        return text
    }

    var onComplete: () -> Void
    var onExit: () -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Button(action: onExit) {
                    Image(systemName: "xmark")
                        .font(.title2)
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                }
                
                Spacer()
                
                // Question counter
                if let question = viewModel.currentQuestion {
                    Text("assessment.question_of".localized(with: ["current": String(viewModel.currentQuestionIndex + 1), "total": String(viewModel.questions.count)]))
                        .font(.headline)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                }
                
                Spacer()
                
                // Skip button
                Button("assessment.skip".localized) {
                    viewModel.skipQuestion()
                }
                .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
            .padding()
            
            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(LayRunaTheme.Gold.surface)
                        .frame(height: 4)
                    
                    Rectangle()
                        .fill(LayRunaTheme.Gold.primary)
                        .frame(width: geo.size.width * viewModel.progress, height: 4)
                }
            }
            .frame(height: 4)
            .padding(.horizontal)
            
            Spacer()
            
            // Question content
            if let question = viewModel.currentQuestion {
                questionContent(for: question)
                    .padding()
            }
            
            Spacer()
            
            // Continue button
            if viewModel.currentQuestionIndex == viewModel.questions.count - 1 {
                Button(action: {
                    viewModel.calculateResults()
                    onComplete()
                }) {
                    Text("assessment.finish".localized)
                        .font(.headline)
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.yellow)
                        .cornerRadius(12)
                }
                .padding()
                .disabled(!viewModel.canContinue)
                .opacity(viewModel.canContinue ? 1 : 0.5)
            } else {
                Button(action: {
                    viewModel.nextQuestion()
                }) {
                    Text("assessment.continue".localized)
                        .font(.headline)
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.yellow)
                        .cornerRadius(12)
                }
                .padding()
                .disabled(!viewModel.canContinue)
                .opacity(viewModel.canContinue ? 1 : 0.5)
            }
        }
        .id(localization.languageChangeID)  // ✅ Force re-render when strings change
    }
    
    @ViewBuilder
    private func questionContent(for question: AssessmentQuestion) -> some View {
        switch question.type {
        case .listening:
            listeningQuestion(question)
        case .vocabulary:
            vocabularyQuestion(question)
        case .grammar:
            grammarQuestion(question)
        case .reading:
            readingQuestion(question)
        case .speaking:
            speakingQuestion(question)
        }
    }
    
    // MARK: - Question Type Views
    
    private func listeningQuestion(_ question: AssessmentQuestion) -> some View {
        VStack(spacing: 24) {
            Text(localizedInstruction(question.instruction))
                .font(.headline)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            // Play button
            Button(action: {
                viewModel.playAudio()
            }) {
                HStack {
                    Image(systemName: viewModel.isPlayingAudio ? "speaker.wave.3.fill" : "play.circle.fill")
                        .font(.system(size: 40))
                    Text(viewModel.hasPlayedAudio ? "assessment.play_again".localized : "assessment.play_audio".localized)
                        .font(.headline)
                }
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
                .padding()
                .background(Color.blue.opacity(0.3))
                .cornerRadius(12)
            }
            .disabled(viewModel.isPlayingAudio)
            
            if let message = viewModel.voiceMessage {
                Text(message)
                    .font(.caption)
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
            
            // Options
            if let options = question.options {
                VStack(spacing: 12) {
                    ForEach(options) { option in
                        optionButton(option, questionId: question.id)
                    }
                }
            }
        }
    }
    
    private func vocabularyQuestion(_ question: AssessmentQuestion) -> some View {
        VStack(spacing: 24) {
            Text(localizedInstruction(question.instruction))
                .font(.headline)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            Text(question.prompt ?? "")
                .font(.system(size: 32, weight: .bold))
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
                .padding()
                .frame(maxWidth: .infinity)
                .background(LayRunaTheme.Gold.surface.opacity(0.6))
                .cornerRadius(12)
            
            if let options = question.options {
                VStack(spacing: 12) {
                    ForEach(options) { option in
                        optionButton(option, questionId: question.id)
                    }
                }
            }
        }
    }
    
    private func grammarQuestion(_ question: AssessmentQuestion) -> some View {
        VStack(spacing: 24) {
            Text(localizedInstruction(question.instruction))
                .font(.headline)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            Text(question.prompt ?? "")
                .font(.system(size: 24, weight: .medium))
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
                .padding()
                .frame(maxWidth: .infinity)
                .background(LayRunaTheme.Gold.surface.opacity(0.6))
                .cornerRadius(12)
            
            if let options = question.options {
                VStack(spacing: 12) {
                    ForEach(options) { option in
                        optionButton(option, questionId: question.id)
                    }
                }
            }
        }
    }
    
    private func readingQuestion(_ question: AssessmentQuestion) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                Text(localizedInstruction(question.instruction))
                    .font(.headline)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                
                // Passage
                Text(question.passage ?? "")
                    .font(.body)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LayRunaTheme.Gold.surface.opacity(0.6))
                    .cornerRadius(12)
                
                // Question
                Text(question.question ?? "")
                    .font(.headline)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                
                // Options
                if let options = question.options {
                    VStack(spacing: 12) {
                        ForEach(options) { option in
                            optionButton(option, questionId: question.id)
                        }
                    }
                }
            }
        }
    }
    
    private func speakingQuestion(_ question: AssessmentQuestion) -> some View {
        VStack(spacing: 24) {
            Text(localizedInstruction(question.instruction))
                .font(.headline)
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
            
            // Sentence to read
            Text(question.prompt ?? "")
                .font(.system(size: 24, weight: .medium))
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity)
                .background(LayRunaTheme.Gold.surface.opacity(0.6))
                .cornerRadius(12)
            
            // Translation hint
            if let translation = question.translation {
                Text(translation)
                    .font(.subheadline)
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    .italic()
            }
            
            // Recording button — high contrast so it’s always visible
            Button(action: {
                if viewModel.isRecording {
                    viewModel.stopRecording()
                } else {
                    viewModel.startRecording()
                }
            }) {
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(viewModel.isRecording ? Color.red : LayRunaTheme.Gold.primary)
                            .frame(width: 100, height: 100)
                            .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)
                        Image(systemName: viewModel.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 44))
                            .foregroundColor(.white)
                    }
                    Text(viewModel.isRecording ? "assessment.tap_to_stop".localized : "assessment.tap_to_record".localized)
                        .font(.headline)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                }
                .padding(.vertical, 8)
            }
            .disabled(viewModel.isProcessing)
            
            if viewModel.isProcessing {
                ProgressView()
                    .tint(LayRunaTheme.Gold.primary)
            }
            
            if let message = viewModel.voiceMessage {
                Text(message)
                    .font(.caption)
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
            
            // Show result if available
            if let result = viewModel.speakingResults[question.id] {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.green)
                    Text("assessment.recorded".localized)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    if !result.recognizedText.isEmpty {
                        Text("assessment.you_said".localized(with: ["text": result.recognizedText]))
                            .font(.caption)
                            .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    }
                }
            }
        }
    }
    
    private func optionButton(_ option: AnswerOption, questionId: String) -> some View {
        let isSelected = viewModel.answers[questionId] == option.id
        
        return Button(action: {
            viewModel.selectAnswer(option.id)
        }) {
            HStack {
                Text(option.id.uppercased())
                    .font(.headline)
                    .foregroundColor(isSelected ? LayRunaTheme.Gold.backgroundDeep : LayRunaTheme.Gold.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(isSelected ? LayRunaTheme.Gold.primary : LayRunaTheme.Gold.surface)
                    .cornerRadius(15)
                
                Text(translateAnswer(option.text))
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                
                Spacer()
                
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(LayRunaTheme.Gold.primary)
                }
            }
            .padding()
            .background(isSelected ? LayRunaTheme.Gold.primary.opacity(0.2) : LayRunaTheme.Gold.surface.opacity(0.6))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? LayRunaTheme.Gold.primary : Color.clear, lineWidth: 2)
            )
        }
    }
}

// MARK: - Results View

struct AssessmentResultsView: View {
    @ObservedObject var viewModel: AssessmentViewModel
    @ObservedObject private var localization = LocalizationService.shared
    var onContinue: () -> Void
    
    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            
            // Badge/Icon
            ZStack {
                Circle()
                    .fill(Color.yellow.opacity(0.2))
                    .frame(width: 120, height: 120)
                
                Image(systemName: levelIcon)
                    .font(.system(size: 50))
                    .foregroundColor(.yellow)
            }
            
            // Level result
            VStack(spacing: 8) {
                Text("assessment.your_level".localized)
                    .font(.headline)
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
                
                Text(levelName)
                    .font(.system(size: 36, weight: .bold))
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                
                Text(levelDescription)
                    .font(.body)
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                if let reason = viewModel.placementReason, !reason.isEmpty {
                    Text(reason)
                        .font(.caption)
                        .foregroundColor(LayRunaTheme.Gold.textMuted)
                        .italic()
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.top, 4)
                }
            }
            .task {
                await viewModel.refineLevelWithAI()
            }
            
            // Score
            VStack(spacing: 4) {
                Text("\(viewModel.finalScore)/\(viewModel.questions.count)")
                    .font(.title)
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                Text("assessment.questions_correct".localized)
                    .font(.caption)
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
            .padding()
            .background(LayRunaTheme.Gold.surface.opacity(0.6))
            .cornerRadius(12)
            
            // What you got wrong (review incorrect answers)
            let incorrect = viewModel.questionResults.filter { !$0.isCorrect }
            if !incorrect.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("assessment.review_incorrect".localized)
                        .font(.headline)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(incorrect) { item in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("\(item.promptSummary)")
                                        .font(.subheadline)
                                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                                    // Always show Correct answer first, then You answered
                                    if let correct = item.correctAnswerText {
                                        HStack(alignment: .top, spacing: 6) {
                                            Text("assessment.correct_answer".localized)
                                                .font(.caption)
                                                .foregroundColor(LayRunaTheme.Gold.textMuted)
                                            Text(correct)
                                                .font(.caption)
                                                .foregroundColor(LayRunaTheme.Gold.primary)
                                                .fontWeight(.medium)
                                        }
                                    }
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("assessment.your_answer".localized)
                                            .font(.caption)
                                            .foregroundColor(LayRunaTheme.Gold.textMuted)
                                        Text(item.userAnswerText ?? "—")
                                            .font(.caption)
                                            .foregroundColor(.red)
                                    }
                                }
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(LayRunaTheme.Gold.surface.opacity(0.5))
                                .cornerRadius(10)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                }
                .padding(.horizontal)
            }
            
            Spacer()
            
            // Continue button
            Button(action: onContinue) {
                Text("assessment.start_learning".localized)
                    .font(.headline)
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.yellow)
                    .cornerRadius(12)
            }
            .padding()
        }
        .padding()
        .id(localization.languageChangeID)  // ✅ Force re-render when strings change
    }
    
    private var levelIcon: String {
        switch viewModel.finalLevelCode {
        case "L5": return "star.circle.fill"
        case "L4": return "flame.circle.fill"
        case "L3": return "flame.fill"
        case "L2": return "leaf.fill"
        case "L1b": return "flame.fill"
        case "L1a": return "leaf.fill"
        default: return "sparkles"
        }
    }
    
    private var levelName: String {
        switch viewModel.finalLevelCode {
        case "L5": return "assessment.level.level_5".localized
        case "L4": return "assessment.level.level_4".localized
        case "L3": return "assessment.level.level_3".localized
        case "L2": return "assessment.level.level_2".localized
        case "L1": return "assessment.level.complete_beginner".localized
        case "L1b": return "assessment.level.upper_beginner".localized
        case "L1a": return "assessment.level.beginner".localized
        default: return "assessment.level.complete_beginner".localized
        }
    }
    
    private var levelDescription: String {
        switch viewModel.finalLevelCode {
        case "L5": return "assessment.desc.level_5".localized
        case "L4": return "assessment.desc.level_4".localized
        case "L3": return "assessment.desc.level_3".localized
        case "L2": return "assessment.desc.level_2".localized
        case "L1": return "assessment.desc.complete_beginner".localized
        case "L1b": return "assessment.desc.upper_beginner".localized
        case "L1a": return "assessment.desc.beginner".localized
        default: return "assessment.desc.complete_beginner".localized
        }
    }
}

// MARK: - Preview

#Preview {
    LayRunaAssessmentContainer(didCompletePlacement: .constant(false))
}
