//
//  LocalizationService.swift
//  LayRuna
//
//  FIXED: Now properly loads 483 strings from JSON files in Resources/
//  Fallback: Uses hardcoded 99 strings if JSON fails to load
//

import Foundation
import SwiftUI
import Combine

@MainActor
final class LocalizationService: ObservableObject {
    
    static let shared = LocalizationService()
    
    @Published var currentLanguage: String = "en"
    @Published var languageChangeID = UUID()
    
    /// Returns the full language name for the current language
    /// Used for AI prompts and display purposes
    var currentLanguageName: String {
        switch currentLanguage {
        case "en": return "English"
        case "es": return "Spanish"
        case "ca": return "Catalan"
        case "fr": return "French"
        case "de": return "German"
        case "it": return "Italian"
        case "pt": return "Portuguese"
        case "ja": return "Japanese"
        case "ko": return "Korean"
        case "zh": return "Chinese"
        default: return "English"
        }
    }
    
    private var stringCache: [String: [String: String]] = [:]
    
    private init() {
        currentLanguage = Locale.current.language.languageCode?.identifier ?? "en"
        
        // STEP 1: Load from JSON files (primary source)
        loadFromJSONFiles()
        
        // STEP 2: Load hardcoded strings (backup fallback)
        loadHardcodedFallback()
        
        // STEP 3: Report status
        reportLoadingStatus()
    }
    
    func localized(_ key: String) -> String {
        // Try current language
        if let value = stringCache[currentLanguage]?[key] {
            return value
        }
        // Fallback to English
        if let value = stringCache["en"]?[key] {
            return value
        }
        // Last resort: show key (makes missing translations obvious)
        print("⚠️ Missing translation: \(key) in \(currentLanguage)")
        return key
    }
    
    func localized(_ key: String, with parameters: [String: String]) -> String {
        var result = localized(key)
        for (placeholder, value) in parameters {
            result = result.replacingOccurrences(of: "{\(placeholder)}", with: value)
        }
        return result
    }
    
    func localizedWithFallback(_ key: String) -> String {
        return localized(key)
    }
    
    func setLanguage(_ languageCode: String) {
        let newLang = String(languageCode.prefix(2))
        guard newLang != currentLanguage else { return }
        
        currentLanguage = newLang
        languageChangeID = UUID()
        UserDefaults.standard.set(currentLanguage, forKey: "LayRuna_ui_language")
        
        // Clear today's plan cache so it rebuilds in the new language next time
        UserDefaults.standard.removeObject(forKey: "LayRuna_todays_plan")
        UserDefaults.standard.removeObject(forKey: "LayRuna_todays_plan_date")
        
        print("🌍 Language changed to: \(currentLanguage)")
        print("   Available strings: \(stringCache[currentLanguage]?.count ?? 0)")
    }
    
    // MARK: - JSON Loading (Primary Source)
    
    private func loadFromJSONFiles() {
        let languages = ["en", "es", "ca", "de", "fr", "it", "ja", "ko", "pt", "zh"]
        
        print("📦 Loading localization from JSON files...")
        
        for lang in languages {
            var allStrings: [String: String] = [:]
            
            // Load main strings file
            if let url = Bundle.main.url(forResource: "strings_\(lang)", withExtension: "json") {
                do {
                    let data = try Data(contentsOf: url)
                    let json = try JSONSerialization.jsonObject(with: data) as? [String: String]
                    
                    if let strings = json {
                        allStrings = strings
                        print("✅ Loaded \(strings.count) main strings for \(lang)")
                    }
                } catch {
                    print("⚠️ Failed to parse strings_\(lang).json: \(error)")
                }
            } else {
                print("⚠️ strings_\(lang).json not found in bundle")
            }
            
            // Load tutorial strings file (if exists)
            if let tutorialURL = Bundle.main.url(forResource: "strings_tutorial_\(lang)", withExtension: "json") {
                do {
                    let data = try Data(contentsOf: tutorialURL)
                    let json = try JSONSerialization.jsonObject(with: data) as? [String: String]
                    
                    if let tutorialStrings = json {
                        // Merge tutorial strings into main strings
                        allStrings.merge(tutorialStrings) { (_, new) in new }
                        print("✅ Loaded \(tutorialStrings.count) tutorial strings for \(lang)")
                    }
                } catch {
                    print("⚠️ Failed to parse strings_tutorial_\(lang).json: \(error)")
                }
            }
            
            // Save merged strings
            if !allStrings.isEmpty {
                stringCache[lang] = allStrings
            }
        }
    }
    
