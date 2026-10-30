// ProgressService.swift
// LayRuna - Progress Sync Service
// UPDATED: Full Supabase cloud sync with offline queue support
// FIXED: Correct Supabase RPC syntax - uses Codable structs, not [String: Any]

import Foundation
import Supabase
import Combine

// MARK: - Response Models

/// Response from save_study_session RPC
struct SessionSaveResult: Codable {
    let totalXp: Int
    let currentLevel: Int
    let currentStreak: Int
    let longestStreak: Int
    let xpEarnedThisSession: Int
    
    enum CodingKeys: String, CodingKey {
        case totalXp = "total_xp"
        case currentLevel = "current_level"
        case currentStreak = "current_streak"
        case longestStreak = "longest_streak"
        case xpEarnedThisSession = "xp_earned_this_session"
    }
}

/// Generic RPC response for simple operations
struct RPCSuccessResponse: Codable {
    let success: Bool?
    let message: String?
    
    // Allow decoding from empty or partial responses
    init(from decoder: Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        success = try? container?.decode(Bool.self, forKey: .success)
        message = try? container?.decode(String.self, forKey: .message)
    }
    
    enum CodingKeys: String, CodingKey {
        case success, message
    }
}

/// Response from get_user_progress RPC
struct CloudUserProgress: Codable {
    let stats: CloudUserStats
    let layers: [CloudLayerProgress]
}

struct CloudUserStats: Codable {
    let totalXp: Int
    let currentLevel: Int
    let currentStreak: Int
    let longestStreak: Int
    let lastStudyDate: String?
    let totalCardsReviewed: Int
    let totalCardsCorrect: Int
    let totalSessions: Int
    let totalStudyTimeSeconds: Int
    let placementLevel: String
    let accuracy: Double
    
    enum CodingKeys: String, CodingKey {
        case totalXp = "total_xp"
        case currentLevel = "current_level"
        case currentStreak = "current_streak"
        case longestStreak = "longest_streak"
        case lastStudyDate = "last_study_date"
        case totalCardsReviewed = "total_cards_reviewed"
        case totalCardsCorrect = "total_cards_correct"
        case totalSessions = "total_sessions"
        case totalStudyTimeSeconds = "total_study_time_seconds"
        case placementLevel = "placement_level"
        case accuracy
    }
}

struct CloudLayerProgress: Codable {
    let layerCode: String
    let progress: Double
    let cardIndex: Int
    let bestScore: Int
    let completedAt: String?
    let cafeUnlocked: Bool
    let cafeCompleted: Bool
    /// When the row was last written (any device) — deck resume: the newest position wins.
    var updatedAt: String? = nil
    var cardsCorrect: Int? = nil
    
    enum CodingKeys: String, CodingKey {
        case layerCode = "layer_code"
        case progress
        case cardIndex = "card_index"
        case bestScore = "best_score"
        case completedAt = "completed_at"
        case cafeUnlocked = "cafe_unlocked"
        case cafeCompleted = "cafe_completed"
        case updatedAt = "updated_at"
        case cardsCorrect = "cards_correct"
    }
}

// MARK: - Direct Table Query Structs (for direct SELECT queries)

/// Direct query result from user_progress table
private struct DirectUserProgress: Codable {
    let userId: String?
    let totalXp: Int?
    let currentLevel: Int?
    let currentStreak: Int?
    let longestStreak: Int?
    let lastStudyDate: String?
    let totalCardsReviewed: Int?
    let totalCardsCorrect: Int?
    let totalSessions: Int?
    let totalStudyTimeSeconds: Int?
    let placementLevel: String?
    let fluencyScore: Int?
    let fluencyLevel: String?
    
    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case totalXp = "total_xp"
        case currentLevel = "current_level"
        case currentStreak = "current_streak"
        case longestStreak = "longest_streak"
        case lastStudyDate = "last_study_date"
        case totalCardsReviewed = "total_cards_reviewed"
        case totalCardsCorrect = "total_cards_correct"
        case totalSessions = "total_sessions"
        case totalStudyTimeSeconds = "total_study_time_seconds"
        case placementLevel = "placement_level"
        case fluencyScore = "fluency_score"
        case fluencyLevel = "fluency_level"
    }
}

/// Direct query result from layer_progress table
private struct DirectLayerProgress: Codable {
    let userId: String?
    let layerCode: String
    let progress: Double?
    let cardIndex: Int?
    let bestScore: Int?
    let completedAt: String?
    let cafeUnlocked: Bool?
    let cafeCompleted: Bool?
    let lessonCompleted: Bool?  // migration 20260927120000_add_lesson_completed
    var updatedAt: String? = nil
    var cardsCorrect: Int? = nil
    
