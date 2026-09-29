// CafeLockHelper.swift
// LayRuna - Helper to manage café unlock and layer progression logic
//
// LayRuna Learning Flow:
// - Placement: your assessed level and everything below it is unlocked up front.
// - Per layer, in order: classroom lesson → study deck to 90% → café practice to completion →
//   the NEXT layer unlocks. Café IS required to advance past each layer.
// - Safety net: any layer already studied to 90%+ stays unlocked forever (you can never be
//   locked out of completed content, even if placement is stale).
//
// Example (placement L0):
// - 1a available → lesson + study 90% + café done → 1b unlocks
// - 1b lesson + study 90% + café done → 1c unlocks ... and so on
//
// ✅ LOCALIZED: All user-facing strings now use .localized

import Foundation
import Supabase

struct CafeLockHelper {
    
    // MARK: - Café Unlock Check
    
    /// Check if the Practice Café is unlocked for the user.
    /// Lock order Lesson → Deck → Café (CONTRACT "Lock order"): a layer's Café opens once its deck
    /// reaches 90% (the lesson already came before the deck; grandfathered decks are not re-locked).
    static var isCafeUnlocked: Bool {
        LayerMethodCurriculum.allLayersSorted.contains { isCafeUnlocked(for: $0.code) }
    }

    /// The Café for one layer: open once that layer's deck is at 90%+.
    static func isCafeUnlocked(for layerCode: String) -> Bool {
        LayerUnlockHelper.isCafeOpen(layerCode: layerCode)
    }

    /// Locked message for one layer's Café (deck not yet at 90%).
    static func lockedMessage(for layerCode: String) -> String {
        let progress = LayerUnlockHelper.layerProgress(code: layerCode)
        return "cafe.lock.deck_first".localized(with: [
            "layer": layerCode.uppercased(),
            "percent": "\(Int(progress * 100))"
        ])
    }
    
    /// Get the first completed layer (for café context)
    static var firstCompletedLayer: Layer? {
        for layer in LayerMethodCurriculum.allLayersSorted {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            if progress >= 0.9 {
                return layer
            }
        }
        return nil
    }
    
