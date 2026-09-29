//
//  LayerModels.swift
//  LayRuna
//
//  Core model types for the Layers Method curriculum.
//  These models work with both local data and Supabase.
//

import Foundation

// MARK: - Layer Model

struct Layer: Identifiable, Codable, Hashable {
    let id: UUID
    let code: String           // "1a", "3b", "10c", etc.
    let name: String           // "Essential Greetings"
    let description: String
    let groupId: String        // "beginner", "elementary", etc.
    let prerequisiteCode: String?
    let sortOrder: Int
    var flashcards: [LayerFlashcard]
    
    // Computed properties
    var isLocked: Bool = false
    var masteryPercentage: Double = 0.0
    var isCompleted: Bool { masteryPercentage >= 90.0 }
    
    /// Alias for flashcards (backward compatibility)
    var cards: [LayerFlashcard] {
        get { flashcards }
        set { flashcards = newValue }
    }
    
    /// Number of cards in this layer (from static data or loaded flashcards)
    var cardCount: Int { 
        if !flashcards.isEmpty {
            return flashcards.count
        }
        return LayerMethodCurriculum.cardCounts[code] ?? 0
    }
    
    /// Tip for this layer (optional)
    var tip: String?
    
    // CodingKeys for Supabase snake_case
    enum CodingKeys: String, CodingKey {
        case id
        case code = "layer_code"
        case name = "layer_name"
        case description = "layer_description"
        case groupId = "layer_group"
        case prerequisiteCode = "prerequisite_layer"
        case sortOrder = "sort_order"
        case flashcards
        case tip
    }
    
    init(id: UUID = UUID(),
         code: String,
         name: String,
         description: String = "",
         groupId: String = "",
         prerequisiteCode: String? = nil,
         flashcards: [LayerFlashcard] = [],
         cards: [LayerFlashcard]? = nil,
         sortOrder: Int = 0,
         tip: String? = nil) {
        self.id = id
        self.code = code
        self.name = name
        self.description = description
        self.groupId = groupId
        self.prerequisiteCode = prerequisiteCode
        self.sortOrder = sortOrder
        // Accept either 'cards' or 'flashcards' parameter
        self.flashcards = cards ?? flashcards
        self.tip = tip
    }
    
    // Hashable
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    static func == (lhs: Layer, rhs: Layer) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - LayerFlashcard Model

struct LayerFlashcard: Identifiable, Codable, Hashable {
    let id: UUID
    
    /// The text in the user's base/native language (what they know)
    /// In Supabase: stored in `front` column
    let baseText: String
    
    /// The text in the user's target language (what they're learning)
    /// In Supabase: stored in `back` column
    let targetText: String
    
    var sortOrder: Int
    var tip: String?
    
    // Review tracking (local state)
    var reviewCount: Int = 0
    var correctCount: Int = 0
    var lastReviewDate: Date?
    var nextReviewDate: Date?
    var easeFactor: Double = 2.5
    var interval: Int = 0
    
    // MARK: - Backward Compatibility Aliases
    // These allow existing code using .english/.spanish to keep working
    
    /// Alias for baseText (backward compatibility)
    var english: String { baseText }
    
    /// Alias for targetText (backward compatibility)
    var spanish: String { targetText }
    
    // MARK: - Display Helpers
    
    /// Returns the text to show as the prompt (question side)
    /// Based on user's card orientation preference
    var promptText: String {
        if UserSession.shared.showTargetLanguageFirst {
            return targetText
        } else {
            return baseText
        }
    }
    
    /// Returns the text to show as the answer (hidden side)
    /// Based on user's card orientation preference
    var answerText: String {
        if UserSession.shared.showTargetLanguageFirst {
            return baseText
        } else {
            return targetText
        }
    }
    
    /// Label for the prompt side (e.g., "Say in Spanish:")
    var promptLabel: String {
        let showTargetFirst = UserDefaults.standard.bool(forKey: "showTargetLanguageFirst")
        let baseLang = UserDefaults.standard.string(forKey: "baseLanguageName") ?? "English"
        let targetLang = UserDefaults.standard.string(forKey: "targetLanguageName") ?? "Spanish"
        
        if showTargetFirst {
            return "Say in \(baseLang):"
        } else {
            return "Say in \(targetLang):"
        }
    }
    
