// CardMemoryService.swift
// LayRuna - Card Memory Cloud Sync Service
// Created: Jan 8, 2025
// Syncs card memory entries to Supabase so progress survives app deletion

import Foundation
import Supabase
import Combine

// MARK: - Cloud Card Memory Entry

/// Codable version of card memory for Supabase sync
struct CloudCardMemory: Codable {
    let id: String
    let userId: String
    let cardId: String
    let layerCode: String
    let targetPhrase: String
    let basePhrase: String
    let tutorFinalScore: Double
    let wordMatchScore: Double
    let pronunciationScore: Double
    let userPerceivedEase: String
    let isMastered: Bool
    let spokeBeforeReveal: Bool
    let processingTimeMs: Int64
    let confidenceMismatch: String?
    let timestamp: Date
    
    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case cardId = "card_id"
        case layerCode = "layer_code"
        case targetPhrase = "target_phrase"
        case basePhrase = "base_phrase"
        case tutorFinalScore = "tutor_final_score"
        case wordMatchScore = "word_match_score"
        case pronunciationScore = "pronunciation_score"
        case userPerceivedEase = "user_perceived_ease"
        case isMastered = "is_mastered"
        case spokeBeforeReveal = "spoke_before_reveal"
        case processingTimeMs = "processing_time_ms"
        case confidenceMismatch = "confidence_mismatch"
        case timestamp
    }
}

// MARK: - Card Memory Service

final class CardMemoryService: ObservableObject {
    
    static let shared = CardMemoryService()
    
    private let supabase: SupabaseClient
    
    @Published var isSyncing = false
    @Published var lastSyncError: String?
    
    // Queue for offline sync
    private var pendingSyncs: [CloudCardMemory] = []
    private let pendingSyncsKey = "card_memory_pending_syncs"
    
    private init() {
        self.supabase = LayRunaSupabaseService.shared.client
        loadPendingSyncs()
    }
    
    // MARK: - Save Card Memory (Local + Cloud)
    
    /// Save a card memory entry locally and sync to cloud
    func saveCardMemory(
        cardId: String,
        layerCode: String,
        targetPhrase: String,
        basePhrase: String,
        tutorFinalScore: Double,
        wordMatchScore: Double,
        pronunciationScore: Double,
        userPerceivedEase: String,
        isMastered: Bool,
        spokeBeforeReveal: Bool,
        processingTimeMs: Int64,
        confidenceMismatch: String?
    ) {
        let userId = UserSession.shared.userIdForServices.uuidString
        
        // Create cloud entry
        let entry = CloudCardMemory(
            id: UUID().uuidString,
            userId: userId,
            cardId: cardId,
            layerCode: layerCode,
            targetPhrase: targetPhrase,
            basePhrase: basePhrase,
            tutorFinalScore: tutorFinalScore,
            wordMatchScore: wordMatchScore,
            pronunciationScore: pronunciationScore,
            userPerceivedEase: userPerceivedEase,
            isMastered: isMastered,
            spokeBeforeReveal: spokeBeforeReveal,
            processingTimeMs: processingTimeMs,
            confidenceMismatch: confidenceMismatch,
            timestamp: Date()
        )
        
        // Sync to cloud
        Task {
            await syncToCloud(entry)
        }
    }
    
    // MARK: - Cloud Sync
    
    private func syncToCloud(_ entry: CloudCardMemory) async {
        do {
            try await supabase
                .from("card_memory")
                .insert(entry)
                .execute()
            
            print("☁️ Card memory synced: \(entry.targetPhrase)")
            
        } catch {
            print("⚠️ Card memory cloud sync failed: \(error.localizedDescription)")
            // Queue for retry
            pendingSyncs.append(entry)
            savePendingSyncs()
        }
    }
    
