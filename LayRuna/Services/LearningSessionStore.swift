//
//  LearningSessionStore.swift
//  LayRuna — "resume where you left off" for the Classroom lesson, the Café scene and the deck.
//  supabase/functions/ai-tutor/CONTRACT.md "Resume where you left off (both clients)";
//  supabase/migrations/20261022120000_learning_sessions.sql.
//
//  One row per learner × kind × layer × target language in `public.learning_sessions`, plus a local
//  mirror per user (UserDefaults) so offline closes are never lost and sync on the next open.
//  • Saves: the local copy is written at once; the server write is debounced to ≤ 1 per 2 s per
//    session, with an immediate write on close. Server writes run in order (a delete after a save
//    always lands last).
//  • Loads: local vs server, the newest `updated_at` wins. Older than 30 days, or `complete`, is
//    ignored (and cleaned up).
//  • Completion: the row is deleted (offline: a local tombstone, pushed on the next open).
//  • Never blocks the UI and never surfaces an error: failures are logged. When the table doesn't
//    exist yet (migration not applied) the server is skipped for this run and the local copy is used.
//

import Combine
import Foundation
import Supabase

// MARK: - Kinds and state shapes (v: 1)

nonisolated enum LearningSessionKind: String, Codable, Sendable, CaseIterable {
    case lesson, cafe, deck
}

/// Classroom lesson state (`kind = "lesson"`).
nonisolated struct LessonResumeState: Codable, Sendable {
    var v: Int = 1
    var planStageIds: [String] = []
    /// Next stage to run.
    var stageIndex: Int = 0
    var completedStageIds: [String] = []
    /// Checks already finished within `stageIndex`.
    var checkIndex: Int = 0
    var counts = BrainCheckCounts()
    var mistakes: [BrainMistake] = []
    var retaughtStages: [String] = []
    var bestScores: [String: Double] = [:]
    var learnerLines: [String] = []
    var elapsedSec: Int = 0
    var complete: Bool?
    // Extras (not in the contract table; other clients ignore them).
    var inputs: BrainInputs?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = (try? c.decodeIfPresent(Int.self, forKey: .v)) ?? 1
        planStageIds = (try? c.decodeIfPresent([String].self, forKey: .planStageIds)) ?? []
        stageIndex = (try? c.decodeIfPresent(Int.self, forKey: .stageIndex)) ?? 0
        completedStageIds = (try? c.decodeIfPresent([String].self, forKey: .completedStageIds)) ?? []
        checkIndex = (try? c.decodeIfPresent(Int.self, forKey: .checkIndex)) ?? 0
        counts = (try? c.decodeIfPresent(BrainCheckCounts.self, forKey: .counts)) ?? BrainCheckCounts()
        mistakes = (try? c.decodeIfPresent([BrainMistake].self, forKey: .mistakes)) ?? []
        retaughtStages = (try? c.decodeIfPresent([String].self, forKey: .retaughtStages)) ?? []
        bestScores = (try? c.decodeIfPresent([String: Double].self, forKey: .bestScores)) ?? [:]
        learnerLines = (try? c.decodeIfPresent([String].self, forKey: .learnerLines)) ?? []
        elapsedSec = (try? c.decodeIfPresent(Int.self, forKey: .elapsedSec)) ?? 0
        complete = try? c.decodeIfPresent(Bool.self, forKey: .complete)
        inputs = try? c.decodeIfPresent(BrainInputs.self, forKey: .inputs)
    }
}