    // Computed
    var accuracy: Double {
        guard reviewCount > 0 else { return 0 }
        return Double(correctCount) / Double(reviewCount) * 100
    }
    
    var isMastered: Bool {
        reviewCount >= 3 && accuracy >= 80
    }
    
    // CodingKeys for Supabase
    // In Supabase `cards` table: front = English (base), back = Spanish (target)
    enum CodingKeys: String, CodingKey {
        case id
        case baseText = "front"       // front in DB = English (base/native)
        case targetText = "back"      // back in DB = Spanish (target to learn)
        case sortOrder = "sort_order"
        case tip
    }
    
    init(id: UUID = UUID(),
         baseText: String,
         targetText: String,
         sortOrder: Int = 0,
         tip: String? = nil) {
        self.id = id
        self.baseText = baseText
        self.targetText = targetText
        self.sortOrder = sortOrder
        self.tip = tip
    }
    
    /// Backward-compatible initializer using english/spanish parameter names
    init(id: UUID = UUID(),
         english: String,
         spanish: String,
         sortOrder: Int = 0,
         tip: String? = nil) {
        self.id = id
        self.baseText = english
        self.targetText = spanish
        self.sortOrder = sortOrder
        self.tip = tip
    }
    
    // Hashable
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    static func == (lhs: LayerFlashcard, rhs: LayerFlashcard) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - LayerGroup Model

struct LayerGroup: Identifiable, Codable {
    let id: String
    let name: String
    let description: String
    let layerCodes: [String]
    let color: String
    let icon: String
    
    /// Layers in this group (computed from layerCodes)
    var layers: [Layer] {
        layerCodes.map { LayerMethodCurriculum.layer(for: $0) }
    }
    
    /// Total number of cards across all layers in this group
    var totalCards: Int {
        layers.reduce(0) { $0 + $1.cardCount }
    }
    
    /// Number of layers in this group
    var layerCount: Int {
        layerCodes.count
    }
    
    enum CodingKeys: String, CodingKey {
        case id, name, description, color, icon
        case layerCodes = "layer_codes"
    }
}

// MARK: - LayerMethodCurriculum (Static Access)

enum LayerMethodCurriculum {
    
    // MARK: - Layer Groups Definition
    
    /// Group descriptions that only make sense for Spanish ("por vs para", English–Spanish cognates).
    private static var isSpanishTarget: Bool {
        let d = UserDefaults.standard
        let code = d.string(forKey: "targetLanguageDbCode").flatMap { $0.isEmpty ? nil : $0 }
            ?? d.string(forKey: "targetLanguageCode") ?? "es"
        return code.lowercased().hasPrefix("es")
    }