    enum CodingKeys: String, CodingKey {
        case updatedAt = "updated_at"
        case cardsCorrect = "cards_correct"
        case userId = "user_id"
        case layerCode = "layer_code"
        case progress
        case cardIndex = "card_index"
        case bestScore = "best_score"
        case completedAt = "completed_at"
        case cafeUnlocked = "cafe_unlocked"
        case cafeCompleted = "cafe_completed"
        case lessonCompleted = "lesson_completed"
    }
}

/// User's overall progress data (for UI)
struct UserProgress: Codable {
    let totalXp: Int
    let currentLevel: Int
    let currentStreak: Int
    let longestStreak: Int
    let lastStudyDate: String?
    let totalCardsReviewed: Int
    let totalCardsCorrect: Int
    let totalSessions: Int
    let totalStudyTimeSeconds: Int
    let accuracy: Double
    
    enum CodingKeys: String, CodingKey {
        case totalXp = "total_xp"
        case currentLevel = "current_level"
        case currentStreak = "current_streak"
        case longestStreak = "longest_streak"
        case lastStudyDate = "last_study_date"
        case totalCardsReviewed = "total_cards_reviewed"
        case totalCardsCorrect = "total_cards_correct"
        case totalSessions = "total_sessions"
        case totalStudyTimeSeconds = "total_study_time_seconds"
        case accuracy
    }
    
    /// Formatted study time (e.g., "2h 15m")
    var formattedStudyTime: String {
        let hours = totalStudyTimeSeconds / 3600
        let minutes = (totalStudyTimeSeconds % 3600) / 60
        
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
    
    /// XP needed for next level
    var xpForNextLevel: Int {
        return currentLevel * 100
    }
    
    /// Progress toward next level (0.0 - 1.0)
    var levelProgress: Double {
        let xpInCurrentLevel = totalXp % 100
        return Double(xpInCurrentLevel) / 100.0
    }
    
    /// Create from cloud stats
    static func from(cloudStats: CloudUserStats) -> UserProgress {
        return UserProgress(
            totalXp: cloudStats.totalXp,
            currentLevel: cloudStats.currentLevel,
            currentStreak: cloudStats.currentStreak,
            longestStreak: cloudStats.longestStreak,
            lastStudyDate: cloudStats.lastStudyDate,
            totalCardsReviewed: cloudStats.totalCardsReviewed,
            totalCardsCorrect: cloudStats.totalCardsCorrect,
            totalSessions: cloudStats.totalSessions,
            totalStudyTimeSeconds: cloudStats.totalStudyTimeSeconds,
            accuracy: cloudStats.accuracy
        )
    }
}

// MARK: - Offline Sync Queue Item

struct SyncQueueItem: Codable {
    let id: String
    let actionType: String  // "layer_progress", "session_complete", "cafe_complete", "lesson_complete"
    let payload: [String: String]
    let createdAt: Date
    var attempts: Int
    
    init(actionType: String, payload: [String: String]) {
        self.id = UUID().uuidString
        self.actionType = actionType
        self.payload = payload
        self.createdAt = Date()
        self.attempts = 0
    }
}

// MARK: - Progress Service

/// Service for saving and loading user progress from Supabase with offline support
final class ProgressService: ObservableObject {
    static let shared = ProgressService()
    
    private let supabase: SupabaseClient
    
    // Cache the latest progress
    @Published var cachedProgress: UserProgress?
    @Published var cachedLayerProgress: [String: CloudLayerProgress] = [:]
    /// Bumps when cloud (or local fallback) progress has been applied — drives UI that reads `UserDefaults` layer keys.
    @Published private(set) var progressHydrationToken = UUID()
    @Published var isLoading = false
    @Published var lastError: String?
    @Published var isSyncing = false
    
    // Offline queue
    private var syncQueue: [SyncQueueItem] = []
    private let syncQueueKey = "LayRuna_sync_queue"
    private var syncTimer: Timer?
    
    init(client: SupabaseClient = LayRunaSupabaseService.shared.client) {
        self.supabase = client
        loadSyncQueue()
        startSyncTimer()
    }