    /// Get all completed layers (90%+ study)
    static var completedLayers: [Layer] {
        return LayerMethodCurriculum.allLayersSorted.filter { layer in
            // Check both exact and lowercase for compatibility
            let progressExact = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            let progressLower = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code.lowercased())")
            let progress = max(progressExact, progressLower)
            return progress >= 0.9 && LocalProgressStore.lessonCompleted(layer.code)
        }
    }
    
    /// Get count of completed layers
    static var completedLayerCount: Int {
        return completedLayers.count
    }
    
    /// Get total vocabulary words from completed layers
    static var unlockedVocabularyCount: Int {
        var count = 0
        var seenWords = Set<String>()
        
        for layer in completedLayers {
            for card in layer.cards {
                let key = card.spanish.lowercased()
                if !seenWords.contains(key) {
                    seenWords.insert(key)
                    count += 1
                }
            }
        }
        
        return count
    }
    
    /// Get the layer the user needs to complete to unlock café
    /// Returns the first layer that is in progress but not at 90%
    static var layerToComplete: Layer? {
        for layer in LayerMethodCurriculum.allLayersSorted {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            // Layer is in progress but not at 90%
            if progress > 0 && progress < 0.9 {
                return layer
            }
            // If no progress, this is the next layer to start
            if progress == 0 {
                return layer
            }
        }
        return nil
    }
    
    /// Message to show when café is locked
    /// ✅ LOCALIZED
    static var lockedMessage: String {
        if let layer = layerToComplete {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            let percentComplete = Int(progress * 100)
            
            if percentComplete > 0 {
                // "Reach 90% on Layer {layer} ({percent}% done) to unlock the Practice Café!"
                return "cafe.lock.reach_target"
                    .localized
                    .replacingOccurrences(of: "{layer}", with: layer.code.uppercased())
                    .replacingOccurrences(of: "{percent}", with: "\(percentComplete)")
            } else {
                // "Complete 90% of your first layer to unlock the Practice Café!"
                return "cafe.lock.first_layer".localized
            }
        }
        // "Complete a study session to unlock the Practice Café!"
        return "cafe.lock.complete_session".localized
    }
    
    // MARK: - Layer Unlock Logic (Requires Café Completion)
    
    /// Check if café has been completed for a specific layer
    /// Case-insensitive to handle variations in layer code storage
    static func isCafeCompleted(for layerCode: String) -> Bool {
        let normalizedCode = layerCode.lowercased()
        
        // Check both the exact code and lowercase version for compatibility
        let exactMatch = UserDefaults.standard.bool(forKey: "cafe_completed_\(layerCode)")
        let lowercaseMatch = UserDefaults.standard.bool(forKey: "cafe_completed_\(normalizedCode)")
        
        return exactMatch || lowercaseMatch
    }
    
    /// Mark café as completed for a layer (call this when user uses 90% of vocab in café)
    /// Always stores with the original code AND lowercase for compatibility
    static func markCafeCompleted(for layerCode: String) {
        let normalizedCode = layerCode.lowercased()
        
        // Store with BOTH the original code and lowercase version
        // This ensures compatibility regardless of how layer codes are checked elsewhere
        UserDefaults.standard.set(true, forKey: "cafe_completed_\(layerCode)")
        UserDefaults.standard.set(true, forKey: "cafe_completed_\(normalizedCode)")
        UserDefaults.standard.synchronize()
        
        print("☕ Café completed for layer \(layerCode) (also stored as \(normalizedCode)) - next layer unlocked!")
        
        // Immediately verify it was saved
        let verified = isCafeCompleted(for: layerCode)
        print("☕ Verification: isCafeCompleted(\(layerCode)) = \(verified)")
        
        // CRITICAL: Also sync to cloud so it persists across reinstalls
        Task {
            await syncCafeCompletionToCloud(layerCode: layerCode)
        }
    }
    
    /// Sync café completion to cloud database
    private static func syncCafeCompletionToCloud(layerCode: String) async {
        let userId = UserSession.shared.userIdForServices
        
        // Create an Encodable struct for the upsert
        struct CafeCompletionUpdate: Encodable {
            let user_id: String
            let layer_code: String
            let cafe_completed: Bool
            let updated_at: String
        }
        
        let update = CafeCompletionUpdate(
            user_id: userId.uuidString,
            layer_code: layerCode,
            cafe_completed: true,
            updated_at: ISO8601DateFormatter().string(from: Date())
        )
        
        do {
            // Update the layer_progress table directly
            try await LayRunaSupabaseService.shared.client
                .from("layer_progress")
                .upsert(update, onConflict: "user_id,layer_code")
                .execute()
            
            print("☁️ Café completion synced to cloud: \(layerCode)")
        } catch {
            print("⚠️ Failed to sync café completion to cloud: \(error)")
        }
    }
    
    /// REPAIR FUNCTION: Sync all local café completions to cloud
    /// Call this to fix missing cloud data after reinstall issues
    static func syncAllCafeCompletionsToCloud() async {
        print("🔧 Starting café completion repair sync...")
        
        let allLayers = LayerMethodCurriculum.allLayersSorted
        var syncedCount = 0
        
        for layer in allLayers {
            let code = layer.code
            let codeLower = code.lowercased()
            
            // Check if locally marked as completed
            let isCompleted = UserDefaults.standard.bool(forKey: "cafe_completed_\(code)") ||
                              UserDefaults.standard.bool(forKey: "cafe_completed_\(codeLower)")
            
            if isCompleted {
                await syncCafeCompletionToCloud(layerCode: code)
                syncedCount += 1
            }
        }
        
        print("🔧 Synced \(syncedCount) café completions to cloud")
    }
    
    // MARK: - OPTION C: HYBRID UNLOCK LOGIC
    
    /// Check if a layer is available to study (not locked).
    /// Strict rule: previous layer must have
    /// - 90%+ study progress
    /// - lesson completed
    /// - café completed
    /// This matches the app's deck/classroom unlock gating.
    static func isLayerAvailable(_ layerCode: String) -> Bool {
        let allLayers = LayerMethodCurriculum.allLayersSorted
        
        // Find current layer index
        guard let currentIndex = allLayers.firstIndex(where: { $0.code == layerCode }) else {
            return false
        }
        
        // First layer is always available
        if currentIndex == 0 {
            return true
        }

        // Already studied to 90%+ → always available (never lock a user out of completed content,
        // even if placement is stale/lost). Mirrors LayerUnlockHelper.isLayerUnlocked.
        let ownProgress = max(
            UserDefaults.standard.double(forKey: "layer_progress_\(layerCode)"),
            UserDefaults.standard.double(forKey: "layer_progress_\(layerCode.lowercased())")
        )
        if ownProgress >= 0.9 {
            return true
        }

        // Use previous-layer gate consistently across all boundaries.
        let previousLayer = allLayers[currentIndex - 1]
        let progressExact = UserDefaults.standard.double(forKey: "layer_progress_\(previousLayer.code)")
        let progressLower = UserDefaults.standard.double(forKey: "layer_progress_\(previousLayer.code.lowercased())")
        let previousProgress = max(progressExact, progressLower)
        let previousLessonComplete = LocalProgressStore.lessonCompleted(previousLayer.code)
        let previousCafeComplete = isCafeCompleted(for: previousLayer.code)
        let isUnlocked = previousProgress >= 0.9 && previousLessonComplete && previousCafeComplete
        if !isUnlocked {
            print("🔒 Layer \(layerCode) locked: prev=\(previousLayer.code) progress=\(Int(previousProgress * 100)) lesson=\(previousLessonComplete) cafe=\(previousCafeComplete)")
        }
        return isUnlocked
    }
    
    /// Get the reason why a layer is locked
    /// ✅ LOCALIZED
    static func lockReason(for layerCode: String) -> String? {
        let allLayers = LayerMethodCurriculum.allLayersSorted
        
        guard let currentIndex = allLayers.firstIndex(where: { $0.code == layerCode }),
              currentIndex > 0 else {
            return nil
        }
        
        let previousLayer = allLayers[currentIndex - 1]
        let progressExact = UserDefaults.standard.double(forKey: "layer_progress_\(previousLayer.code)")
        let progressLower = UserDefaults.standard.double(forKey: "layer_progress_\(previousLayer.code.lowercased())")
        let previousProgress = max(progressExact, progressLower)
        if previousProgress < 0.9 {
            return "layer.lock.study_first"
                .localized
                .replacingOccurrences(of: "{layer}", with: previousLayer.code.uppercased())
        }
        if !LocalProgressStore.lessonCompleted(previousLayer.code) {
            return "classroom.review_lesson".localized
        }
        if !isCafeCompleted(for: previousLayer.code) {
            return "layer.lock.cafe_first".localized(with: ["layer": previousLayer.code.uppercased()])
        }
        return nil
    }
    
    /// Get all layers in previous group that need café completion
    /// Useful for showing progress in UI
    static func layersBlockingNextGroup(for layerCode: String) -> [String] {
        let allLayers = LayerMethodCurriculum.allLayersSorted
        
        guard let currentIndex = allLayers.firstIndex(where: { $0.code == layerCode }),
              currentIndex > 0 else {
            return []
        }
        
        let currentLayer = allLayers[currentIndex]
        let previousLayer = allLayers[currentIndex - 1]
        
        // Get groups
        let currentGroup = LayerMethodCurriculum.group(for: currentLayer.code)
        let previousGroup = LayerMethodCurriculum.group(for: previousLayer.code)
        
        // Only relevant if crossing group boundary
        guard currentGroup?.id != previousGroup?.id,
              let prevGroup = previousGroup else {
            return []
        }
        
        // Return layers that don't have café complete
        return prevGroup.layerCodes.filter { !isCafeCompleted(for: $0) }
    }
    
    /// Get all layers that need café completion to progress
    static var layersNeedingCafe: [Layer] {
        return LayerMethodCurriculum.allLayersSorted.filter { layer in
            // Check progress (try both exact and lowercase)
            let progressExact = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            let progressLower = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code.lowercased())")
            let progress = max(progressExact, progressLower)
            
            // Check café completion (case-insensitive)
            let cafeComplete = isCafeCompleted(for: layer.code)
            
            // Study complete (90%+) but café not done
            let needsCafe = progress >= 0.9 && !cafeComplete
            
            if needsCafe {
                print("☕ Layer \(layer.code) needs café: progress=\(Int(progress * 100))%, cafeComplete=\(cafeComplete)")
            }
            
            return needsCafe
        }
    }
    
    // MARK: - Debug
    
    static func printUnlockStatus() {
        print("🔐 ========== LAYER UNLOCK STATUS (HYBRID MODE) ==========")
        print("🔐 Within-group: Study 90% unlocks next layer")
        print("🔐 Between-group: Café completion required for ALL previous group")
        print("")
        
        var lastGroup: String? = nil
        
        for layer in LayerMethodCurriculum.allLayersSorted {
            let code = layer.code
            let codeLower = code.lowercased()
            
            // Detect group changes
            let currentGroup = LayerMethodCurriculum.group(for: code)
            if currentGroup?.id != lastGroup {
                if let groupName = currentGroup?.id {
                    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
                    print("📚 GROUP: \(groupName.uppercased())")
                    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
                }
                lastGroup = currentGroup?.id
            }
            
            // Check progress (both cases)
            let progressExact = UserDefaults.standard.double(forKey: "layer_progress_\(code)")
            let progressLower = UserDefaults.standard.double(forKey: "layer_progress_\(codeLower)")
            let progress = max(progressExact, progressLower)
            
            // Check café completion (both cases)
            let cafeExact = UserDefaults.standard.bool(forKey: "cafe_completed_\(code)")
            let cafeLower = UserDefaults.standard.bool(forKey: "cafe_completed_\(codeLower)")
            let cafeComplete = cafeExact || cafeLower
            
            // Check if available
            let isAvailable = isLayerAvailable(code)
            
            // Format status
            let studyStatus = progress >= 0.9 ? "✅" : (progress > 0 ? "🟡 \(Int(progress * 100))%" : "⬜")
            let cafeStatus = cafeComplete ? "☕✅" : "☕❌"
            let lockStatus = isAvailable ? "🔓" : "🔒"
            
            print("\(lockStatus) \(code.uppercased()): Study \(studyStatus) | Café \(cafeStatus)")
            
            // Extra info for locked layers
            if !isAvailable {
                if let reason = lockReason(for: code) {
                    print("   📌 \(reason)")
                }
            }
            
            // Extra info for layers that need café
            if progress >= 0.9 && !cafeComplete {
                print("   ⚠️ Ready for café practice!")
            }
        }
        print("🔐 ======================================================")
    }
    
    // MARK: - Safe Progress Save (FIX: Prevents Re-locking)
    
    /// Save layer progress WITHOUT allowing it to decrease below 90% once achieved
    /// This prevents layers from re-locking when user goes back to practice
    static func saveLayerProgress(_ newProgress: Double, for layerCode: String) {
        let currentProgress = UserDefaults.standard.double(forKey: "layer_progress_\(layerCode)")
        let cafeComplete = isCafeCompleted(for: layerCode)
        
        // CRITICAL FIX: Once café is completed for a layer, NEVER let progress go below 90%
        // This ensures downstream layers stay unlocked
        if cafeComplete && currentProgress >= 0.9 {
            if newProgress < 0.9 {
                print("⚠️ Layer \(layerCode) progress would drop from \(Int(currentProgress * 100))% to \(Int(newProgress * 100))%, but café is complete. Keeping at 90%+ to prevent re-locking.")
                // Don't save the lower progress - keep it at 90%
                return
            }
        }
        
        // Also: once a layer reaches 90%, don't let it drop below (even before café)
        // This gives a better UX - users don't "lose" their mastery
        if currentProgress >= 0.9 && newProgress < 0.9 {
            print("⚠️ Layer \(layerCode) already mastered (90%+). Not saving lower progress \(Int(newProgress * 100))%")
            return
        }
        
        // Save the new progress (only if it doesn't cause issues)
        UserDefaults.standard.set(newProgress, forKey: "layer_progress_\(layerCode)")
        print("💾 Saved progress for \(layerCode): \(Int(newProgress * 100))%")
    }
    
    /// Check if a layer has ever been mastered (90%+ at any point)
    static func wasLayerEverMastered(_ layerCode: String) -> Bool {
        // Check if progress is 90%+ OR if café was completed (which implies mastery)
        let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layerCode)")
        let cafeComplete = isCafeCompleted(for: layerCode)
        return progress >= 0.9 || cafeComplete
    }
}

