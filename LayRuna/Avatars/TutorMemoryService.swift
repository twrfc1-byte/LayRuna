//
//  TutorMemoryService.swift
//  LayRuna
//
//  Created for soft launch - January 2026
//  Handles tutor memory persistence, extraction, and session summaries
//  UPDATED: Full cloud sync to Supabase
//

import Foundation
import Combine
import Supabase

// MARK: - Cloud Sync Model

private struct CloudTutorMemory: Codable {
    let userId: String
    let studentName: String?
    let interests: [String]?
    let occupation: String?
    let learningGoals: [String]?
    let weakAreas: [String]?
    let strongAreas: [String]?
    let personalNotes: String?  // JSON string
    let sessionCount: Int?
    let lastSessionDate: String?
    let lastSessionSummary: String?
    let preferredTopics: [String]?
    let conversationHighlights: [String]?
    let familyInfo: String?
    let location: String?
    
    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case studentName = "student_name"
        case interests
        case occupation
        case learningGoals = "learning_goals"
        case weakAreas = "weak_areas"
        case strongAreas = "strong_areas"
        case personalNotes = "personal_notes"
        case sessionCount = "session_count"
        case lastSessionDate = "last_session_date"
        case lastSessionSummary = "last_session_summary"
        case preferredTopics = "preferred_topics"
        case conversationHighlights = "conversation_highlights"
        case familyInfo = "family_info"
        case location
    }
}

/// Struct for uploading to Supabase (simpler type checking)
private struct TutorMemoryRecord: Encodable {
    let userId: String
    let studentName: String
    let interests: [String]
    let occupation: String
    let learningGoals: [String]
    let weakAreas: [String]
    let strongAreas: [String]
    let personalNotes: String
    let sessionCount: Int
    /// Must be ISO8601 or omitted/`null` — never `""` (Postgres `timestamptz` rejects empty string).
    let lastSessionDate: String?
    let lastSessionSummary: String
    let preferredTopics: [String]
    let conversationHighlights: [String]
    let familyInfo: String
    let location: String
    let updatedAt: String
    
    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case studentName = "student_name"
        case interests
        case occupation
        case learningGoals = "learning_goals"
        case weakAreas = "weak_areas"
        case strongAreas = "strong_areas"
        case personalNotes = "personal_notes"
        case sessionCount = "session_count"
        case lastSessionDate = "last_session_date"
        case lastSessionSummary = "last_session_summary"
        case preferredTopics = "preferred_topics"
        case conversationHighlights = "conversation_highlights"
        case familyInfo = "family_info"
        case location
        case updatedAt = "updated_at"
    }
    
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(userId, forKey: .userId)
        try c.encode(studentName, forKey: .studentName)
        try c.encode(interests, forKey: .interests)
        try c.encode(occupation, forKey: .occupation)
        try c.encode(learningGoals, forKey: .learningGoals)
        try c.encode(weakAreas, forKey: .weakAreas)
        try c.encode(strongAreas, forKey: .strongAreas)
        try c.encode(personalNotes, forKey: .personalNotes)
        try c.encode(sessionCount, forKey: .sessionCount)
        if let lastSessionDate, !lastSessionDate.isEmpty {
            try c.encode(lastSessionDate, forKey: .lastSessionDate)
        } else {
            try c.encodeNil(forKey: .lastSessionDate)
        }
        try c.encode(lastSessionSummary, forKey: .lastSessionSummary)
        try c.encode(preferredTopics, forKey: .preferredTopics)
        try c.encode(conversationHighlights, forKey: .conversationHighlights)
        try c.encode(familyInfo, forKey: .familyInfo)
        try c.encode(location, forKey: .location)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

// MARK: - TutorMemory Model

struct TutorMemory: Codable {
    var studentName: String?
    var interests: [String] = []
    var occupation: String?
    var learningGoals: [String] = []
    var weakAreas: [String] = []
    var strongAreas: [String] = []
    var personalNotes: [String: String] = [:]
    var sessionCount: Int = 0
    var lastSessionDate: Date?
    var lastSessionSummary: String?
    var preferredTopics: [String] = []
    var conversationHighlights: [String] = []
    var familyInfo: String?
    var location: String?
    