    /// Forces SwiftUI views that depend on `progressHydrationToken` to re-evaluate.
    /// Useful when we update `UserDefaults` directly (e.g. tutor lesson completion)
    /// and don't want to perform a full cloud sync just to refresh UI.
    @MainActor
    func touchProgressHydrationToken() {
        progressHydrationToken = UUID()
    }
    
    deinit {
        syncTimer?.invalidate()
    }
    
    // MARK: - Cache Management
    
    /// Clear all cached progress data (called on sign out or fresh install)
    func clearCache() {
        cachedProgress = nil
        cachedLayerProgress = [:]
        syncQueue = []
        saveSyncQueue() // Clear persisted queue
        progressHydrationToken = UUID()
        Task { @MainActor in
            FluencyService.shared.clearCache()
            DrillWordStore.shared.clearAll()
        }
        print("📊 Progress cache cleared")
    }
    
    // MARK: - Sync Timer
    
    private func startSyncTimer() {
        // Try to sync queued items every 30 seconds
        syncTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task {
                await self?.processSyncQueue()
            }
        }
    }
    
    // MARK: - Save Layer Progress (Primary Method)
    
    /// Save layer progress - tries cloud first, falls back to local + queue
    func saveLayerProgress(
        layerCode: String,
        progress: Double,
        cardIndex: Int,
        cardsCorrect: Int = 0,
        cardsReviewed: Int = 0,
        strugglingWords: [String] = []
    ) async {
        let userId = UserSession.shared.userIdForServices
        
        // Always save locally first (immediate)
        saveLayerProgressLocally(
            layerCode: layerCode,
            progress: progress,
            cardIndex: cardIndex,
            cardsCorrect: cardsCorrect,
            cardsReviewed: cardsReviewed
        )
        
        // Try cloud save
        do {
            try await supabase
                .rpc("save_layer_progress", params: [
                    "p_user_id": userId.uuidString,
                    "p_layer_code": layerCode,
                    "p_progress": String(progress),
                    "p_card_index": String(cardIndex),
                    "p_cards_correct": String(cardsCorrect),
                    "p_cards_reviewed": String(cardsReviewed),
                    "p_struggling_words": "{}"
                ])
                .execute()
            
            print("☁️ Layer progress saved to cloud: \(layerCode) = \(Int(progress * 100))%")
            Task { await FluencyService.shared.recalculateAndPersist() }
        } catch {
            print("⚠️ Cloud save failed, queued for retry: \(error.localizedDescription)")
            // Queue for later sync
            queueSyncItem(SyncQueueItem(
                actionType: "layer_progress",
                payload: [
                    "layer_code": layerCode,
                    "progress": String(progress),
                    "card_index": String(cardIndex),
                    "cards_correct": String(cardsCorrect),
                    "cards_reviewed": String(cardsReviewed)
                ]
            ))
        }
    }
    
    // MARK: - Complete Study Session
    
    /// Alias for completeStudySession (for compatibility)
    func saveStudySession(
        layerCode: String,
        cardsReviewed: Int,
        cardsCorrect: Int,
        xpEarned: Int,
        durationSeconds: Int,
        score: Int = 0
    ) async -> SessionSaveResult? {
        return await completeStudySession(
            layerCode: layerCode,
            cardsReviewed: cardsReviewed,
            cardsCorrect: cardsCorrect,
            xpEarned: xpEarned,
            durationSeconds: durationSeconds,
            score: score
        )
    }
    
    /// Save completed study session with XP calculation
    func completeStudySession(
        layerCode: String,
        cardsReviewed: Int,
        cardsCorrect: Int,
        xpEarned: Int,
        durationSeconds: Int,
        score: Int = 0
    ) async -> SessionSaveResult? {
        let userId = UserSession.shared.userIdForServices
        
        // Save locally first
        let localXP = UserDefaults.standard.integer(forKey: "LayRuna_total_xp") + xpEarned
        UserDefaults.standard.set(localXP, forKey: "LayRuna_total_xp")
        UserDefaults.standard.set(Date(), forKey: "LayRuna_last_activity")
        
        // Update streak locally
        updateStreakLocally()
        
        // Try cloud save
        do {
            let result: SessionSaveResult = try await supabase
                .rpc("save_study_session", params: [
                    "p_user_id": userId.uuidString,
                    "p_layer_code": layerCode,
                    "p_cards_reviewed": String(cardsReviewed),
                    "p_cards_correct": String(cardsCorrect),
                    "p_xp_earned": String(xpEarned),
                    "p_duration_seconds": String(durationSeconds),
                    "p_score": String(score)
                ])
                .execute()
                .value
            
            // Update local cache with cloud values
            saveProgressLocally(
                xp: result.totalXp,
                level: result.currentLevel,
                streak: result.currentStreak
            )
            
            print("☁️ Session saved to cloud: +\(result.xpEarnedThisSession) XP")
            Task { await FluencyService.shared.recalculateAndPersist() }
            return result
        } catch {
            print("⚠️ Cloud session save failed, queued for retry: \(error.localizedDescription)")
            // Queue for later sync
            queueSyncItem(SyncQueueItem(
                actionType: "session_complete",
                payload: [
                    "layer_code": layerCode,
                    "cards_reviewed": String(cardsReviewed),
                    "cards_correct": String(cardsCorrect),
                    "xp_earned": String(xpEarned),
                    "duration_seconds": String(durationSeconds),
                    "score": String(score)
                ]
            ))
            return nil
        }
    }
    