// MARK: - Café Repair Helper

/// Helper to auto-repair café completions for layers with 90%+ progress
/// This runs once per app launch to fix any data inconsistencies from reinstalls
enum CafeRepairHelper {
    private static var hasRunThisSession = false
    
    /// Run repair once per app session
    static func repairOnceIfNeeded() {
        guard !hasRunThisSession else { return }
        hasRunThisSession = true
        
        performRepair()
    }
    
    /// Force a repair (can be called from debug menu if needed)
    static func forceRepair() {
        performRepair()
    }
    
    private static func performRepair() {
        print("🔧 ========== CAFÉ REPAIR STARTING ==========")
        
        let allLayers = LayerMethodCurriculum.allLayersSorted
        var repairedCount = 0
        
        for layer in allLayers {
            let code = layer.code
            let codeLower = code.lowercased()
            
            // Check progress (both cases)
            let progressExact = UserDefaults.standard.double(forKey: "layer_progress_\(code)")
            let progressLower = UserDefaults.standard.double(forKey: "layer_progress_\(codeLower)")
            let progress = max(progressExact, progressLower)
            
            // Check café completion (both cases)
            let cafeExact = UserDefaults.standard.bool(forKey: "cafe_completed_\(code)")
            let cafeLower = UserDefaults.standard.bool(forKey: "cafe_completed_\(codeLower)")
            let cafeCompleted = cafeExact || cafeLower
            
            // If progress >= 90% but café not marked complete, REPAIR IT
            if progress >= 0.9 && !cafeCompleted {
                print("🔧 REPAIRING: Layer \(code) has \(Int(progress * 100))% progress but café not marked complete")
                
                // Mark as completed locally
                UserDefaults.standard.set(true, forKey: "cafe_completed_\(code)")
                UserDefaults.standard.set(true, forKey: "cafe_completed_\(codeLower)")
                
                repairedCount += 1
            }
        }
        
        if repairedCount > 0 {
            UserDefaults.standard.synchronize()
            print("🔧 ✅ Auto-repaired \(repairedCount) café completions - decks should now unlock!")
        } else {
            print("🔧 ✅ No café repairs needed")
        }
        
        print("🔧 ========== CAFÉ REPAIR COMPLETE ==========")
    }
}
