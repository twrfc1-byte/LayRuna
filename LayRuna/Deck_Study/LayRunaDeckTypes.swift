//
//  LayRunaDeckTypes.swift
//  LayRuna
//
//  Shared types for deck and card management across the app
//  This file eliminates type collision errors between different views
//

import Foundation
import SwiftUI

// MARK: - Deck Display Model (for LayerDeckListView)

struct DeckDisplayModel: Identifiable {
    let id: UUID
    let title: String
    let level: String
    let category: String
    let totalCards: Int
    let masteredCards: Int
    let isAIGenerated: Bool
    let backgroundImage: String?
    
    var progress: Double {
        guard totalCards > 0 else { return 0 }
        return Double(masteredCards) / Double(totalCards)
    }
    
    var progressText: String {
        "\(masteredCards)/\(totalCards) Cards Mastered"
    }
    
    var isNew: Bool {
        masteredCards == 0
    }
}

// MARK: - Home Deck Info (for HomeDashboardView)

struct HomeDeckInfo: Identifiable {
    let id: UUID
    let title: String
    let totalCards: Int
    let completedCards: Int
    let icon: String
    let accentColor: Color
    let isLayerMethod: Bool
    let layerCode: String?
    
    var progress: Double {
        guard totalCards > 0 else { return 0 }
        return Double(completedCards) / Double(totalCards)
    }
}

// MARK: - Card Data (from Supabase)

struct CardData: Codable {
    let id: UUID
    let front: String
    let back: String
    let deckId: UUID?
    
    enum CodingKeys: String, CodingKey {
        case id
        case front
        case back
        case deckId = "deck_id"
    }
}

// MARK: - Home Card Data (simple version for HomeDashboardView)

struct HomeCardData: Codable, Identifiable {
    let id: UUID
    let front: String
    let back: String
}

// MARK: - Tutor Tip (for HomeDashboardView)

struct TutorTip: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let subtitle: String
    let color: Color
}