    // MARK: - Complete Café Session
    
    /// Save café conversation completion
    func completeCafeSession(
        layerCode: String,
        wordsUsed: [String],
        successRate: Double
    ) async {
        let userId = UserSession.shared.userIdForServices
        
        // Save locally
        UserDefaults.standard.set(true, forKey: "cafe_completed_\(layerCode)")
        
        // Track for Goal Station (focus checkmarks and streak)
        await MainActor.run {
            LearningTracker.shared.recordCafeSession(wordsUsed: wordsUsed.count)
        }
        
        // Try cloud save
        do {
            try await supabase
                .rpc("complete_cafe_session", params: [
                    "p_user_id": userId.uuidString,
                    "p_layer_code": layerCode,
                    "p_words_used": "{" + wordsUsed.joined(separator: ",") + "}",
                    "p_success_rate": String(successRate)
                ])
                .execute()
            
            print("☁️ Café session saved to cloud: \(layerCode)")
            Task { await FluencyService.shared.recalculateAndPersist() }
        } catch {
            print("⚠️ Cloud café save failed, queued for retry: \(error.localizedDescription)")
            queueSyncItem(SyncQueueItem(
                actionType: "cafe_complete",
                payload: [
                    "layer_code": layerCode,
                    "words_used": wordsUsed.joined(separator: ","),
                    "success_rate": String(successRate)
                ]
            ))
        }
    }
    
    // MARK: - Lesson Completion

    private struct LessonCompletionUpdate: Encodable {
        let user_id: String
        let layer_code: String
        let lesson_completed: Bool
        let updated_at: String
    }

    private func upsertLessonCompletion(layerCode: String, userId: UUID) async throws {
        try await supabase
            .from("layer_progress")
            .upsert(
                LessonCompletionUpdate(
                    user_id: userId.uuidString,
                    layer_code: layerCode,
                    lesson_completed: true,
                    updated_at: ISO8601DateFormatter().string(from: Date())
                ),
                onConflict: "user_id,layer_code"
            )
            .execute()
    }

    /// Persist classroom-lesson completion to `layer_progress.lesson_completed` so it survives
    /// reinstalls and syncs with the web app. Failures are queued and retried like other saves.
    func saveLessonCompletion(layerCode: String) async {
        do {
            try await upsertLessonCompletion(layerCode: layerCode, userId: UserSession.shared.userIdForServices)
            print("☁️ Lesson completion synced to cloud: \(layerCode)")
        } catch {
            print("⚠️ Cloud lesson save failed, queued for retry: \(error.localizedDescription)")
            queueSyncItem(SyncQueueItem(actionType: "lesson_complete", payload: ["layer_code": layerCode]))
        }
    }

    // MARK: - Load Progress
    