    static let groups: [LayerGroup] = [
        LayerGroup(
            id: "beginner",
            name: "groups.beginner".localized,
            description: "groups.beginner_desc".localized,
            layerCodes: ["1a", "1b", "1c"],
            color: "#4CAF50",
            icon: "leaf.fill"
        ),
        LayerGroup(
            id: "elementary",
            name: "groups.elementary".localized,
            description: "groups.elementary_desc".localized,
            layerCodes: ["2a", "2b", "2c", "2d"],
            color: "#8BC34A",
            icon: "book.fill"
        ),
        LayerGroup(
            id: "pre-intermediate",
            name: "groups.pre_intermediate".localized,
            description: "groups.pre_intermediate_desc".localized,
            layerCodes: ["3a", "3b", "3c", "3d", "3e", "3f", "3g", "3h"],
            color: "#CDDC39",
            icon: "person.2.fill"
        ),
        LayerGroup(
            id: "intermediate",
            name: "groups.intermediate".localized,
            description: "groups.intermediate_desc".localized,
            layerCodes: ["4a", "4b", "4c"],
            color: "#FFEB3B",
            icon: "bolt.fill"
        ),
        LayerGroup(
            id: "intermediate-plus",
            name: "groups.upper_intermediate".localized,
            description: "groups.upper_intermediate_desc".localized,
            layerCodes: ["5a", "5b", "5c", "5d"],
            color: "#FFC107",
            icon: "arrow.up.circle.fill"
        ),
        LayerGroup(
            id: "adjectives",
            name: "groups.advanced".localized,
            description: "groups.advanced_desc".localized,
            layerCodes: ["6a", "6b", "6c", "6d"],
            color: "#FF9800",
            icon: "paintpalette.fill"
        ),
        LayerGroup(
            id: "past-tense",
            name: "groups.past_tense".localized,
            description: "groups.past_tense_desc".localized,
            layerCodes: ["7a", "7b", "7c", "7d", "7e", "7f"],
            color: "#FF5722",
            icon: "clock.arrow.circlepath"
        ),
        LayerGroup(
            id: "negatives",
            name: "groups.negatives".localized,
            description: "groups.negatives_desc".localized,
            layerCodes: ["8a", "8b", "8c", "8d", "8e", "8f", "8g", "8h", "8i", "8j", "8k", "8l", "8m"],
            color: "#E91E63",
            icon: "xmark.circle.fill"
        ),
        LayerGroup(
            id: "conjugations",
            name: "groups.conjugations".localized,
            description: "groups.conjugations_desc".localized,
            layerCodes: ["9a", "9b", "9c", "9d", "9e", "9f", "9g", "9h"],
            color: "#9C27B0",
            icon: "person.3.fill"
        ),
        LayerGroup(
            id: "time",
            name: "groups.time".localized,
            description: "groups.time_desc".localized,
            layerCodes: ["10a", "10b", "10c", "10d", "10e", "10f", "10g", "10h", "10i"],
            color: "#673AB7",
            icon: "clock.fill"
        ),
        LayerGroup(
            id: "counting",
            name: "groups.counting".localized,
            description: "groups.counting_desc".localized,
            layerCodes: ["11a", "11b", "11c", "11d", "11e", "11f", "11g", "11h", "11i", "11j", "11k", "11l", "11m", "11n", "11o", "11p", "11q", "11r", "11s"],
            color: "#3F51B5",
            icon: "number.circle.fill"
        ),
        LayerGroup(
            id: "por-para",
            name: "groups.por_para".localized,
            description: (isSpanishTarget ? "groups.por_para_desc" : "groups.por_para_desc_other").localized,
            layerCodes: ["12a", "12b", "12c", "12d", "12e", "12f", "12g", "12h", "12i", "12j", "12k"],
            color: "#2196F3",
            icon: "arrow.left.arrow.right"
        ),
        LayerGroup(
            id: "patterns",
            name: "groups.patterns".localized,
            description: (isSpanishTarget ? "groups.patterns_desc" : "groups.patterns_desc_other").localized,
            layerCodes: ["13a", "13b", "13c", "13d", "13e", "13f"],
            color: "#00BCD4",
            icon: "puzzlepiece.fill"
        )
    ]
    
    // MARK: - All Layer Codes
    
    static let allLayerCodes: [String] = groups.flatMap { $0.layerCodes }
    
    // MARK: - Layer Names (Localization Keys)
    