    // MARK: - Hardcoded Fallback (Backup)
    
    private func loadHardcodedFallback() {
        print("🔄 Loading hardcoded fallback strings...")
        
        // Only add hardcoded strings for keys that don't exist from JSON
        for (lang, strings) in Self.hardcodedStrings {
            if stringCache[lang] == nil {
                // JSON didn't load for this language, use hardcoded
                stringCache[lang] = strings
                print("⚠️ Using hardcoded fallback for \(lang) (\(strings.count) strings)")
            } else {
                // Merge hardcoded strings into JSON (in case JSON is missing some keys)
                var merged = stringCache[lang]!
                for (key, value) in strings {
                    if merged[key] == nil {
                        merged[key] = value
                    }
                }
                stringCache[lang] = merged
            }
        }
    }
    
    // MARK: - Status Reporting
    
    private func reportLoadingStatus() {
        print("\n📊 LOCALIZATION STATUS:")
        print("   Current language: \(currentLanguage)")
        print("   Languages loaded: \(stringCache.keys.sorted().joined(separator: ", "))")
        for (lang, strings) in stringCache.sorted(by: { $0.key < $1.key }) {
            let source = strings.count > 100 ? "JSON" : "Hardcoded"
            print("   - \(lang): \(strings.count) strings (\(source))")
        }
        print("   Total translation keys: \(stringCache[currentLanguage]?.count ?? 0)")
        print("")
    }
    
    // MARK: - Validation (For Debugging)
    
    func validateCoverage() -> [String: Int] {
        var coverage: [String: Int] = [:]
        for (lang, strings) in stringCache {
            coverage[lang] = strings.count
        }
        return coverage
    }
    
    func findMissingKeys(in language: String) -> [String] {
        guard let englishStrings = stringCache["en"],
              let targetStrings = stringCache[language] else {
            return []
        }
        
        let englishKeys = Set(englishStrings.keys)
        let targetKeys = Set(targetStrings.keys)
        
        return Array(englishKeys.subtracting(targetKeys)).sorted()
    }
    
    // MARK: - HARDCODED STRINGS (Fallback Only)
    