    /// Load all user progress from cloud (with local fallback)
    func loadProgress() async {
        let userId = UserSession.shared.userIdForServices
        
        await MainActor.run {
            isLoading = true
            lastError = nil
        }
        
        do {
            // Query user_progress table directly
            let progressRows: [DirectUserProgress] = try await supabase
                .from("user_progress")
                .select("*")
                .eq("user_id", value: userId.uuidString)
                .execute()
                .value
            
            // Query layer_progress table directly
            let layerRows: [DirectLayerProgress] = try await supabase
                .from("layer_progress")
                .select("*")
                .eq("user_id", value: userId.uuidString)
                .execute()
                .value
            
            await MainActor.run {
                // Update cache from direct query results
                if let progress = progressRows.first {
                    cachedProgress = UserProgress(
                        totalXp: progress.totalXp ?? 0,
                        currentLevel: progress.currentLevel ?? 1,
                        currentStreak: progress.currentStreak ?? 0,
                        longestStreak: progress.longestStreak ?? 0,
                        lastStudyDate: progress.lastStudyDate,
                        totalCardsReviewed: progress.totalCardsReviewed ?? 0,
                        totalCardsCorrect: progress.totalCardsCorrect ?? 0,
                        totalSessions: progress.totalSessions ?? 0,
                        totalStudyTimeSeconds: progress.totalStudyTimeSeconds ?? 0,
                        accuracy: Double(progress.totalCardsCorrect ?? 0) / max(Double(progress.totalCardsReviewed ?? 1), 1.0)
                    )
                    
                    // Save to local storage
                    saveProgressLocally(
                        xp: progress.totalXp ?? 0,
                        level: progress.currentLevel ?? 1,
                        streak: progress.currentStreak ?? 0
                    )
                    
                    // Keep Classroom / deck unlocks in sync with cloud (profiles row can be stale; user_progress is authoritative).
                    if let pl = progress.placementLevel?.trimmingCharacters(in: .whitespacesAndNewlines), !pl.isEmpty {
                        UserDefaults.standard.set(pl, forKey: "placementLevelCode")
                        print("☁️ placementLevelCode synced from user_progress: \(pl)")
                    }
                    
                    print("☁️ Progress loaded from cloud: Level \(progress.currentLevel ?? 1), \(progress.totalXp ?? 0) XP")
                } else {
                    print("📝 No progress found in cloud - starting fresh")
                }
                
                // Update layer progress cache
                for layer in layerRows {
                    cachedLayerProgress[layer.layerCode] = CloudLayerProgress(
                        layerCode: layer.layerCode,
                        progress: layer.progress ?? 0,
                        cardIndex: layer.cardIndex ?? 0,
                        bestScore: layer.bestScore ?? 0,
                        completedAt: layer.completedAt,
                        cafeUnlocked: layer.cafeUnlocked ?? false,
                        cafeCompleted: layer.cafeCompleted ?? false,
                        updatedAt: layer.updatedAt,
                        cardsCorrect: layer.cardsCorrect
                    )
                    
                    // Also restore to UserDefaults for local use
                    UserDefaults.standard.set(layer.progress ?? 0, forKey: "layer_progress_\(layer.layerCode)")
                    
                    // CRITICAL FIX: Also restore café completion status!
                    if layer.cafeCompleted == true {
                        UserDefaults.standard.set(true, forKey: "cafe_completed_\(layer.layerCode)")
                        UserDefaults.standard.set(true, forKey: "cafe_completed_\(layer.layerCode.lowercased())")
                        print("☁️ Restored café completion for \(layer.layerCode)")
                    }

                    // Restore classroom lesson completion (layer_progress.lesson_completed).
                    if layer.lessonCompleted == true && !LocalProgressStore.lessonCompleted(layer.layerCode) {
                        LocalProgressStore.setLessonCompleted(layer.layerCode, true)
                        print("☁️ Restored lesson completion for \(layer.layerCode)")
                    }

                    // RECOVERY: before lesson_completed existed in the cloud, a reinstall/restore wiped
                    // the local flag and re-locked users who had finished the layer. Cloud still proves
                    // completion (≥90% + café done), so infer it. Idempotent/monotonic (only sets true).
                    if (layer.progress ?? 0) >= 0.9 && layer.cafeCompleted == true
                        && !LocalProgressStore.lessonCompleted(layer.layerCode) {
                        LocalProgressStore.setLessonCompleted(layer.layerCode, true)
                        print("☁️ Inferred lesson completion for \(layer.layerCode) (≥90% + café done)")
                    }
                }
                
                if !layerRows.isEmpty {
                    print("☁️ Restored \(layerRows.count) layer progress records")
                }
                
                // Update FluencyService (single source of truth for fluency)
                let placement = progressRows.first?.placementLevel ?? UserDefaults.standard.string(forKey: "placementLevelCode")
                var layerDict: [String: (progress: Double, cafeCompleted: Bool)] = [:]
                for layer in layerRows {
                    layerDict[layer.layerCode] = (layer.progress ?? 0, layer.cafeCompleted ?? false)
                }
                FluencyService.shared.recalculateFromProgress(
                    cloudFluencyScore: progressRows.first?.fluencyScore,
                    cloudFluencyLevel: progressRows.first?.fluencyLevel,
                    placementLevel: placement,
                    totalCardsReviewed: progressRows.first?.totalCardsReviewed ?? 0,
                    totalCardsCorrect: progressRows.first?.totalCardsCorrect ?? 0,
                    layerProgress: layerDict
                )
                
                progressHydrationToken = UUID()
                isLoading = false
            }

            // Backfill: lessons completed on this device before lesson completion was synced.
            let cloudLessonsDone = Set(layerRows.filter { $0.lessonCompleted == true }.map { $0.layerCode.lowercased() })
            let localOnlyLessons = LayerMethodCurriculum.allLayersSorted
                .map { $0.code }
                .filter { LocalProgressStore.lessonCompleted($0) && !cloudLessonsDone.contains($0.lowercased()) }
            for code in localOnlyLessons {
                await saveLessonCompletion(layerCode: code)
            }
            
        } catch {
            print("⚠️ Cloud load failed, using local: \(error.localizedDescription)")
            
            // Use local fallback
            await MainActor.run {
                if let local = getLocalProgress() {
                    cachedProgress = UserProgress(
                        totalXp: local.xp,
                        currentLevel: local.level,
                        currentStreak: local.streak,
                        longestStreak: local.streak,
                        lastStudyDate: nil,
                        totalCardsReviewed: 0,
                        totalCardsCorrect: 0,
                        totalSessions: 0,
                        totalStudyTimeSeconds: 0,
                        accuracy: 0
                    )
                }
                lastError = error.localizedDescription
                progressHydrationToken = UUID()
                isLoading = false
            }
        }
    }
    