    /// Process pending syncs (called periodically)
    func processPendingSyncs() async {
        guard !pendingSyncs.isEmpty else { return }
        
        isSyncing = true
        var succeeded: [String] = []
        
        for entry in pendingSyncs {
            do {
                try await supabase
                    .from("card_memory")
                    .insert(entry)
                    .execute()
                succeeded.append(entry.id)
            } catch {
                // Keep in queue for next attempt
                print("⚠️ Retry failed for \(entry.cardId): \(error.localizedDescription)")
            }
        }
        
        // Remove successfully synced entries
        pendingSyncs.removeAll { succeeded.contains($0.id) }
        savePendingSyncs()
        
        isSyncing = false
        print("☁️ Processed pending syncs: \(succeeded.count) succeeded, \(pendingSyncs.count) remaining")
    }
    
    // MARK: - Restore from Cloud
    
    /// Restore all card memory from Supabase (called on sign in)
    func restoreFromCloud(userId: String) async {
        print("📥 Restoring card memory from cloud for user: \(userId)")
        
        do {
            // Fetch all card memory entries for this user
            let entries: [CloudCardMemory] = try await supabase
                .from("card_memory")
                .select()
                .eq("user_id", value: userId)
                .order("timestamp", ascending: false)
                .execute()
                .value
            
            print("📥 Found \(entries.count) card memory entries in cloud")
            
            // Group by card_id and restore to UserDefaults
            var cardHistories: [String: [[String: Any]]] = [:]
            
            for entry in entries {
                let historyEntry: [String: Any] = [
                    "tutorFinalScore": entry.tutorFinalScore,
                    "wordMatchScore": entry.wordMatchScore,
                    "pronunciationScore": entry.pronunciationScore,
                    "userPerceivedEase": entry.userPerceivedEase,
                    "isMastered": entry.isMastered,
                    "spokeBeforeReveal": entry.spokeBeforeReveal,
                    "processingTimeMs": entry.processingTimeMs,
                    "confidenceMismatch": entry.confidenceMismatch ?? "",
                    "timestamp": entry.timestamp.timeIntervalSince1970,
                    "layerCode": entry.layerCode,
                    "targetPhrase": entry.targetPhrase,
                    "basePhrase": entry.basePhrase
                ]
                
                if cardHistories[entry.cardId] == nil {
                    cardHistories[entry.cardId] = []
                }
                cardHistories[entry.cardId]?.append(historyEntry)
            }
            
            // Save to UserDefaults (keep last 10 per card)
            for (cardId, history) in cardHistories {
                let trimmedHistory = Array(history.prefix(10))
                UserDefaults.standard.set(trimmedHistory, forKey: "card_memory_\(cardId)")
            }
            
            print("✅ Restored card memory for \(cardHistories.count) cards")
            
        } catch {
            print("⚠️ Failed to restore card memory: \(error.localizedDescription)")
            lastSyncError = error.localizedDescription
        }
    }
    
    // MARK: - Clear Local Data
    
    /// Clear all local card memory (called on sign out)
    func clearLocalMemory() {
        let defaults = UserDefaults.standard
        let allKeys = defaults.dictionaryRepresentation().keys
        
        var clearedCount = 0
        for key in allKeys where key.hasPrefix("card_memory_") {
            defaults.removeObject(forKey: key)
            clearedCount += 1
        }
        
        pendingSyncs = []
        savePendingSyncs()
        
        print("🧹 Cleared \(clearedCount) card memory entries")
    }
    
    // MARK: - Pending Sync Persistence
    
    private func loadPendingSyncs() {
        guard let data = UserDefaults.standard.data(forKey: pendingSyncsKey),
              let syncs = try? JSONDecoder().decode([CloudCardMemory].self, from: data) else {
            return
        }
        pendingSyncs = syncs
        print("📤 Loaded \(pendingSyncs.count) pending card memory syncs")
    }
    
    private func savePendingSyncs() {
        guard let data = try? JSONEncoder().encode(pendingSyncs) else { return }
        UserDefaults.standard.set(data, forKey: pendingSyncsKey)
    }
}