    static let hardcodedStrings: [String: [String: String]] = [
        "en": [
            // Brand
            "brand.tagline": "AI-Powered Language Learning",
            "brand.tagline_full": "AI-Powered Language Learning",
            
            // Onboarding
            "onboarding.continue": "Continue",
            "onboarding.get_started": "Get Started",
            "onboarding.skip": "Skip",
            "onboarding.popular": "Popular",
            "onboarding.native": "Native",
            "onboarding.feature_ai_tutor": "AI Tutors",
            "onboarding.feature_conversations": "Real Conversations",
            "onboarding.feature_tips": "Personalized Tips",
            "onboarding.experience_never": "Never studied",
            "onboarding.experience_basics": "Know basics",
            "onboarding.experience_conversational": "Can hold conversations",
            "onboarding.experience_advanced": "Advanced level",
            "onboarding.method_none": "Haven't studied yet",
            "onboarding.method_apps": "Language apps",
            "onboarding.method_classes": "Classes or courses",
            "onboarding.method_self_study": "Self-study",
            "onboarding.method_immersion": "Living abroad",
            "onboarding.speaking_not_comfortable": "Not comfortable",
            "onboarding.speaking_somewhat": "Somewhat comfortable",
            "onboarding.speaking_very": "Very comfortable",
            "onboarding.journey.title": "WHAT TO EXPECT",
            "onboarding.journey.subtitle": "Here’s your setup journey for learning {language}",
            "onboarding.journey.step1": "Choose your languages",
            "onboarding.journey.step1_detail": "You’ve set the language you speak and the one you’re learning.",
            "onboarding.journey.step2": "Learn how the app works",
            "onboarding.journey.step2_detail": "You’ll try flashcards yourself and see speaking, Café, and games.",
            "onboarding.journey.step3": "Quick level check",
            "onboarding.journey.step3_detail": "A short check so we start you at the right place.",
            "onboarding.journey.step4": "Start learning",
            "onboarding.journey.step4_detail": "You’ll land on your first deck and can study right away.",
            
            // Placement
            "placement.about_you": "About You",
            "placement.tell_us": "Tell us about your experience",
            "placement.journey": "Your Learning Journey",
            "placement.studied_before": "Have you studied this language before?",
            "placement.learned_before": "What have you learned?",
            "placement.speaking_comfort": "How comfortable are you speaking?",
            "placement.optional": "Optional",
            "placement.find_your_level": "Find Your Level",
            "placement.level": "Level",
            "placement.what_to_expect": "What to Expect",
            "placement.duration": "Duration",
            "placement.listen_speak": "Listen & Speak",
            "placement.question_count": "Question Count",
            "placement.after_assessment": "After this, you'll start at the right deck for your level.",
            "placement.start_assessment": "Start Assessment",
            "placement.complete_beginner": "Complete Beginner",
            "placement.continue_to_assessment": "Continue to Assessment",
            
            // Assessment
            "assessment.instruction_listen": "Listen and select what you hear",
            "assessment.instruction_translate": "Select the correct translation",
            "assessment.instruction_complete": "Complete the sentence",
            "assessment.instruction_read": "Read and answer",
            "assessment.instruction_speak": "Read the sentence aloud",
            "assessment.instruction_say_following": "Say the following:",
            "assessment.continue": "Continue",
            "assessment.skip": "Skip",
            "assessment.finish": "Finish",
            "assessment.preparing": "Preparing your assessment...",
            "assessment.generating": "Generating questions...",
            "assessment.question_of": "Question {current} of {total}",
            "assessment.play_audio": "Play Audio",
            "assessment.play_again": "Play Again",
            "assessment.you_said": "You said:",
            "assessment.recorded": "Recorded",
            "assessment.questions_correct": "{count} of {total} correct",
            "assessment.review_incorrect": "Review what you missed",
            "assessment.your_answer": "Your answer:",
            "assessment.correct_answer": "Correct answer:",
            "assessment.tap_to_record": "Tap to Record",
            "assessment.tap_to_stop": "Tap to Stop",
            "assessment.your_level": "Your Level",
            "assessment.level.level_2": "Level 2",
            "assessment.level.level_3": "Level 3",
            "assessment.level.level_4": "Level 4",
            "assessment.level.level_5": "Level 5",
            "assessment.desc.level_2": "You passed the first block. Solid start.",
            "assessment.desc.level_3": "You passed through Level 3. Great progress.",
            "assessment.desc.level_4": "Strong grasp through Level 4. Keep building.",
            "assessment.desc.level_5": "You aced the assessment. Ready for advanced content.",
            "assessment.start_learning": "Start Learning",
            "assessment.level.complete_beginner": "Complete Beginner",
            "assessment.level.beginner": "Beginner",
            "assessment.level.upper_beginner": "Upper Beginner",
            "assessment.level.intermediate": "Intermediate",
            "assessment.desc.complete_beginner": "Perfect starting point for your journey",
            "assessment.desc.beginner": "You know some basics",
            "assessment.desc.upper_beginner": "Building solid foundations",
            "assessment.desc.intermediate": "Strong conversational skills",
            
            // Tutorial
            "tutorial.button.skip": "Skip",
            "tutorial.button.continue": "Continue",
            "tutorial.button.get_started": "Get Started",
            "tutorial.welcome.title": "Welcome to LayRuna",
            "tutorial.welcome.subtitle": "Learn {language} through AI-powered conversations",
            "tutorial.feature.flashcards": "Flashcards",
            "tutorial.feature.conversation": "Conversation",
            "tutorial.feature.progress": "Progress",
            "tutorial.flashcards.step": "STEP 1",
            "tutorial.flashcards.title": "Learn with Flashcards",
            "tutorial.flashcards.instruction": "Study new words and phrases at your own pace",
            "tutorial.flashcards.hint": "Tap the card to flip",
            "tutorial.speak.step": "STEP 2",
            "tutorial.speak.title": "Practice Speaking",
            "tutorial.speak.instruction": "Speak out loud to practice pronunciation",
            "tutorial.speak.hint": "Tap the microphone",
            "tutorial.cafe.step": "STEP 3",
            "tutorial.cafe.title": "Talk with AI Tutors",
            "tutorial.cafe.instruction": "Have real conversations in the LayRuna Café",
            "tutorial.cafe.hint": "Choose your tutor",
            "tutorial.games.step": "STEP 4",
            "tutorial.games.title": "Play Games",
            "tutorial.games.instruction": "Make learning fun with interactive games",
            "tutorial.games.hint": "Tap to play",
            "tutorial.progress.step": "STEP 5",
            "tutorial.progress.title": "Track Your Progress",
            "tutorial.progress.instruction": "See your improvement over time",
            "tutorial.progress.hint": "Build your streak",
            "tutorial.expect.intro": "Next you’ll see how the app works: you’ll try a flashcard like in real study, then we’ll show speaking, Café, games, and progress. Takes about 2 minutes.",
            "tutorial.flashcards.sim_prompt_flip": "Tap the card to see the translation — just like in the app.",
            "tutorial.flashcards.sim_prompt_rate": "Rate how well you knew it. You’ll do this after every card when you study.",
            "tutorial.flashcards.sim_done": "That’s exactly what you’ll do when you study. Tap Continue.",
            
            // Tabs
            "tabs.home": "Home",
            "tabs.study": "Study",
            "tabs.decks": "Decks",
            "tabs.cafe": "Café",
            "tabs.profile": "Profile",
            
            // Misc
            "greeting": "Hello",
            "key": "Key",
        ],
        
        "es": [
            // Brand
            "brand.tagline": "Aprendizaje de Idiomas con IA",
            "brand.tagline_full": "Aprendizaje de Idiomas con IA",
            
            // Onboarding
            "onboarding.continue": "Continuar",
            "onboarding.get_started": "Comenzar",
            "onboarding.skip": "Omitir",
            "onboarding.popular": "Popular",
            "onboarding.native": "Nativo",
            "onboarding.feature_ai_tutor": "Tutores IA",
            "onboarding.feature_conversations": "Conversaciones Reales",
            "onboarding.feature_tips": "Consejos Personalizados",
            "onboarding.experience_never": "Nunca he estudiado",
            "onboarding.experience_basics": "Conozco lo básico",
            "onboarding.experience_conversational": "Puedo conversar",
            "onboarding.experience_advanced": "Nivel avanzado",
            "onboarding.method_none": "Aún no he estudiado",
            "onboarding.method_apps": "Aplicaciones de idiomas",
            "onboarding.method_classes": "Clases o cursos",
            "onboarding.method_self_study": "Auto-estudio",
            "onboarding.method_immersion": "Vivir en el extranjero",
            "onboarding.speaking_not_comfortable": "No cómodo",
            "onboarding.speaking_somewhat": "Algo cómodo",
            "onboarding.speaking_very": "Muy cómodo",
            "onboarding.journey.title": "QUÉ ESPERAR",
            "onboarding.journey.subtitle": "Así es tu proceso para aprender {language}",
            "onboarding.journey.step1": "Elegir tus idiomas",
            "onboarding.journey.step1_detail": "Ya configuraste el idioma que hablas y el que quieres aprender.",
            "onboarding.journey.step2": "Aprender cómo funciona la app",
            "onboarding.journey.step2_detail": "Probarás las tarjetas tú mismo y verás hablar, Café y juegos.",
            "onboarding.journey.step3": "Prueba rápida de nivel",
            "onboarding.journey.step3_detail": "Una breve prueba para empezar en el lugar adecuado.",
            "onboarding.journey.step4": "Empezar a aprender",
            "onboarding.journey.step4_detail": "Llegarás a tu primer mazo y podrás estudiar enseguida.",
            
            // Placement
            "placement.about_you": "Sobre Ti",
            "placement.tell_us": "Cuéntanos tu experiencia",
            "placement.journey": "Tu Camino de Aprendizaje",
            "placement.studied_before": "¿Has estudiado este idioma antes?",
            "placement.learned_before": "¿Qué has aprendido?",
            "placement.speaking_comfort": "¿Qué tan cómodo te sientes hablando?",
            "placement.optional": "Opcional",
            "placement.find_your_level": "Encuentra tu Nivel",
            "placement.level": "Nivel",
            "placement.what_to_expect": "Qué Esperar",
            "placement.duration": "Duración",
            "placement.listen_speak": "Escuchar y Hablar",
            "placement.question_count": "Número de Preguntas",
            "placement.after_assessment": "Después empezarás en el mazo adecuado para tu nivel.",
            "placement.start_assessment": "Comenzar Evaluación",
            "placement.complete_beginner": "Principiante Absoluto",
            "placement.continue_to_assessment": "Continuar a Evaluación",
            
            // Assessment
            "assessment.instruction_listen": "Escucha y selecciona lo que oyes",
            "assessment.instruction_translate": "Selecciona la traducción correcta",
            "assessment.instruction_complete": "Completa la frase",
            "assessment.instruction_read": "Lee y responde",
            "assessment.instruction_speak": "Lee la frase en voz alta",
            "assessment.instruction_say_following": "Di lo siguiente:",
            "assessment.continue": "Continuar",
            "assessment.skip": "Omitir",
            "assessment.finish": "Finalizar",
            "assessment.preparing": "Preparando tu evaluación...",
            "assessment.generating": "Generando preguntas...",
            "assessment.question_of": "Pregunta {current} de {total}",
            "assessment.play_audio": "Reproducir Audio",
            "assessment.play_again": "Reproducir Otra Vez",
            "assessment.you_said": "Dijiste:",
            "assessment.recorded": "Grabado",
            "assessment.questions_correct": "{count} de {total} correctas",
            "assessment.your_level": "Tu Nivel",
            "assessment.start_learning": "Comenzar a Aprender",
            "assessment.level.complete_beginner": "Principiante Absoluto",
            "assessment.level.beginner": "Principiante",
            "assessment.level.upper_beginner": "Principiante Superior",
            "assessment.level.intermediate": "Intermedio",
            "assessment.desc.complete_beginner": "Punto de partida perfecto para tu viaje",
            "assessment.desc.beginner": "Conoces algunos conceptos básicos",
            "assessment.desc.upper_beginner": "Construyendo bases sólidas",
            "assessment.desc.intermediate": "Habilidades conversacionales sólidas",
            
            // Tutorial
            "tutorial.button.skip": "Omitir",
            "tutorial.button.continue": "Continuar",
            "tutorial.button.get_started": "Comenzar",
            "tutorial.welcome.title": "Bienvenido a LayRuna",
            "tutorial.welcome.subtitle": "Aprende {language} con conversaciones impulsadas por IA",
            "tutorial.feature.flashcards": "Tarjetas",
            "tutorial.feature.conversation": "Conversación",
            "tutorial.feature.progress": "Progreso",
            "tutorial.flashcards.step": "PASO 1",
            "tutorial.flashcards.title": "Aprende con Tarjetas",
            "tutorial.flashcards.instruction": "Estudia nuevas palabras y frases a tu ritmo",
            "tutorial.flashcards.hint": "Toca la tarjeta para voltear",
            "tutorial.speak.step": "PASO 2",
            "tutorial.speak.title": "Practica Hablando",
            "tutorial.speak.instruction": "Habla en voz alta para practicar la pronunciación",
            "tutorial.speak.hint": "Toca el micrófono",
            "tutorial.cafe.step": "PASO 3",
            "tutorial.cafe.title": "Habla con Tutores IA",
            "tutorial.cafe.instruction": "Ten conversaciones reales en el Café LayRuna",
            "tutorial.cafe.hint": "Elige tu tutor",
            "tutorial.games.step": "PASO 4",
            "tutorial.games.title": "Juega",
            "tutorial.games.instruction": "Haz que aprender sea divertido con juegos interactivos",
            "tutorial.games.hint": "Toca para jugar",
            "tutorial.progress.step": "PASO 5",
            "tutorial.progress.title": "Sigue tu Progreso",
            "tutorial.progress.instruction": "Ve tu mejora con el tiempo",
            "tutorial.progress.hint": "Construye tu racha",
            "tutorial.expect.intro": "Ahora verás cómo funciona la app: probarás una tarjeta como en el estudio real, luego verás hablar, Café, juegos y progreso. Unos 2 minutos.",
            "tutorial.flashcards.sim_prompt_flip": "Toca la tarjeta para ver la traducción — igual que en la app.",
            "tutorial.flashcards.sim_prompt_rate": "Valora qué tan bien la sabías. Harás esto después de cada tarjeta al estudiar.",
            "tutorial.flashcards.sim_done": "Eso es exactamente lo que harás al estudiar. Toca Continuar.",
            
            // Tabs
            "tabs.home": "Inicio",
            "tabs.study": "Estudiar",
            "tabs.decks": "Mazos",
            "tabs.cafe": "Café",
            "tabs.profile": "Perfil",
            
            // Misc
            "greeting": "Hola",
            "key": "Clave",
        ],
        
        "ca": [
            // Brand
            "brand.tagline": "Aprenentatge d'Idiomes amb IA",
            "brand.tagline_full": "Aprenentatge d'Idiomes amb IA",
            
            // Onboarding
            "onboarding.continue": "Continuar",
            "onboarding.get_started": "Començar",
            "onboarding.skip": "Ometre",
            "onboarding.popular": "Popular",
            "onboarding.native": "Nadiu",
            "onboarding.feature_ai_tutor": "Tutors IA",
            "onboarding.feature_conversations": "Converses Reals",
            "onboarding.feature_tips": "Consells Personalitzats",
            "onboarding.experience_never": "Mai he estudiat",
            "onboarding.experience_basics": "Conec el bàsic",
            "onboarding.experience_conversational": "Puc conversar",
            "onboarding.experience_advanced": "Nivell avançat",
            "onboarding.method_none": "Encara no he estudiat",
            "onboarding.method_apps": "Aplicacions d'idiomes",
            "onboarding.method_classes": "Classes o cursos",
            "onboarding.method_self_study": "Auto-estudi",
            "onboarding.method_immersion": "Viure a l'estranger",
            "onboarding.speaking_not_comfortable": "No còmode",
            "onboarding.speaking_somewhat": "Una mica còmode",
            "onboarding.speaking_very": "Molt còmode",
            "onboarding.journey.title": "QUÈ ESPERAR",
            "onboarding.journey.subtitle": "Aquest és el teu procés per aprendre {language}",
            "onboarding.journey.step1": "Triar els teus idiomes",
            "onboarding.journey.step1_detail": "Ja has configurat l'idioma que parles i el que vols aprendre.",
            "onboarding.journey.step2": "Aprendre com funciona l'app",
            "onboarding.journey.step2_detail": "Provaràs les targetes tu mateix i veuràs parlar, Cafè i jocs.",
            "onboarding.journey.step3": "Prova ràpida de nivell",
            "onboarding.journey.step3_detail": "Una breu prova per començar al lloc adequat.",
            "onboarding.journey.step4": "Començar a aprendre",
            "onboarding.journey.step4_detail": "Arribaràs al teu primer mall i podràs estudiar de seguida.",
            
            // Placement
            "placement.about_you": "Sobre Tu",
            "placement.tell_us": "Explica'ns la teva experiència",
            "placement.journey": "El teu Camí d'Aprenentatge",
            "placement.studied_before": "Has estudiat aquest idioma abans?",
            "placement.learned_before": "Què has après?",
            "placement.speaking_comfort": "Com de còmode et sents parlant?",
            "placement.optional": "Opcional",
            "placement.find_your_level": "Troba el teu Nivell",
            "placement.level": "Nivell",
            "placement.what_to_expect": "Què Esperar",
            "placement.duration": "Durada",
            "placement.listen_speak": "Escoltar i Parlar",
            "placement.question_count": "Nombre de Preguntes",
            "placement.after_assessment": "Després començaràs al mall adequat per al teu nivell.",
            "placement.start_assessment": "Començar Avaluació",
            "placement.complete_beginner": "Principiant Absolut",
            "placement.continue_to_assessment": "Continuar a Avaluació",
            
            // Assessment
            "assessment.instruction_listen": "Escolta i selecciona el que sents",
            "assessment.instruction_translate": "Selecciona la traducció correcta",
            "assessment.instruction_complete": "Completa la frase",
            "assessment.instruction_read": "Llegeix i respon",
            "assessment.instruction_speak": "Llegeix la frase en veu alta",
            "assessment.instruction_say_following": "Digues el següent:",
            "assessment.continue": "Continuar",
            "assessment.skip": "Ometre",
            "assessment.finish": "Finalitzar",
            "assessment.preparing": "Preparant la teva avaluació...",
            "assessment.generating": "Generant preguntes...",
            "assessment.question_of": "Pregunta {current} de {total}",
            "assessment.play_audio": "Reproduir Àudio",
            "assessment.play_again": "Reproduir Altra Vegada",
            "assessment.you_said": "Has dit:",
            "assessment.recorded": "Gravat",
            "assessment.questions_correct": "{count} de {total} correctes",
            "assessment.your_level": "El teu Nivell",
            "assessment.start_learning": "Començar a Aprendre",
            "assessment.level.complete_beginner": "Principiant Absolut",
            "assessment.level.beginner": "Principiant",
            "assessment.level.upper_beginner": "Principiant Superior",
            "assessment.level.intermediate": "Intermedi",
            "assessment.desc.complete_beginner": "Punt de partida perfecte per al teu viatge",
            "assessment.desc.beginner": "Coneixes alguns conceptes bàsics",
            "assessment.desc.upper_beginner": "Construint bases sòlides",
            "assessment.desc.intermediate": "Habilitats conversacionals fortes",
            
            // Tutorial
            "tutorial.button.skip": "Ometre",
            "tutorial.button.continue": "Continuar",
            "tutorial.button.get_started": "Començar",
            "tutorial.welcome.title": "Benvingut a LayRuna",
            "tutorial.welcome.subtitle": "Aprèn {language} amb converses impulsades per IA",
            "tutorial.feature.flashcards": "Targetes",
            "tutorial.feature.conversation": "Conversa",
            "tutorial.feature.progress": "Progrés",
            "tutorial.flashcards.step": "PAS 1",
            "tutorial.flashcards.title": "Aprèn amb Targetes",
            "tutorial.flashcards.instruction": "Estudia noves paraules i frases al teu ritme",
            "tutorial.flashcards.hint": "Toca la targeta per girar-la",
            "tutorial.speak.step": "PAS 2",
            "tutorial.speak.title": "Practica Parlant",
            "tutorial.speak.instruction": "Parla en veu alta per practicar la pronunciació",
            "tutorial.speak.hint": "Toca el micròfon",
            "tutorial.cafe.step": "PAS 3",
            "tutorial.cafe.title": "Parla amb Tutors IA",
            "tutorial.cafe.instruction": "Tingues converses reals al Café LayRuna",
            "tutorial.cafe.hint": "Tria el teu tutor",
            "tutorial.games.step": "PAS 4",
            "tutorial.games.title": "Juga",
            "tutorial.games.instruction": "Fes que aprendre sigui divertit amb jocs interactius",
            "tutorial.games.hint": "Toca per jugar",
            "tutorial.progress.step": "PAS 5",
            "tutorial.progress.title": "Segueix el teu Progrés",
            "tutorial.progress.instruction": "Veu la teva millora amb el temps",
            "tutorial.progress.hint": "Construeix la teva ratxa",
            "tutorial.expect.intro": "Ara veuràs com funciona l'app: provaràs una targeta com en l'estudi real, després veuràs parlar, Cafè, jocs i progrés. Un 2 minuts.",
            "tutorial.flashcards.sim_prompt_flip": "Toca la targeta per veure la traducció — igual que a l'app.",
            "tutorial.flashcards.sim_prompt_rate": "Valora com de bé la sabies. Ho faràs després de cada targeta en estudiar.",
            "tutorial.flashcards.sim_done": "Això és exactament el que faràs en estudiar. Toca Continuar.",
            
            // Tabs
            "tabs.home": "Inici",
            "tabs.study": "Estudiar",
            "tabs.decks": "Baralles",
            "tabs.cafe": "Cafè",
            "tabs.profile": "Perfil",

            // Misc
            "greeting": "Hola",
            "key": "Clau",
        ],
    ]
}

// MARK: - String Extension

extension String {
    var localized: String {
        LocalizationService.shared.localized(self)
    }
    
    func localized(with parameters: [String: String]) -> String {
        LocalizationService.shared.localized(self, with: parameters)
    }
}