    // MARK: - Get Layer Progress
    
    /// Get progress for a specific layer
    func getLayerProgress(_ layerCode: String) async -> CloudLayerProgress? {
        // Check cache first
        if let cached = cachedLayerProgress[layerCode] {
            return cached
        }
        
        // Load from cloud
        let userId = UserSession.shared.userIdForServices
        
        do {
            let layers: [CloudLayerProgress] = try await supabase
                .rpc("get_layer_progress", params: [
                    "p_user_id": userId.uuidString,
                    "p_layer_code": layerCode
                ])
                .execute()
                .value
            
            if let layer = layers.first {
                await MainActor.run {
                    cachedLayerProgress[layerCode] = layer
                }
                return layer
            }
        } catch {
            print("⚠️ Failed to load layer progress: \(error.localizedDescription)")
        }
        
        // Try local
        if let local = getLayerProgressLocal(layerCode: layerCode) {
            return CloudLayerProgress(
                layerCode: layerCode,
                progress: local.progress,
                cardIndex: local.cardIndex,
                bestScore: 0,
                completedAt: nil,
                cafeUnlocked: local.progress >= 0.9,
                cafeCompleted: UserDefaults.standard.bool(forKey: "cafe_completed_\(layerCode)")
            )
        }
        
        return nil
    }
    
    // MARK: - Offline Queue Management
    
    private func queueSyncItem(_ item: SyncQueueItem) {
        syncQueue.append(item)
        saveSyncQueue()
        print("📤 Queued sync item: \(item.actionType)")
    }
    
    private func loadSyncQueue() {
        if let data = UserDefaults.standard.data(forKey: syncQueueKey),
           let items = try? JSONDecoder().decode([SyncQueueItem].self, from: data) {
            syncQueue = items
            print("📥 Loaded \(items.count) items from sync queue")
        }
    }
    
    private func saveSyncQueue() {
        if let data = try? JSONEncoder().encode(syncQueue) {
            UserDefaults.standard.set(data, forKey: syncQueueKey)
        }
    }
    
    /// Process queued items (called periodically and on network restore)
    func processSyncQueue() async {
        guard !syncQueue.isEmpty else { return }
        
        await MainActor.run { isSyncing = true }
        
        var remainingItems: [SyncQueueItem] = []
        
        for var item in syncQueue {
            item.attempts += 1
            
            // Skip items with too many attempts
            if item.attempts > 5 {
                print("⚠️ Dropping sync item after 5 failed attempts: \(item.actionType)")
                continue
            }
            
            let success = await processSyncItem(item)
            if !success {
                remainingItems.append(item)
            }
        }
        
        syncQueue = remainingItems
        saveSyncQueue()
        
        await MainActor.run { isSyncing = false }
        
        if remainingItems.isEmpty {
            print("✅ Sync queue cleared")
        } else {
            print("📤 \(remainingItems.count) items still in sync queue")
        }
    }
    