    // MARK: - Computed Properties
    
    var hasMemories: Bool {
        return studentName != nil ||
               !interests.isEmpty ||
               occupation != nil ||
               !learningGoals.isEmpty ||
               !personalNotes.isEmpty ||
               familyInfo != nil ||
               location != nil
    }
    
    var formattedSessionCount: String {
        switch sessionCount {
        case 0: return "first"
        case 1: return "second"
        case 2: return "third"
        case 3...5: return "a few"
        case 6...15: return "several"
        default: return "many"
        }
    }
    
    /// Returns a formatted memory context string for AI prompts
    func buildContextString() -> String {
        var lines: [String] = []
        
        if let name = studentName, !name.isEmpty {
            lines.append("• Name: \(name)")
        }
        
        if let occupation = occupation, !occupation.isEmpty {
            lines.append("• Works as: \(occupation)")
        }
        
        if let location = location, !location.isEmpty {
            lines.append("• Lives in/from: \(location)")
        }
        
        if let family = familyInfo, !family.isEmpty {
            lines.append("• Family: \(family)")
        }
        
        if !interests.isEmpty {
            lines.append("• Interests: \(interests.joined(separator: ", "))")
        }
        
        if !learningGoals.isEmpty {
            lines.append("• Learning goals: \(learningGoals.joined(separator: ", "))")
        }
        
        if !preferredTopics.isEmpty {
            lines.append("• Likes to discuss: \(preferredTopics.joined(separator: ", "))")
        }
        
        if !conversationHighlights.isEmpty {
            let recent = conversationHighlights.suffix(3)
            lines.append("• Past conversation notes: \(recent.joined(separator: "; "))")
        }
        
        if let lastSummary = lastSessionSummary, !lastSummary.isEmpty {
            lines.append("• Last session: \(lastSummary)")
        }
        
        return lines.isEmpty ? "This is your first meeting! Get to know them." : lines.joined(separator: "\n")
    }
}

// MARK: - TutorMemoryService

@MainActor
class TutorMemoryService: ObservableObject {
    static let shared = TutorMemoryService()
    
    @Published var memory = TutorMemory()
    @Published var isLoading = false
    @Published var lastSyncDate: Date?
    
    /// Legacy single-slot key (pre–per-user); removed on sign-out / fresh-user cloud restore to avoid mixing accounts on one device.
    private let legacyTutorMemoryKey = "LayRuna_tutor_memory"
    
    /// Per authenticated Supabase user — tutor memory is **not** shared across accounts on the same phone.
    private func storageKey(forUserId id: UUID) -> String {
        "LayRuna_tutor_memory_" + id.uuidString.lowercased()
    }
    
    private func currentStorageKey() -> String {
        storageKey(forUserId: UserSession.shared.userId)
    }
    
    // MARK: - Initialization
    
    private init() {
        loadMemory()
    }
    
    // MARK: - Persistence
    
    /// Reload disk state for `UserSession.shared.userId` (call after login / before cloud merge).
    func reloadForCurrentUser() {
        loadMemory()
    }
    
    /// Load tutor memory from `UserDefaults` for the given user (defaults to `UserSession.shared.userId`).
    func loadMemory(forUserId explicitUserId: UUID? = nil) {
        let uid = explicitUserId ?? UserSession.shared.userId
        let key = storageKey(forUserId: uid)
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(TutorMemory.self, from: data) {
            memory = decoded
            print("📚 Loaded tutor memory for user \(uid): \(memory.sessionCount) sessions")
            return
        }
        memory = TutorMemory()
        print("📚 No local tutor memory for this user — starting empty")
    }
    
