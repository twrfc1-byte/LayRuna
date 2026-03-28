//
//  DrillWordStore.swift
//  LayRuna
//
//  Stores words the user marked as "hard" (struggling) so they can be practiced
//  as a drill deck and used in games. Single source of truth for "words to practice."
//

import Foundation
import SwiftUI
import Combine

// MARK: - Drill Word Pair

struct DrillWordPair: Identifiable, Codable, Equatable {
    let id: String  // card UUID
    let layerCode: String
    let front: String
    let back: String
    let addedAt: Date

    var tuple: (front: String, back: String) { (front, back) }
}

// MARK: - Drill Word Store

@MainActor
final class DrillWordStore: ObservableObject {
    static let shared = DrillWordStore()

    private let key = "LayRuna_drill_word_pairs"
    private let maxPairs = 100

    @Published private(set) var pairs: [DrillWordPair] = []

    private init() {
        load()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([DrillWordPair].self, from: data) else {
            pairs = []
            return
        }
        pairs = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(pairs) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Call when user marks a card as hard (e.g. "Again" or didn't master). Adds to drill deck.
    func add(layerCode: String, cardId: String, front: String, back: String) {
        guard !cardId.isEmpty, !front.isEmpty || !back.isEmpty else { return }
        if pairs.contains(where: { $0.id == cardId }) { return }
        let pair = DrillWordPair(id: cardId, layerCode: layerCode, front: front, back: back, addedAt: Date())
        pairs.insert(pair, at: 0)
        if pairs.count > maxPairs { pairs = Array(pairs.prefix(maxPairs)) }
        save()
    }

    /// Call when user masters a card that was in struggling. Removes from drill deck.
    func remove(cardId: String) {
        pairs.removeAll { $0.id == cardId }
        save()
    }

    /// All drill word pairs for use in games or as a practice deck: (front, back).
    func drillWordTuples() -> [(front: String, back: String)] {
        pairs.map { $0.tuple }
    }

    /// Whether there are any words to drill.
    var hasDrillWords: Bool { !pairs.isEmpty }

    /// Clear all (e.g. on sign out).
    func clearAll() {
        pairs = []
        save()
    }
}