    private func processSyncItem(_ item: SyncQueueItem) async -> Bool {
        let userId = UserSession.shared.userIdForServices
        
        do {
            switch item.actionType {
            case "layer_progress":
                try await supabase
                    .rpc("save_layer_progress", params: [
                        "p_user_id": userId.uuidString,
                        "p_layer_code": item.payload["layer_code"] ?? "",
                        "p_progress": item.payload["progress"] ?? "0",
                        "p_card_index": item.payload["card_index"] ?? "0",
                        "p_cards_correct": item.payload["cards_correct"] ?? "0",
                        "p_cards_reviewed": item.payload["cards_reviewed"] ?? "0",
                        "p_struggling_words": "{}"
                    ])
                    .execute()
                return true
                
            case "session_complete":
                let _: SessionSaveResult = try await supabase
                    .rpc("save_study_session", params: [
                        "p_user_id": userId.uuidString,
                        "p_layer_code": item.payload["layer_code"] ?? "",
                        "p_cards_reviewed": item.payload["cards_reviewed"] ?? "0",
                        "p_cards_correct": item.payload["cards_correct"] ?? "0",
                        "p_xp_earned": item.payload["xp_earned"] ?? "0",
                        "p_duration_seconds": item.payload["duration_seconds"] ?? "0",
                        "p_score": item.payload["score"] ?? "0"
                    ])
                    .execute()
                    .value
                return true
                
            case "cafe_complete":
                try await supabase
                    .rpc("complete_cafe_session", params: [
                        "p_user_id": userId.uuidString,
                        "p_layer_code": item.payload["layer_code"] ?? "",
                        "p_words_used": "{" + (item.payload["words_used"] ?? "") + "}",
                        "p_success_rate": item.payload["success_rate"] ?? "0"
                    ])
                    .execute()
                return true

            case "lesson_complete":
                try await upsertLessonCompletion(layerCode: item.payload["layer_code"] ?? "", userId: userId)
                return true
                
            default:
                print("⚠️ Unknown sync action: \(item.actionType)")
                return true // Drop unknown items
            }
        } catch {
            print("⚠️ Sync failed for \(item.actionType): \(error.localizedDescription)")
            return false
        }
    }
    
    // MARK: - Reset Progress
    
    /// Reset all user progress - clears XP, streaks, and history
    func resetAllProgress() async throws {
        let userId = UserSession.shared.userIdForServices
        
        // Clear local first
        clearLocalProgress()
        clearAllLayerProgressLocal()
        
        // Call RPC to reset progress on server
        do {
            try await supabase
                .rpc("reset_user_progress", params: ["p_user_id": userId.uuidString])
                .execute()
            
            // Clear cached progress
            await MainActor.run {
                cachedProgress = nil
                cachedLayerProgress = [:]
            }
            
            // Clear sync queue
            syncQueue = []
            saveSyncQueue()
            
            // Reload fresh
            await loadProgress()
            
            print("✅ Progress reset successfully")
        } catch {
            print("❌ Failed to reset progress: \(error)")
            throw error
        }
    }
    
    // MARK: - Local Streak Management
    
    private func updateStreakLocally() {
        let defaults = UserDefaults.standard
        let lastDate = defaults.object(forKey: "LayRuna_last_streak_date") as? Date ?? Date.distantPast
        
        if !Calendar.current.isDate(lastDate, inSameDayAs: Date()) {
            let currentStreak = defaults.integer(forKey: "LayRuna_streak_days")
            defaults.set(currentStreak + 1, forKey: "LayRuna_streak_days")
            defaults.set(Date(), forKey: "LayRuna_last_streak_date")
        }
    }
}

// MARK: - Notification Extension

extension Notification.Name {
    static let progressUpdated = Notification.Name("progressUpdated")
}

// MARK: - Preview Helper

extension UserProgress {
    static var preview: UserProgress {
        UserProgress(
            totalXp: 1250,
            currentLevel: 13,
            currentStreak: 7,
            longestStreak: 14,
            lastStudyDate: "2025-12-22",
            totalCardsReviewed: 342,
            totalCardsCorrect: 289,
            totalSessions: 28,
            totalStudyTimeSeconds: 12450,
            accuracy: 84.5
        )
    }
}

// MARK: - Local Progress Backup (UserDefaults)

