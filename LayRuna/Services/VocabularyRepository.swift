//
//  VocabularyRepository.swift
//  LayRuna
//
//  Data access for vocabulary_progress table. Uses LayRunaSupabaseService.shared.client.
//

import Foundation
import Supabase

struct VocabularyProgressRecord: Codable {
    let user_id: String
    let word_text: String
    let base_text: String
    let layer_code: String
    let was_used: Bool
    let times_practiced: Int?
    let last_practiced: String?
    let session_id: String?
}

final class VocabularyRepository {
    static let shared = VocabularyRepository()
    private let client = LayRunaSupabaseService.shared.client

    private init() {}

    func upsert(_ record: VocabularyProgressRecord) async throws {
        try await client
            .from("vocabulary_progress")
            .upsert(record, onConflict: "user_id,word_text")
            .execute()
    }

    func upsert(_ records: [VocabularyProgressRecord]) async throws {
        guard !records.isEmpty else { return }
        try await client
            .from("vocabulary_progress")
            .upsert(records, onConflict: "user_id,word_text")
            .execute()
    }

    func loadUsedWordTexts(userId: String) async throws -> [String] {
        struct Row: Codable { let word_text: String }
        let rows: [Row] = try await client
            .from("vocabulary_progress")
            .select("word_text")
            .eq("user_id", value: userId)
            .eq("was_used", value: true)
            .execute()
            .value
        return rows.map(\.word_text)
    }

    func getWordStats(wordText: String, userId: String) async throws -> (timesPracticed: Int, lastPracticed: Date?)? {
        struct Row: Codable {
            let times_practiced: Int?
            let last_practiced: String?
        }
        let rows: [Row] = try await client
            .from("vocabulary_progress")
            .select("times_practiced, last_practiced")
            .eq("user_id", value: userId)
            .eq("word_text", value: wordText)
            .limit(1)
            .execute()
            .value
        guard let r = rows.first else { return nil }
        let date = r.last_practiced.flatMap { ISO8601DateFormatter().date(from: $0) }
        return (timesPracticed: r.times_practiced ?? 0, lastPracticed: date)
    }
}