    // ✅ LOCALIZED: Layer names now use localization system
    // Maps layer codes to their localization keys (layers.*)
    static let layerNameKeys: [String: String] = [
        "1a": "layers.1a",
        "1b": "layers.1b",
        "1c": "layers.1c",
        "2a": "layers.2a",
        "2b": "layers.2b",
        "2c": "layers.2c",
        "2d": "layers.2d",
        "3a": "layers.3a",
        "3b": "layers.3b",
        "3c": "layers.3c",
        "3d": "layers.3d",
        "3e": "layers.3e",
        "3f": "layers.3f",
        "3g": "layers.3g",
        "3h": "layers.3h",
        "4a": "layers.4a",
        "4b": "layers.4b",
        "4c": "layers.4c",
        "5a": "layers.5a",
        "5b": "layers.5b",
        "5c": "layers.5c",
        "5d": "layers.5d",
        "6a": "layers.6a",
        "6b": "layers.6b",
        "6c": "layers.6c",
        "6d": "layers.6d",
        "7a": "layers.7a",
        "7b": "layers.7b",
        "7c": "layers.7c",
        "7d": "layers.7d",
        "7e": "layers.7e",
        "7f": "layers.7f",
        "8a": "layers.8a",
        "8b": "layers.8b",
        "8c": "layers.8c",
        "8d": "layers.8d",
        "8e": "layers.8e",
        "8f": "layers.8f",
        "8g": "layers.8g",
        "8h": "layers.8h",
        "8i": "layers.8i",
        "8j": "layers.8j",
        "8k": "layers.8k",
        "8l": "layers.8l",
        "8m": "layers.8m",
        "9a": "layers.9a",
        "9b": "layers.9b",
        "9c": "layers.9c",
        "9d": "layers.9d",
        "9e": "layers.9e",
        "9f": "layers.9f",
        "9g": "layers.9g",
        "9h": "layers.9h",
        "10a": "layers.10a",
        "10b": "layers.10b",
        "10c": "layers.10c",
        "10d": "layers.10d",
        "10e": "layers.10e",
        "10f": "layers.10f",
        "10g": "layers.10g",
        "10h": "layers.10h",
        "10i": "layers.10i",
        "11a": "layers.11a",
        "11b": "layers.11b",
        "11c": "layers.11c",
        "11d": "layers.11d",
        "11e": "layers.11e",
        "11f": "layers.11f",
        "11g": "layers.11g",
        "11h": "layers.11h",
        "11i": "layers.11i",
        "11j": "layers.11j",
        "11k": "layers.11k",
        "11l": "layers.11l",
        "11m": "layers.11m",
        "11n": "layers.11n",
        "11o": "layers.11o",
        "11p": "layers.11p",
        "11q": "layers.11q",
        "11r": "layers.11r",
        "11s": "layers.11s",
        "12a": "layers.12a",
        "12b": "layers.12b",
        "12c": "layers.12c",
        "12d": "layers.12d",
        "12e": "layers.12e",
        "12f": "layers.12f",
        "12g": "layers.12g",
        "12h": "layers.12h",
        "12i": "layers.12i",
        "12j": "layers.12j",
        "12k": "layers.12k",
        "13a": "layers.13a",
        "13b": "layers.13b",
        "13c": "layers.13c",
        "13d": "layers.13d",
        "13e": "layers.13e",
        "13f": "layers.13f"
    ]
    
    /// Get localized layer name for a given layer code
    /// Returns the translated name based on user's base language
    static func localizedLayerName(for code: String) -> String {
        guard let key = layerNameKeys[code] else {
            return "Layer \(code)"
        }
        return key.localized
    }
    