    func saveMemory() {
        let key = currentStorageKey()
        if let encoded = try? JSONEncoder().encode(memory) {
            UserDefaults.standard.set(encoded, forKey: key)
            print("💾 Saved tutor memory locally (per-user key)")
        }
        
        // Sync to Supabase in background
        Task {
            await syncToSupabase()
        }
    }
    
    func clearMemory() {
        memory = TutorMemory()
        UserDefaults.standard.removeObject(forKey: currentStorageKey())
        UserDefaults.standard.removeObject(forKey: legacyTutorMemoryKey)
        print("🗑️ Cleared tutor memory locally for current user")
        
        // Also clear from cloud
        Task {
            await clearMemoryFromCloud()
        }
    }
    
    /// Clears in-memory state and **all** tutor memory slots on device (sign-out / account switch). Does not touch cloud.
    func resetLocalStorageForSignOut() {
        memory = TutorMemory()
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: legacyTutorMemoryKey)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("LayRuna_tutor_memory_") {
            defaults.removeObject(forKey: key)
        }
        print("🗑️ Cleared all per-user tutor memory slots on device")
    }
    
    // MARK: - Memory Updates
    
    func setStudentName(_ name: String) {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        memory.studentName = name.trimmingCharacters(in: .whitespaces)
        saveMemory()
    }
    
    func recordInterest(_ interest: String) {
        let cleaned = interest.trimmingCharacters(in: .whitespaces).lowercased()
        guard !cleaned.isEmpty else { return }
        
        if !memory.interests.contains(where: { $0.lowercased() == cleaned }) {
            memory.interests.append(interest.trimmingCharacters(in: .whitespaces))
            if memory.interests.count > 10 {
                memory.interests.removeFirst()
            }
            saveMemory()
            print("📝 Recorded interest: \(interest)")
        }
    }
    
    func recordOccupation(_ occupation: String) {
        memory.occupation = occupation.trimmingCharacters(in: .whitespaces)
        saveMemory()
        print("📝 Recorded occupation: \(occupation)")
    }
    
    func recordLearningGoal(_ goal: String) {
        let cleaned = goal.trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return }
        
        if !memory.learningGoals.contains(where: { $0.lowercased() == cleaned.lowercased() }) {
            memory.learningGoals.append(cleaned)
            if memory.learningGoals.count > 5 {
                memory.learningGoals.removeFirst()
            }
            saveMemory()
            print("📝 Recorded learning goal: \(goal)")
        }
    }
    
    func recordFamilyInfo(_ info: String) {
        memory.familyInfo = info.trimmingCharacters(in: .whitespaces)
        saveMemory()
    }
    
    func recordLocation(_ location: String) {
        memory.location = location.trimmingCharacters(in: .whitespaces)
        saveMemory()
    }
    
    func recordPersonalDetail(key: String, value: String) {
        memory.personalNotes[key] = value
        saveMemory()
    }
    
    func addConversationHighlight(_ highlight: String) {
        memory.conversationHighlights.append(highlight)
        if memory.conversationHighlights.count > 10 {
            memory.conversationHighlights.removeFirst()
        }
        saveMemory()
    }
    
    func recordPreferredTopic(_ topic: String) {
        let cleaned = topic.trimmingCharacters(in: .whitespaces).lowercased()
        guard !cleaned.isEmpty else { return }
        
        if !memory.preferredTopics.contains(where: { $0.lowercased() == cleaned }) {
            memory.preferredTopics.append(topic.trimmingCharacters(in: .whitespaces))
            if memory.preferredTopics.count > 8 {
                memory.preferredTopics.removeFirst()
            }
            saveMemory()
        }
    }
    
    // MARK: - Session Tracking
    
    func incrementSessionCount() {
        memory.sessionCount += 1
        memory.lastSessionDate = Date()
        saveMemory()
        print("📊 Session count: \(memory.sessionCount)")
    }
    
    func setSessionSummary(_ summary: String) {
        memory.lastSessionSummary = summary
        saveMemory()
    }
    
    /// Store how the last session felt (e.g. "ended_well", "struggled_with_long_sentences") for next-session adaptation. Backed by Supabase via personalNotes.
    func setLastSessionMood(_ mood: String) {
        let trimmed = mood.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        memory.personalNotes["last_session_mood"] = trimmed
        saveMemory()
    }

    /// Hint for next session (e.g. "keep sentences shorter", "build on cooking topic"). Backed by Supabase via personalNotes.
    func setNextTimeHint(_ hint: String) {
        let trimmed = hint.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        memory.personalNotes["next_time_hint"] = trimmed
        saveMemory()
    }
    
    // MARK: - AI-Powered Memory Extraction
    
    /// Call this after each conversation turn to extract personal information
    func extractMemoryFromMessage(_ userMessage: String) {
        guard userMessage.count > 10 else { return }
        
        let lowercased = userMessage.lowercased()
        extractDirectPatterns(from: lowercased, original: userMessage)
    }
    
    /// Quick pattern matching for common phrases
    private func extractDirectPatterns(from lowercased: String, original: String) {
        // Name patterns
        let namePatterns = ["my name is ", "i'm ", "call me ", "me llamo ", "soy "]
        for pattern in namePatterns {
            if lowercased.contains(pattern),
               let range = lowercased.range(of: pattern) {
                let afterPattern = String(original[range.upperBound...])
                let name = extractFirstWord(from: afterPattern)
                if isValidName(name) && memory.studentName == nil {
                    setStudentName(name)
                    break
                }
            }
        }
        
        // Work patterns
        if lowercased.contains("i work") || lowercased.contains("my job") || lowercased.contains("trabajo") {
            let workPatterns = ["i work as a ", "i work as ", "i'm a ", "my job is ", "trabajo como "]
            for pattern in workPatterns {
                if let range = lowercased.range(of: pattern) {
                    let afterPattern = String(original[range.upperBound...])
                    let occupation = extractPhrase(from: afterPattern, maxWords: 3)
                    if !occupation.isEmpty {
                        recordOccupation(occupation)
                        break
                    }
                }
            }
        }
        
        // Interest patterns
        let interestPatterns = ["i love ", "i like ", "i enjoy ", "my hobby is ", "i'm into ", "me gusta ", "me encanta "]
        for pattern in interestPatterns {
            if lowercased.contains(pattern) {
                if let range = lowercased.range(of: pattern) {
                    let afterPattern = String(original[range.upperBound...])
                    let interest = extractPhrase(from: afterPattern, maxWords: 4)
                    if !interest.isEmpty {
                        recordInterest(interest)
                    }
                }
            }
        }
        
        // Family patterns
        if lowercased.contains("my family") || lowercased.contains("my wife") ||
           lowercased.contains("my husband") || lowercased.contains("my kids") ||
           lowercased.contains("my children") || lowercased.contains("mi familia") ||
           lowercased.contains("mi esposa") || lowercased.contains("mi esposo") ||
           lowercased.contains("mis hijos") {
            recordFamilyInfo(original)
        }
        
        // Sibling count (so we never ask "how many siblings" again)
        extractSiblingCount(from: lowercased, original: original)
        
        // Location patterns
        let locationPatterns = ["i live in ", "i'm from ", "i am from ", "vivo en ", "soy de "]
        for pattern in locationPatterns {
            if let range = lowercased.range(of: pattern) {
                let afterPattern = String(original[range.upperBound...])
                let location = extractPhrase(from: afterPattern, maxWords: 3)
                if !location.isEmpty {
                    recordLocation(location)
                    break
                }
            }
        }
        
        // Learning goal patterns
        let goalPatterns = ["i want to learn ", "i'm learning ", "my goal is ", "quiero aprender "]
        for pattern in goalPatterns {
            if let range = lowercased.range(of: pattern) {
                let afterPattern = String(original[range.upperBound...])
                let goal = extractPhrase(from: afterPattern, maxWords: 5)
                if !goal.isEmpty {
                    recordLearningGoal(goal)
                    break
                }
            }
        }
    }
    
    private func extractFirstWord(from text: String) -> String {
        let words = text.components(separatedBy: .whitespaces)
        return words.first?.trimmingCharacters(in: .punctuationCharacters) ?? ""
    }
    
    private func extractPhrase(from text: String, maxWords: Int) -> String {
        let words = text.components(separatedBy: .whitespaces)
            .prefix(maxWords)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
        return words.joined(separator: " ")
    }
    
    /// Extract sibling count so the tutor never asks "how many siblings" again.
    private func extractSiblingCount(from lowercased: String, original: String) {
        let numberWordsEn = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        let numberWordsEs = ["cero", "uno", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez"]
        let digitWords = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10"]
        guard lowercased.contains("hermano") || lowercased.contains("hermana") || lowercased.contains("sibling") || lowercased.contains("brother") || lowercased.contains("sister") else { return }
        var num: String?
        if let regex = try? NSRegularExpression(pattern: #"(\d+)\s*(hermano|hermana|sibling|brother|sister)"#),
           let match = regex.firstMatch(in: lowercased, range: NSRange(lowercased.startIndex..., in: lowercased)),
           let r = Range(match.range(at: 1), in: lowercased) { num = String(lowercased[r]) }
        if num == nil, let regex = try? NSRegularExpression(pattern: #"(tengo|have|has)\s+(\d+)\s*(hermano|hermana|sibling|brother|sister)"#),
           let match = regex.firstMatch(in: lowercased, range: NSRange(lowercased.startIndex..., in: lowercased)),
           let r = Range(match.range(at: 2), in: lowercased) { num = String(lowercased[r]) }
        if num == nil {
            for (word, digit) in zip(numberWordsEn, digitWords) {
                if lowercased.contains(word) && (lowercased.contains("sibling") || lowercased.contains("brother") || lowercased.contains("sister") || lowercased.contains("hermano") || lowercased.contains("hermana")) {
                    num = digit
                    break
                }
            }
        }
        if num == nil {
            for (word, digit) in zip(numberWordsEs, digitWords) {
                if lowercased.contains(word) && (lowercased.contains("hermano") || lowercased.contains("hermana")) {
                    num = digit
                    break
                }
            }
        }
        guard let n = num else { return }
        let existing = memory.familyInfo ?? ""
        let addition = existing.isEmpty ? "Has \(n) sibling(s)." : "\(existing) Has \(n) sibling(s)."
        recordFamilyInfo(addition)
    }
    
    private func isValidName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 && trimmed.count <= 20 else { return false }
        return trimmed.allSatisfy { $0.isLetter }
    }
    
    // MARK: - Session Summary Generation
    
    func generateSessionSummary(from messages: [(role: String, content: String)]) -> String {
        var topics: Set<String> = []
        
        for message in messages where message.role == "user" {
            let words = message.content.lowercased().components(separatedBy: .whitespaces)
            
            let topicKeywords = ["playa", "beach", "trabajo", "work", "familia", "family",
                                 "comida", "food", "viaje", "travel", "música", "music",
                                 "película", "movie", "libro", "book", "deporte", "sport",
                                 "casa", "house", "amigo", "friend", "tiempo", "weather"]
            
            for keyword in topicKeywords {
                if words.contains(keyword) {
                    topics.insert(keyword)
                }
            }
        }
        
        let topicList = topics.isEmpty ? "general conversation" : topics.joined(separator: ", ")
        return "Practiced vocabulary through conversation about \(topicList). Session \(memory.sessionCount + 1)."
    }
    
    // MARK: - Supabase Sync
    
    /// Non-empty ISO8601 for `updated_at` (Postgres `timestamptz`).
    private static func iso8601Now(using formatter: ISO8601DateFormatter) -> String {
        let s = formatter.string(from: Date())
        if !s.isEmpty { return s }
        let fallback = ISO8601DateFormatter()
        fallback.formatOptions = [.withInternetDateTime]
        return fallback.string(from: Date())
    }
    
    private func syncToSupabase() async {
        // RLS requires `user_id = auth.uid()`. After a fresh install, `UserSession.userId` may still be a
        // **device** UUID while the Supabase client already has a JWT for the real account — upserting the
        // device id causes: "new row violates row-level security policy". Always use the auth session id.
        let supabase = LayRunaSupabaseService.shared.client
        let authUserId: UUID
        do {
            authUserId = try await supabase.auth.session.user.id
        } catch {
            print("⚠️ Cannot sync tutor memory — no Supabase session: \(error.localizedDescription)")
            return
        }
        if authUserId == UUID(uuidString: "00000000-0000-0000-0000-000000000000") {
            return
        }
        if authUserId != UserSession.shared.userId {
            print("⚠️ Tutor sync: using auth user id \(authUserId) (UserSession id \(UserSession.shared.userId) — RLS requires auth id)")
        }
        
        // Format dates for Postgres: never send "" for a date column (timestamptz rejects it).
        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let lastSessionDateStr: String? = memory.lastSessionDate.map { dateFormatter.string(from: $0) }
        let updatedAtStr = Self.iso8601Now(using: dateFormatter)
        
        // Convert personalNotes to JSON string
        let notesData = try? JSONEncoder().encode(memory.personalNotes)
        let notesJson = notesData.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        
        // Build the record as a simple struct to avoid type-check complexity
        let record = TutorMemoryRecord(
            userId: authUserId.uuidString,
            studentName: memory.studentName ?? "",
            interests: memory.interests,
            occupation: memory.occupation ?? "",
            learningGoals: memory.learningGoals,
            weakAreas: memory.weakAreas,
            strongAreas: memory.strongAreas,
            personalNotes: notesJson,
            sessionCount: memory.sessionCount,
            lastSessionDate: lastSessionDateStr,
            lastSessionSummary: memory.lastSessionSummary ?? "",
            preferredTopics: memory.preferredTopics,
            conversationHighlights: memory.conversationHighlights,
            familyInfo: memory.familyInfo ?? "",
            location: memory.location ?? "",
            updatedAt: updatedAtStr
        )
        
        do {
            try await supabase
                .from("tutor_memory")
                .upsert(record, onConflict: "user_id")
                .execute()
            
            await MainActor.run {
                self.lastSyncDate = Date()
            }
            print("☁️ Tutor memory synced to cloud")
        } catch {
            print("⚠️ Failed to sync tutor memory: \(error.localizedDescription)")
        }
    }
    
    /// Restore tutor memory from cloud (call on sign-in)
    func restoreFromCloud(userId: String) async {
        print("📥 Restoring tutor memory from cloud...")
        
        await MainActor.run {
            // Use the **auth** user id for the disk key — `UserSession.userId` may still be a device UUID here.
            if let uid = UUID(uuidString: userId) {
                self.loadMemory(forUserId: uid)
            } else {
                self.loadMemory()
            }
        }
        
        let supabase = LayRunaSupabaseService.shared.client
        
        do {
            let response: [CloudTutorMemory] = try await supabase
                .from("tutor_memory")
                .select("*")
                .eq("user_id", value: userId)
                .execute()
                .value
            
            if let cloudMemory = response.first {
                await MainActor.run {
                    // Restore memory from cloud
                    self.memory.studentName = cloudMemory.studentName?.isEmpty == false ? cloudMemory.studentName : nil
                    self.memory.interests = cloudMemory.interests ?? []
                    self.memory.occupation = cloudMemory.occupation?.isEmpty == false ? cloudMemory.occupation : nil
                    self.memory.learningGoals = cloudMemory.learningGoals ?? []
                    self.memory.weakAreas = cloudMemory.weakAreas ?? []
                    self.memory.strongAreas = cloudMemory.strongAreas ?? []
                    self.memory.sessionCount = cloudMemory.sessionCount ?? 0
                    self.memory.lastSessionSummary = cloudMemory.lastSessionSummary?.isEmpty == false ? cloudMemory.lastSessionSummary : nil
                    self.memory.preferredTopics = cloudMemory.preferredTopics ?? []
                    self.memory.conversationHighlights = cloudMemory.conversationHighlights ?? []
                    self.memory.familyInfo = cloudMemory.familyInfo?.isEmpty == false ? cloudMemory.familyInfo : nil
                    self.memory.location = cloudMemory.location?.isEmpty == false ? cloudMemory.location : nil
                    
                    // Parse last session date
                    if let dateStr = cloudMemory.lastSessionDate, !dateStr.isEmpty {
                        let formatter = ISO8601DateFormatter()
                        self.memory.lastSessionDate = formatter.date(from: dateStr)
                    }
                    
                    // Parse personal notes from JSON string
                    if let notesStr = cloudMemory.personalNotes, !notesStr.isEmpty,
                       let notesData = notesStr.data(using: .utf8),
                       let notes = try? JSONDecoder().decode([String: String].self, from: notesData) {
                        self.memory.personalNotes = notes
                    }
                    
                    // Save to local storage too (per-user key)
                    if let encoded = try? JSONEncoder().encode(self.memory),
                       let uid = UUID(uuidString: userId) {
                        UserDefaults.standard.set(encoded, forKey: self.storageKey(forUserId: uid))
                        UserDefaults.standard.removeObject(forKey: self.legacyTutorMemoryKey)
                    }
                    
                    self.lastSyncDate = Date()
                }
                
                print("✅ Tutor memory restored from cloud: \(cloudMemory.sessionCount ?? 0) sessions, name: \(cloudMemory.studentName ?? "unknown")")
            } else {
                // New user (or no row yet): do **not** keep another account’s legacy single-slot cache.
                await MainActor.run {
                    self.memory = TutorMemory()
                    if let uid = UUID(uuidString: userId) {
                        UserDefaults.standard.removeObject(forKey: self.storageKey(forUserId: uid))
                    }
                    UserDefaults.standard.removeObject(forKey: self.legacyTutorMemoryKey)
                    print("📝 No tutor memory row in cloud — cleared local tutor memory for this user (session count starts fresh)")
                }
            }
        } catch {
            print("⚠️ Failed to restore tutor memory: \(error.localizedDescription)")
            // Fall back to per-user local disk only (never legacy shared bucket)
            await MainActor.run {
                self.loadMemory()
            }
        }
    }
    
    /// Clear memory from cloud (only when user explicitly clears it)
    func clearMemoryFromCloud() async {
        let supabase = LayRunaSupabaseService.shared.client
        let authUserId: UUID
        do {
            authUserId = try await supabase.auth.session.user.id
        } catch {
            print("⚠️ Cannot clear tutor memory from cloud — no Supabase session")
            return
        }
        if authUserId == UUID(uuidString: "00000000-0000-0000-0000-000000000000") {
            return
        }
        
        do {
            try await supabase
                .from("tutor_memory")
                .delete()
                .eq("user_id", value: authUserId.uuidString)
                .execute()
            
            print("☁️ Tutor memory cleared from cloud")
        } catch {
            print("⚠️ Failed to clear tutor memory from cloud: \(error.localizedDescription)")
        }
    }
}

// MARK: - Preview Helpers

#if DEBUG
extension TutorMemory {
    static var preview: TutorMemory {
        var memory = TutorMemory()
        memory.studentName = "Sarah"
        memory.occupation = "software engineer"
        memory.interests = ["hiking", "cooking", "photography"]
        memory.learningGoals = ["business Spanish", "travel to Spain"]
        memory.familyInfo = "Has two kids"
        memory.location = "San Francisco"
        memory.sessionCount = 5
        memory.lastSessionSummary = "Practiced food vocabulary, talked about weekend plans"
        memory.conversationHighlights = [
            "Planning trip to Barcelona",
            "Learning Spanish for work meetings"
        ]
        return memory
    }
}
#endif