/// Café scene state (`kind = "cafe"`).
nonisolated struct CafeResumeState: Codable, Sendable {
    nonisolated struct Message: Codable, Sendable {
        var role: String          // "assistant" | "user"
        var content: String
        var translation: String?
    }

    /// A key phrase's pronunciation (PronunciationScore isn't Codable; this is its saved form).
    nonisolated struct Pronunciation: Codable, Sendable {
        nonisolated struct Word: Codable, Sendable {
            var word: String
            var accuracy: Double
            var error: String?
        }
        var phrase: String
        var overall: Double
        var accuracy: Double
        var fluency: Double
        var completeness: Double
        var words: [Word]
    }

    var v: Int = 1
    var stageIndex: Int = 0
    var keySaid: [String] = []
    var usedWords: [String] = []
    /// The last 16 messages.
    var messages: [Message] = []
    var corrections: [BrainCorrection] = []
    /// Normalised phrase → pronunciation score 0–100 (shared shape with the web app).
    var pronunciation: [String: Double] = [:]
    var elapsedSec: Int = 0
    var learnerTurns: Int = 0
    var complete: Bool?
    // Extras (not in the contract table; other clients ignore them).
    var stagesTotal: Int?
    /// cardId → the full pronunciation of that key phrase (iOS extra).
    var pronunciationDetail: [String: Pronunciation]?
    var stageTitles: [String]?
    var completedStages: [Int]?
    var keyPhrases: [BrainKeyPhrase]?
    var scenarioTitle: String?
    var spokenTurns: Int?
    var typedTurns: Int?
    var learnerLines: [String]?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = (try? c.decodeIfPresent(Int.self, forKey: .v)) ?? 1
        stageIndex = (try? c.decodeIfPresent(Int.self, forKey: .stageIndex)) ?? 0
        keySaid = (try? c.decodeIfPresent([String].self, forKey: .keySaid)) ?? []
        usedWords = (try? c.decodeIfPresent([String].self, forKey: .usedWords)) ?? []
        messages = (try? c.decodeIfPresent([Message].self, forKey: .messages)) ?? []
        corrections = (try? c.decodeIfPresent([BrainCorrection].self, forKey: .corrections)) ?? []
        pronunciation = (try? c.decodeIfPresent([String: Double].self, forKey: .pronunciation)) ?? [:]
        elapsedSec = (try? c.decodeIfPresent(Int.self, forKey: .elapsedSec)) ?? 0
        learnerTurns = (try? c.decodeIfPresent(Int.self, forKey: .learnerTurns)) ?? 0
        complete = try? c.decodeIfPresent(Bool.self, forKey: .complete)
        stagesTotal = try? c.decodeIfPresent(Int.self, forKey: .stagesTotal)
        pronunciationDetail = try? c.decodeIfPresent([String: Pronunciation].self, forKey: .pronunciationDetail)
        stageTitles = try? c.decodeIfPresent([String].self, forKey: .stageTitles)
        completedStages = try? c.decodeIfPresent([Int].self, forKey: .completedStages)
        keyPhrases = try? c.decodeIfPresent([BrainKeyPhrase].self, forKey: .keyPhrases)
        scenarioTitle = try? c.decodeIfPresent(String.self, forKey: .scenarioTitle)
        spokenTurns = try? c.decodeIfPresent(Int.self, forKey: .spokenTurns)
        typedTurns = try? c.decodeIfPresent(Int.self, forKey: .typedTurns)
        learnerLines = try? c.decodeIfPresent([String].self, forKey: .learnerLines)
    }
}

/// Deck state (`kind = "deck"`): only what `layer_progress` lacks — the shuffled card order, the
/// phase and the review queue. Cards are identified by their target text (stable across loads).
nonisolated struct DeckResumeState: Codable, Sendable {
    var v: Int = 1
    var order: [String] = []
    var phase: String = "main"          // "main" | "review" | "summary"
    var cardIndex: Int = 0
    var reviewQueue: [String] = []
    var totalReviewed: Int = 0
    var totalCorrect: Int = 0
    var complete: Bool?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = (try? c.decodeIfPresent(Int.self, forKey: .v)) ?? 1
        order = (try? c.decodeIfPresent([String].self, forKey: .order)) ?? []
        phase = (try? c.decodeIfPresent(String.self, forKey: .phase)) ?? "main"
        cardIndex = (try? c.decodeIfPresent(Int.self, forKey: .cardIndex)) ?? 0
        reviewQueue = (try? c.decodeIfPresent([String].self, forKey: .reviewQueue)) ?? []
        totalReviewed = (try? c.decodeIfPresent(Int.self, forKey: .totalReviewed)) ?? 0
        totalCorrect = (try? c.decodeIfPresent(Int.self, forKey: .totalCorrect)) ?? 0
        complete = try? c.decodeIfPresent(Bool.self, forKey: .complete)
    }
}

/// What list screens show for an open session ("Continue · Scene 2 of 3").
nonisolated struct LearningSessionSummary: Sendable, Equatable, Identifiable {
    var id: String { "\(kind.rawValue)|\(layerCode)" }
    let kind: LearningSessionKind
    let layerCode: String
    let updatedAt: Date
    /// Lesson: stages completed. Café: the current stage (1-based).
    let current: Int
    let total: Int?
}

// MARK: - Store

