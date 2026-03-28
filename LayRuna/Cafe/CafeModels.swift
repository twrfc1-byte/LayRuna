// CafeModels.swift
// LayRuna - Shared Café models

import Foundation
import SwiftUI

// MARK: - Vocabulary Word

struct VocabularyWord: Identifiable {
    let id = UUID()
    
    /// The text in the user's base language (what they know)
    let baseText: String
    
    /// The text in the user's target language (what they're learning)
    let targetText: String
    
    /// Which layer this word came from (for per-layer completion tracking)
    let layerCode: String
    
    var wasUsed: Bool
    
    // MARK: - Backward Compatibility Aliases
    
    /// Alias for targetText (backward compatibility)
    var spanish: String { targetText }
    
    /// Alias for baseText (backward compatibility)
    var english: String { baseText }
    
    // MARK: - Smart Variant Parsing
    
    /// Parse all acceptable variants from slash/paren notation
    /// "Perdón/Disculpa (Excuse me/Sorry)" → ["perdón", "disculpa", "excuse me", "sorry"]
    var allAcceptableVariants: [String] {
        var variants: [String] = []
        
        // Parse target language variants
        let targetVariants = parseVariants(from: targetText)
        variants.append(contentsOf: targetVariants)
        
        // Parse base language variants (inside parentheses)
        let baseVariants = parseVariants(from: baseText)
        variants.append(contentsOf: baseVariants)
        
        return variants.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
    }
    
    /// Extract variants from text with slashes and parentheses
    /// "Perdón/Disculpa (Excuse me)" → ["Perdón", "Disculpa", "Excuse me"]
    private func parseVariants(from text: String) -> [String] {
        var variants: [String] = []
        
        // Remove parentheses content first and parse separately
        var mainText = text
        var parenContent: [String] = []
        
        // Extract content in parentheses
        let parenPattern = "\\(([^)]+)\\)"
        if let regex = try? NSRegularExpression(pattern: parenPattern) {
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            for match in matches.reversed() {
                if let range = Range(match.range(at: 1), in: text) {
                    let content = String(text[range])
                    parenContent.append(contentsOf: content.split(separator: "/").map { String($0) })
                }
            }
            mainText = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        
        // Parse slash-separated options in main text
        variants.append(contentsOf: mainText.split(separator: "/").map { String($0).trimmingCharacters(in: .whitespaces) })
        
        // Add parentheses content
        variants.append(contentsOf: parenContent.map { $0.trimmingCharacters(in: .whitespaces) })
        
        return variants.filter { !$0.isEmpty }
    }
    
    init(baseText: String, targetText: String, layerCode: String = "", wasUsed: Bool = false) {
        self.baseText = baseText
        self.targetText = targetText
        self.layerCode = layerCode
        self.wasUsed = wasUsed
    }
    
    /// Backward-compatible initializer
    init(spanish: String, english: String, layerCode: String = "", wasUsed: Bool = false) {
        self.targetText = spanish
        self.baseText = english
        self.layerCode = layerCode
        self.wasUsed = wasUsed
    }
}

// MARK: - Cafe Message

struct CafeMessage: Identifiable {
    let id = UUID()
    let text: String
    let isUser: Bool
    var translation: String?  // Changed to var so we can add translations later
    let timestamp: Date
    
    init(text: String, isUser: Bool, translation: String? = nil) {
        self.text = text
        self.isUser = isUser
        self.translation = translation
        self.timestamp = Date()
    }
}

// MARK: - Cafe Correction

struct CafeCorrection: Codable {
    let id = UUID()
    let wrong: String?
    let right: String?
    let tip: String?
    
    init(wrong: String? = nil, right: String? = nil, tip: String? = nil) {
        self.wrong = wrong
        self.right = right
        self.tip = tip
    }
}

// MARK: - Tutor Mood

enum TutorMood {
    case neutral, happy, encouraging, thinking, listening
    
    var colors: [Color] {
        switch self {
        case .neutral: return [Color.blue.opacity(0.6), Color.purple.opacity(0.6)]
        case .happy: return [Color.green.opacity(0.8), Color.mint.opacity(0.8)]
        case .encouraging: return [Color.orange.opacity(0.8), Color.yellow.opacity(0.8)]
        case .thinking: return [Color.purple.opacity(0.8), Color.blue.opacity(0.8)]
        case .listening: return [Color.cyan.opacity(0.8), Color.blue.opacity(0.8)]
        }
    }
}

// MARK: - Input Mode

enum CafeInputMode {
    case voice, text
}