    /// Backward compatibility: layerNames returns English names
    /// (kept for any code that might access this directly)
    @available(*, deprecated, message: "Use localizedLayerName(for:) instead")
    static let layerNames: [String: String] = [
        "1a": "Essential Greetings",
        "1b": "Survival Phrases",
        "1c": "Numbers 1-10",
        "2a": "Common Verbs",
        "2b": "Basic Sentences",
        "2c": "Questions",
        "2d": "Food & Drink",
        "3a": "Pronouns & People",
        "3b": "Places",
        "3c": "Demonstratives",
        "3d": "Quantities",
        "3e": "Possessives",
        "3f": "Restaurant Phrases",
        "3g": "Family & Food",
        "3h": "Numbers 1-20",
        "4a": "Core Verbs",
        "4b": "Verb Conjugations",
        "4c": "Complex Sentences",
        "5a": "He/She/It Forms",
        "5b": "Future with Ir",
        "5c": "New Verbs",
        "5d": "Future Practice",
        "6a": "Basic Adjectives",
        "6b": "Adjective Agreement",
        "6c": "More Adjectives",
        "6d": "Adjective Sentences",
        "7a": "Past Participles",
        "7b": "Present Perfect Intro",
        "7c": "Present Perfect Practice",
        "7d": "More Past Verbs",
        "7e": "Past Tense Sentences",
        "7f": "He/She Past Tense",
        "8a": "Negatives Intro",
        "8b": "Tener Que Negatives",
        "8c": "Decir/Hablar/Ver",
        "8d": "Aprender/Ayudar/Venir",
        "8e": "Verb Practice",
        "8f": "Tener/Hacer Practice",
        "8g": "Ser/Estar/Decir",
        "8h": "Hablar/Necesitar/Ver",
        "8i": "Aprender/Ayudar/Buscar",
        "8j": "Venir/Mirar/Saber",
        "8k": "Entender/Comer/Pagar",
        "8l": "Comprar/Trabajar",
        "8m": "Traer/Dar",
        "9a": "All Pronouns Verbs",
        "9b": "Ser/Estar/Ir/Hacer",
        "9c": "Practice Sentences 1",
        "9d": "Practice Sentences 2",
        "9e": "Practice Sentences 3",
        "9f": "Practice Sentences 4",
        "9g": "Practice Sentences 5",
        "9h": "Practice Sentences 6",
        "10a": "Telling Time",
        "10b": "Time Sentences 1",
        "10c": "Time Sentences 2",
        "10d": "Time of Day",
        "10e": "Spain 24h Time",
        "10f": "Past & To",
        "10g": "Time Expressions",
        "10h": "Time Practice 1",
        "10i": "Time Practice 2",
        "11a": "Counting 1-20",
        "11b": "Counting 21-40",
        "11c": "Counting 41-60",
        "11d": "Counting 61-80",
        "11e": "Counting 81-100",
        "11f": "Counting 100-1000",
        "11g": "Hundreds Practice 1",
        "11h": "Hundreds Practice 2",
        "11i": "Thousands Intro",
        "11j": "Thousands Practice",
        "11k": "Millions & Billions",
        "11l": "Counting Sentences 1",
        "11m": "Counting Sentences 2",
        "11n": "Counting Sentences 3",
        "11o": "Counting Sentences 4",
        "11p": "Dollars",
        "11q": "Euros",
        "11r": "Years",
        "11s": "Masc/Fem Numbers",
        "12a": "Por/Para Intro",
        "12b": "Por/Para Practice 1",
        "12c": "Por/Para Practice 2",
        "12d": "Por/Para Practice 3",
        "12e": "Por/Para Practice 4",
        "12f": "Por/Para Past Tense",
        "12g": "Por/Para Future",
        "12h": "Fixed Expressions 1",
        "12i": "Fixed Expressions 2",
        "12j": "Por/Para Combined 1",
        "12k": "Por/Para Combined 2",
        "13a": "Patterns -tion/-sion",
        "13b": "Patterns -ly/-mente",
        "13c": "Patterns -ate/-ous",
        "13d": "Patterns -ent/-ence",
        "13e": "Patterns -ist/-ism",
        "13f": "Patterns -ic/-ible"
    ]
    
    // MARK: - Card Counts (for display before loading)
    
    static let cardCounts: [String: Int] = [
        "1a": 20, "1b": 20, "1c": 11,
        "2a": 20, "2b": 20, "2c": 20, "2d": 20,
        "3a": 12, "3b": 11, "3c": 15, "3d": 20, "3e": 15, "3f": 25, "3g": 30, "3h": 20,
        "4a": 20, "4b": 25, "4c": 25,
        "5a": 20, "5b": 25, "5c": 20, "5d": 25,
        "6a": 20, "6b": 20, "6c": 25, "6d": 20,
        "7a": 20, "7b": 25, "7c": 20, "7d": 20, "7e": 25, "7f": 30,
        "8a": 20, "8b": 20, "8c": 25, "8d": 25, "8e": 20, "8f": 25, "8g": 20, "8h": 20, "8i": 25, "8j": 30, "8k": 20, "8l": 15, "8m": 15,
        "9a": 25, "9b": 25, "9c": 30, "9d": 30, "9e": 25, "9f": 25, "9g": 20, "9h": 20,
        "10a": 20, "10b": 20, "10c": 20, "10d": 20, "10e": 15, "10f": 20, "10g": 20, "10h": 15, "10i": 20,
        "11a": 21, "11b": 20, "11c": 20, "11d": 20, "11e": 20, "11f": 10, "11g": 20, "11h": 20, "11i": 20, "11j": 25, "11k": 25, "11l": 20, "11m": 20, "11n": 20, "11o": 25, "11p": 30, "11q": 30, "11r": 20, "11s": 20,
        "12a": 25, "12b": 25, "12c": 25, "12d": 25, "12e": 25, "12f": 25, "12g": 25, "12h": 25, "12i": 25, "12j": 30, "12k": 30,
        "13a": 15, "13b": 15, "13c": 20, "13d": 15, "13e": 15, "13f": 20
    ]
    