@MainActor
final class LearningSessionStore: ObservableObject {
    static let shared = LearningSessionStore()

    nonisolated static let maxAge: TimeInterval = 30 * 24 * 3600
    nonisolated static let debounce: TimeInterval = 2
    private static let table = "learning_sessions"

    /// Open lesson / café sessions for the current target language, keyed by `summaryKey`.
    @Published private(set) var summaries: [String: LearningSessionSummary] = [:]

    /// One local copy (or tombstone) of a session.
    private nonisolated struct LocalEntry: Codable, Sendable {
        var kind: String
        var layerCode: String
        var targetLang: String
        var updatedAt: Date
        var state: Data?
        var deleted: Bool
        /// Not yet confirmed by the server.
        var dirty: Bool
    }

    private nonisolated struct Row: Codable, Sendable {
        let user_id: String?
        let kind: String
        let layer_code: String
        let target_lang: String
        let state: BrainJSON?
        let updated_at: String?
    }

    /// `complete: true` or an unknown version → start fresh.
    private nonisolated struct CompleteFlag: Decodable {
        var complete: Bool?
        var v: Int?
        var startFresh: Bool { complete == true || (v != nil && v != 1) }
    }

    private var cacheUserId: String?
    private var entries: [String: LocalEntry] = [:]
    private var pending: [String: LocalEntry] = [:]
    private var lastRemoteWrite: [String: Date] = [:]
    private var flushTasks: [String: Task<Void, Never>] = [:]
    /// Serial chain of server operations, so they land in the order they were made.
    private var tail: Task<Void, Never>?
    /// The table isn't there (migration not applied) or the server refused it: local only this run.
    private var remoteUnavailable = false
    private var loggedUnavailable = false
    private var lastListFetch: Date?

    private init() {}

    // MARK: Keys

    static var targetLang: String { UserSession.shared.targetLanguage.code }

    nonisolated static func normalize(_ layerCode: String) -> String {
        layerCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func key(_ kind: LearningSessionKind, _ layerCode: String, _ lang: String) -> String {
        "\(kind.rawValue)|\(normalize(layerCode))|\(lang)"
    }

    nonisolated static func summaryKey(_ kind: LearningSessionKind, _ layerCode: String) -> String {
        "\(kind.rawValue)|\(normalize(layerCode))"
    }

    func summary(_ kind: LearningSessionKind, layerCode: String) -> LearningSessionSummary? {
        summaries[Self.summaryKey(kind, layerCode)]
    }

    // MARK: Local mirror (per user)

    private var userId: String { UserSession.shared.userIdForServices.uuidString }
    private var defaultsKey: String { "LayRuna_learning_sessions_\(userId)" }

    private func ensureLoaded() {
        let uid = userId
        guard cacheUserId != uid else { return }
        cacheUserId = uid
        pending = [:]
        flushTasks.values.forEach { $0.cancel() }
        flushTasks = [:]
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([String: LocalEntry].self, from: data) {
            entries = decoded
        } else {
            entries = [:]
        }
        // Drop expired copies.
        let cutoff = Date().addingTimeInterval(-Self.maxAge)
        let before = entries.count
        entries = entries.filter { $0.value.updatedAt >= cutoff }
        if entries.count != before { persistLocal() }
    }

    private func persistLocal() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }

    // MARK: Save / delete

    /// Saves a session: the local copy now, the server within 2 s (or now when `immediate`).
    func save<S: Encodable>(_ state: S, kind: LearningSessionKind, layerCode: String, immediate: Bool = false) {
        ensureLoaded()
        guard let data = try? JSONEncoder().encode(state) else { return }
        guard data.count <= 60_000 else {
            print("⚠️ Resume: \(kind.rawValue) \(layerCode) state too large (\(data.count) B) — not saved")
            return
        }
        let lang = Self.targetLang
        let k = Self.key(kind, layerCode, lang)
        let entry = LocalEntry(kind: kind.rawValue, layerCode: Self.normalize(layerCode), targetLang: lang,
                               updatedAt: Date(), state: data, deleted: false, dirty: true)
        entries[k] = entry
        persistLocal()
        updateSummary(entry)
        pending[k] = entry
        scheduleFlush(k, immediate: immediate)
    }

