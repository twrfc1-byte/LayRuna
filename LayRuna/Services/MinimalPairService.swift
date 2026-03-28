//
//  MinimalPairService.swift
//  LayRuna
//
//  When user says X but expected Y, check (X,Y) against minimal-pair list and add to "drills for you".
//

import Foundation
import SwiftUI
import Combine

// MARK: - Drill Item

struct MinimalPairDrill: Identifiable, Codable, Equatable {
    let id: UUID
    let expected: String
    let said: String
    let addedAt: Date
    
    init(expected: String, said: String, addedAt: Date = Date()) {
        self.id = UUID()
        self.expected = expected
        self.said = said
        self.addedAt = addedAt
    }
}

// MARK: - Minimal Pair Service

@MainActor
final class MinimalPairService: ObservableObject {
    static let shared = MinimalPairService()
    
    private let drillsKey = "LayRuna_minimal_pair_drills"
    private let maxDrills = 30
    
    /// Known Spanish minimal pairs (expected, common confusion). Lowercased.
    private static let knownPairs: Set<[String]> = {
        let pairs = [
            ["pero", "perro"],
            ["perro", "pero"],
            ["casa", "caza"],
            ["caza", "casa"],
            ["hola", "ola"],
            ["ola", "hola"],
            ["sí", "si"],
            ["si", "sí"],
            ["más", "mas"],
            ["mas", "más"],
            ["tú", "tu"],
            ["tu", "tú"],
            ["él", "el"],
            ["el", "él"],
            ["año", "ano"],
            ["ano", "año"],
            ["caro", "carro"],
            ["carro", "caro"],
            ["calló", "cayo"],
            ["cayo", "calló"],
            ["habría", "abría"],
            ["abría", "habría"],
        ]
        return Set(pairs.map { $0.sorted() })
    }()
    
    @Published private(set) var drills: [MinimalPairDrill] = []
    
    private init() {
        loadDrills()
    }
    
    private func loadDrills() {
        guard let data = UserDefaults.standard.data(forKey: drillsKey),
              let decoded = try? JSONDecoder().decode([MinimalPairDrill].self, from: data) else {
            drills = []
            return
        }
        drills = decoded
    }
    
    private func saveDrills() {
        guard let data = try? JSONEncoder().encode(drills) else { return }
        UserDefaults.standard.set(data, forKey: drillsKey)
    }
    
    /// Returns true if (said, expected) is a known minimal pair or single-word one-edit pair.
    func isMinimalPair(said: String, expected: String) -> Bool {
        let s = said.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let e = expected.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || e.isEmpty { return false }
        if s == e { return false }
        let key = [s, e].sorted()
        if Self.knownPairs.contains(key) { return true }
        if s.contains(" ") || e.contains(" ") { return false }
        return levenshteinDistance(s, e) <= 2 && abs(s.count - e.count) <= 1
    }
    
    /// Call when user said `said` but expected was `expected`. Adds to drills if it's a minimal pair.
    func addIfMinimalPair(said: String, expected: String) {
        let s = said.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let e = expected.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard isMinimalPair(said: s, expected: e) else { return }
        if drills.contains(where: { $0.expected == e && $0.said == s }) { return }
        drills.insert(MinimalPairDrill(expected: e, said: s), at: 0)
        if drills.count > maxDrills { drills = Array(drills.prefix(maxDrills)) }
        saveDrills()
    }
    
    func removeDrill(_ drill: MinimalPairDrill) {
        drills.removeAll { $0.id == drill.id }
        saveDrills()
    }
    
    func clearAll() {
        drills = []
        saveDrills()
    }
    
    private func levenshteinDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a)
        let b = Array(b)
        var d = (0...a.count).map { [$0] }
        for j in 1...b.count { d[0].append(j) }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i].append(min(d[i-1][j] + 1, d[i][j-1] + 1, d[i-1][j-1] + cost))
            }
        }
        return d[a.count][b.count]
    }
}