extension ProgressService {
    private enum LocalKeys {
        static let totalXP = "LayRuna_total_xp"
        static let currentLevel = "LayRuna_local_level"
        static let currentStreak = "LayRuna_streak_days"
        static let lastStudyDate = "LayRuna_last_activity"
        static let lastStreakDate = "LayRuna_last_streak_date"
        static func layerProgress(_ code: String) -> String { "layer_progress_\(code)" }
        static func layerCardIndex(_ code: String) -> String { "layer_cardIndex_\(code)" }
        static func layerStruggling(_ code: String) -> String { "layer_struggling_\(code)" }
        static let lastCompletedLayer = "LayRuna_last_completed_layer"
    }
    
    /// Save progress locally as backup
    func saveProgressLocally(xp: Int, level: Int, streak: Int) {
        UserDefaults.standard.set(xp, forKey: LocalKeys.totalXP)
        UserDefaults.standard.set(level, forKey: LocalKeys.currentLevel)
        UserDefaults.standard.set(streak, forKey: LocalKeys.currentStreak)
        UserDefaults.standard.set(Date(), forKey: LocalKeys.lastStudyDate)
        print("💾 Progress saved locally: XP=\(xp), Level=\(level), Streak=\(streak)")
    }
    
    /// Save layer-specific progress locally
    func saveLayerProgressLocally(layerCode: String, progress: Double, cardIndex: Int, cardsCorrect: Int = 0, cardsReviewed: Int = 0) {
        // Only save if better than previous
        let previousProgress = UserDefaults.standard.double(forKey: LocalKeys.layerProgress(layerCode))
        if progress >= previousProgress {
            UserDefaults.standard.set(progress, forKey: LocalKeys.layerProgress(layerCode))
        }
        UserDefaults.standard.set(cardIndex, forKey: LocalKeys.layerCardIndex(layerCode))
        
        // Track last completed layer if >= 90%
        if progress >= 0.9 {
            UserDefaults.standard.set(layerCode, forKey: LocalKeys.lastCompletedLayer)
        }
        
        print("💾 Layer \(layerCode) progress saved locally: \(Int(progress * 100))%")
    }
    
    /// Get local progress (fallback when offline)
    func getLocalProgress() -> (xp: Int, level: Int, streak: Int)? {
        let xp = UserDefaults.standard.integer(forKey: LocalKeys.totalXP)
        let level = UserDefaults.standard.integer(forKey: LocalKeys.currentLevel)
        let streak = UserDefaults.standard.integer(forKey: LocalKeys.currentStreak)
        
        // Return nil only if never saved
        guard xp > 0 || level > 0 else { return nil }
        return (xp, max(1, level), streak)
    }
    
    /// Get layer progress from local storage
    func getLayerProgressLocal(layerCode: String) -> (progress: Double, cardIndex: Int)? {
        let progress = UserDefaults.standard.double(forKey: LocalKeys.layerProgress(layerCode))
        let cardIndex = UserDefaults.standard.integer(forKey: LocalKeys.layerCardIndex(layerCode))
        
        // Return nil if never started
        guard progress > 0 || cardIndex > 0 else { return nil }
        return (progress, cardIndex)
    }
    
    /// Get last completed layer code
    func getLastCompletedLayerCode() -> String? {
        return UserDefaults.standard.string(forKey: LocalKeys.lastCompletedLayer)
    }
    
    /// Clear all local progress data
    func clearLocalProgress() {
        UserDefaults.standard.removeObject(forKey: LocalKeys.totalXP)
        UserDefaults.standard.removeObject(forKey: LocalKeys.currentLevel)
        UserDefaults.standard.removeObject(forKey: LocalKeys.currentStreak)
        UserDefaults.standard.removeObject(forKey: LocalKeys.lastStudyDate)
        UserDefaults.standard.removeObject(forKey: LocalKeys.lastStreakDate)
        UserDefaults.standard.removeObject(forKey: LocalKeys.lastCompletedLayer)
        print("🗑️ Local progress cleared")
    }
    
    /// Clear all layer progress locally
    func clearAllLayerProgressLocal() {
        let allLayers = ["1a", "1b", "1c", "2a", "2b", "2c", "2d", "3a", "3b", "3c", "3d", "3e", "3f", "3g", "3h", "4a", "4b", "4c"]
        for code in allLayers {
            UserDefaults.standard.removeObject(forKey: LocalKeys.layerProgress(code))
            UserDefaults.standard.removeObject(forKey: LocalKeys.layerCardIndex(code))
            UserDefaults.standard.removeObject(forKey: LocalKeys.layerStruggling(code))
            UserDefaults.standard.removeObject(forKey: "cafe_completed_\(code)")
        }
        print("🗑️ All layer progress cleared locally")
    }
}