    /// Finished: remove the session everywhere.
    func delete(kind: LearningSessionKind, layerCode: String) {
        ensureLoaded()
        let lang = Self.targetLang
        let k = Self.key(kind, layerCode, lang)
        flushTasks[k]?.cancel(); flushTasks[k] = nil
        pending[k] = nil
        let tomb = LocalEntry(kind: kind.rawValue, layerCode: Self.normalize(layerCode), targetLang: lang,
                              updatedAt: Date(), state: nil, deleted: true, dirty: true)
        entries[k] = tomb
        persistLocal()
        summaries[Self.summaryKey(kind, layerCode)] = nil
        enqueueRemote { [weak self] in await self?.pushDelete(k, tomb) }
    }

    private func scheduleFlush(_ k: String, immediate: Bool) {
        if immediate {
            flushTasks[k]?.cancel(); flushTasks[k] = nil
            flush(k)
            return
        }
        guard flushTasks[k] == nil else { return }   // a write is already scheduled; it takes the latest state
        let wait = max(0, Self.debounce - Date().timeIntervalSince(lastRemoteWrite[k] ?? .distantPast))
        flushTasks[k] = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            self?.flushTasks[k] = nil
            self?.flush(k)
        }
    }

    private func flush(_ k: String) {
        guard let e = pending.removeValue(forKey: k) else { return }
        lastRemoteWrite[k] = Date()
        enqueueRemote { [weak self] in await self?.pushUpsert(k, e) }
    }

    private func enqueueRemote(_ op: @escaping @MainActor () async -> Void) {
        let prev = tail
        tail = Task { @MainActor in
            await prev?.value
            await op()
        }
    }

    // MARK: Load

    /// The saved session to resume, if any (newest of local / server; not complete; < 30 days old).
    func load<S: Decodable>(_ type: S.Type, kind: LearningSessionKind, layerCode: String) async -> (state: S, updatedAt: Date)? {
        ensureLoaded()
        let lang = Self.targetLang
        let k = Self.key(kind, layerCode, lang)
        let local = entries[k]
        let remote = await fetchRemote(kind: kind, layerCode: layerCode, lang: lang)

        var chosen: LocalEntry?
        var usedLocal = true
        switch remote {
        case .unavailable:
            chosen = local
        case .none:
            chosen = local
            if let local, !local.dirty, !local.deleted {
                // Removed elsewhere (finished on another device) — our copy is already synced, so it's stale.
                entries[k] = nil
                persistLocal()
                chosen = nil
            }
        case .row(let r):
            if let local, local.updatedAt >= r.updatedAt.addingTimeInterval(-0.001) {
                chosen = local
            } else {
                chosen = r
                usedLocal = false
                entries[k] = r
                persistLocal()
            }
        }
        // Push an offline change now that we're back.
        if usedLocal, let c = chosen, c.dirty {
            if c.deleted { enqueueRemote { [weak self] in await self?.pushDelete(k, c) } }
            else { enqueueRemote { [weak self] in await self?.pushUpsert(k, c) } }
        }

        guard let c = chosen, !c.deleted, let data = c.state else { return nil }
        if c.updatedAt < Date().addingTimeInterval(-Self.maxAge) {
            delete(kind: kind, layerCode: layerCode)
            return nil
        }
        if (try? JSONDecoder().decode(CompleteFlag.self, from: data))?.startFresh == true { return nil }
        do {
            let state = try JSONDecoder().decode(S.self, from: data)
            return (state, c.updatedAt)
        } catch {
            print("⚠️ Resume: \(kind.rawValue) \(layerCode) state unreadable — starting fresh (\(error))")
            return nil
        }
    }

    /// The local copy only (synchronous; e.g. a view model's init).
    func loadLocal<S: Decodable>(_ type: S.Type, kind: LearningSessionKind, layerCode: String) -> (state: S, updatedAt: Date)? {
        ensureLoaded()
        guard let c = entries[Self.key(kind, layerCode, Self.targetLang)], !c.deleted, let data = c.state,
              c.updatedAt >= Date().addingTimeInterval(-Self.maxAge) else { return nil }
        if (try? JSONDecoder().decode(CompleteFlag.self, from: data))?.startFresh == true { return nil }
        guard let s = try? JSONDecoder().decode(S.self, from: data) else { return nil }
        return (s, c.updatedAt)
    }

    // MARK: Summaries for list screens

    /// One query for all of the learner's rows, merged with the local copies. Call on appear.
    func refreshSummaries() async {
        ensureLoaded()
        rebuildSummaries()
        // Screens that rebuild (progress hydration) appear again: one server query per few seconds.
        if let last = lastListFetch, Date().timeIntervalSince(last) < 5 { return }
        lastListFetch = Date()
        guard let rows = await fetchAllRemote() else { return }
        let lang = Self.targetLang
        var remoteKeys = Set<String>()
        for r in rows {
            let k = "\(r.kind)|\(r.layerCode)|\(r.targetLang)"
            remoteKeys.insert(k)
            if let local = entries[k], local.updatedAt >= r.updatedAt.addingTimeInterval(-0.001) {
                if local.dirty {
                    if local.deleted { enqueueRemote { [weak self] in await self?.pushDelete(k, local) } }
                    else { enqueueRemote { [weak self] in await self?.pushUpsert(k, local) } }
                }
            } else {
                entries[k] = r
            }
        }
        for (k, e) in entries where !remoteKeys.contains(k) && e.targetLang == lang {
            if e.dirty {
                if e.deleted { enqueueRemote { [weak self] in await self?.pushDelete(k, e) } }
                else { enqueueRemote { [weak self] in await self?.pushUpsert(k, e) } }
            } else {
                entries[k] = nil    // gone on the server (finished elsewhere)
            }
        }
        persistLocal()
        rebuildSummaries()
    }

    private func rebuildSummaries() {
        let lang = Self.targetLang
        var out: [String: LearningSessionSummary] = [:]
        for e in entries.values where e.targetLang == lang {
            if let s = Self.makeSummary(e) { out[Self.summaryKey(s.kind, s.layerCode)] = s }
        }
        if out != summaries { summaries = out }
    }

    private func updateSummary(_ e: LocalEntry) {
        guard let kind = LearningSessionKind(rawValue: e.kind), kind != .deck else { return }
        let k = Self.summaryKey(kind, e.layerCode)
        let s = Self.makeSummary(e)
        if summaries[k] != s { summaries[k] = s }
    }

    private nonisolated static func makeSummary(_ e: LocalEntry) -> LearningSessionSummary? {
        guard !e.deleted, let data = e.state, let kind = LearningSessionKind(rawValue: e.kind),
              e.updatedAt >= Date().addingTimeInterval(-maxAge) else { return nil }
        if (try? JSONDecoder().decode(CompleteFlag.self, from: data))?.startFresh == true { return nil }
        switch kind {
        case .lesson:
            guard let s = try? JSONDecoder().decode(LessonResumeState.self, from: data) else { return nil }
            let total = s.planStageIds.count
            return LearningSessionSummary(kind: .lesson, layerCode: e.layerCode, updatedAt: e.updatedAt,
                                          current: s.completedStageIds.count, total: total > 0 ? total : nil)
        case .cafe:
            guard let s = try? JSONDecoder().decode(CafeResumeState.self, from: data), !s.messages.isEmpty else { return nil }
            let total = s.stagesTotal ?? s.stageTitles.map(\.count)
            let current = s.stageIndex + 1
            return LearningSessionSummary(kind: .cafe, layerCode: e.layerCode, updatedAt: e.updatedAt,
                                          current: total.map { min(current, max($0, 1)) } ?? current,
                                          total: (total ?? 0) > 0 ? total : nil)
        case .deck:
            return nil
        }
    }

    // MARK: Server

    private nonisolated enum RemoteResult: Sendable {
        case unavailable
        case none
        case row(LocalEntry)
    }

    private var canUseRemote: Bool { !remoteUnavailable && UserSession.shared.isAuthenticated }

    private func authUserId() async -> String? {
        guard let session = try? await LayRunaSupabaseService.shared.client.auth.session else { return nil }
        return session.user.id.uuidString
    }

    private func fetchRemote(kind: LearningSessionKind, layerCode: String, lang: String) async -> RemoteResult {
        guard canUseRemote else { return .unavailable }
        let op: @MainActor () async -> RemoteResult = { [weak self] in
            guard let self, let uid = await self.authUserId() else { return .unavailable }
            do {
                let rows: [Row] = try await LayRunaSupabaseService.shared.client
                    .from(Self.table)
                    .select("kind,layer_code,target_lang,state,updated_at")
                    .eq("user_id", value: uid)
                    .eq("kind", value: kind.rawValue)
                    .eq("layer_code", value: Self.normalize(layerCode))
                    .eq("target_lang", value: lang)
                    .limit(1)
                    .execute()
                    .value
                guard let r = rows.first, let e = Self.entry(from: r) else { return .none }
                return .row(e)
            } catch {
                self.handleRemoteError(error, op: "load")
                return .unavailable
            }
        }
        // Never hold the screen for long: after 4 s the local copy is used.
        return await withTaskGroup(of: RemoteResult.self) { group in
            group.addTask { @MainActor in await op() }
            group.addTask {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                return .unavailable
            }
            let first = await group.next() ?? .unavailable
            group.cancelAll()
            return first
        }
    }

    private func fetchAllRemote() async -> [LocalEntry]? {
        guard canUseRemote, let uid = await authUserId() else { return nil }
        do {
            let rows: [Row] = try await LayRunaSupabaseService.shared.client
                .from(Self.table)
                .select("kind,layer_code,target_lang,state,updated_at")
                .eq("user_id", value: uid)
                .execute()
                .value
            return rows.compactMap(Self.entry(from:))
        } catch {
            handleRemoteError(error, op: "list")
            return nil
        }
    }

    private func pushUpsert(_ k: String, _ e: LocalEntry) async {
        guard canUseRemote, !e.deleted, let data = e.state,
              let state = try? JSONDecoder().decode(BrainJSON.self, from: data),
              let uid = await authUserId() else { return }
        let row = Row(user_id: uid, kind: e.kind, layer_code: e.layerCode, target_lang: e.targetLang,
                      state: state, updated_at: Self.format(e.updatedAt))
        do {
            try await LayRunaSupabaseService.shared.client
                .from(Self.table)
                .upsert(row, onConflict: "user_id,kind,layer_code,target_lang")
                .execute()
            markSynced(k, e)
        } catch {
            handleRemoteError(error, op: "save")
        }
    }

    private func pushDelete(_ k: String, _ e: LocalEntry) async {
        guard canUseRemote, let uid = await authUserId() else { return }
        do {
            try await LayRunaSupabaseService.shared.client
                .from(Self.table)
                .delete()
                .eq("user_id", value: uid)
                .eq("kind", value: e.kind)
                .eq("layer_code", value: e.layerCode)
                .eq("target_lang", value: e.targetLang)
                .execute()
            // The tombstone has done its job.
            if let cur = entries[k], cur.deleted, cur.updatedAt == e.updatedAt {
                entries[k] = nil
                persistLocal()
            }
        } catch {
            handleRemoteError(error, op: "delete")
        }
    }

    private func markSynced(_ k: String, _ e: LocalEntry) {
        guard var cur = entries[k], cur.updatedAt == e.updatedAt, cur.dirty else { return }
        cur.dirty = false
        entries[k] = cur
        persistLocal()
    }

    private func handleRemoteError(_ error: Error, op: String) {
        let text = String(describing: error)
        let missing = text.contains("PGRST205") || text.contains("42P01") || text.contains("404")
            || text.localizedCaseInsensitiveContains("does not exist")
            || text.localizedCaseInsensitiveContains("could not find the table")
        if missing || text.contains("42501") || text.localizedCaseInsensitiveContains("permission denied") {
            remoteUnavailable = true
            if !loggedUnavailable {
                loggedUnavailable = true
                print("ℹ️ Resume: learning_sessions isn't available on the server yet — using the local copy (\(op)).")
            }
            return
        }
        print("⚠️ Resume: server \(op) failed — local copy kept: \(error.localizedDescription)")
    }

    private nonisolated static func entry(from r: Row) -> LocalEntry? {
        guard let state = r.state, let data = try? JSONEncoder().encode(state) else { return nil }
        let date = r.updated_at.flatMap(parse) ?? Date.distantPast
        return LocalEntry(kind: r.kind, layerCode: normalize(r.layer_code), targetLang: r.target_lang,
                          updatedAt: date, state: data, deleted: false, dirty: false)
    }

    private nonisolated static func format(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }

    private nonisolated static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        // Postgres can return microseconds ("2026-10-22T12:00:00.123456+00:00"): trim to ms.
        if let dot = s.firstIndex(of: ".") {
            let afterDot = s[s.index(after: dot)...]
            let digits = afterDot.prefix { $0.isNumber }
            let rest = afterDot.dropFirst(digits.count)
            let trimmed = String(s[..<dot]) + "." + String(digits.prefix(3)) + rest
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: trimmed)
        }
        return nil
    }
}