    // MARK: - Helper Methods
    
    static func layer(for code: String) -> Layer {
        Layer(
            code: code,
            name: localizedLayerName(for: code),  // ✅ Now uses localized names
            description: "",
            groupId: group(for: code)?.id ?? "",
            prerequisiteCode: previousLayer(before: code),
            sortOrder: sortOrder(for: code)
        )
    }
    
    static func group(for layerCode: String) -> LayerGroup? {
        groups.first { $0.layerCodes.contains(layerCode) }
    }
    
    static func sortOrder(for layerCode: String) -> Int {
        allLayerCodes.firstIndex(of: layerCode) ?? 999
    }
    
    static func nextLayer(after layerCode: String) -> String? {
        guard let index = allLayerCodes.firstIndex(of: layerCode),
              index + 1 < allLayerCodes.count else {
            return nil
        }
        return allLayerCodes[index + 1]
    }
    
    static func previousLayer(before layerCode: String) -> String? {
        guard let index = allLayerCodes.firstIndex(of: layerCode),
              index > 0 else {
            return nil
        }
        return allLayerCodes[index - 1]
    }
    
    static func layers(in groupId: String) -> [Layer] {
        guard let group = groups.first(where: { $0.id == groupId }) else {
            return []
        }
        return group.layerCodes.map { layer(for: $0) }
    }
    
    static var allLayers: [Layer] {
        allLayerCodes.map { layer(for: $0) }
    }
    
    /// Sorted layers (alias for allLayers - they're already sorted)
    static var allLayersSorted: [Layer] {
        allLayers
    }
    
    static var totalLayers: Int { allLayerCodes.count }
    static var totalGroups: Int { groups.count }
    
    // MARK: - Dictionary Access (for subscript compatibility)
    
    /// Access layers by code using subscript: LayerMethodCurriculum.layers["1a"]
    static var layers: [String: Layer] {
        Dictionary(uniqueKeysWithValues: allLayerCodes.map { ($0, layer(for: $0)) })
    }
    
    /// Access layer names by code: LayerMethodCurriculum.layersByCode["1a"]
    static var layersByCode: [String: Layer] {
        layers
    }
}

// MARK: - Layer Extensions

extension Layer {
    /// Create a Layer from just a code (uses LayerMethodCurriculum lookup)
    static func from(code: String) -> Layer {
        LayerMethodCurriculum.layer(for: code)
    }
    
    /// Get the next layer in sequence
    var nextLayer: Layer? {
        guard let nextCode = LayerMethodCurriculum.nextLayer(after: code) else {
            return nil
        }
        return Layer.from(code: nextCode)
    }
    
    /// Get the previous layer in sequence
    var previousLayer: Layer? {
        guard let prevCode = LayerMethodCurriculum.previousLayer(before: code) else {
            return nil
        }
        return Layer.from(code: prevCode)
    }
    
    /// Get the group this layer belongs to
    var group: LayerGroup? {
        LayerMethodCurriculum.group(for: code)
    }
}

// MARK: - Backward Compatibility Typealiases

/// For compatibility with existing code that might use different names
typealias Flashcard = LayerFlashcard
typealias CurriculumLayer = Layer
