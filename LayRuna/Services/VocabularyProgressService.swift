//
//  VocabularyProgressService.swift
//  LayRuna
//
//  Facade for vocabulary progress; delegates to VocabularyRepository (single Supabase client).
//

import Foundation
import Supabase

final class VocabularyProgressService {
    static let shared = VocabularyProgressService()
    private let repo = VocabularyRepository.shared

    private init() {}

    func markWordAsUsed(
        wordText: String,
        baseText: String,
        layerCode: String,
        userId: String,
        sessionId: String?
    ) async throws {
        let record = VocabularyProgressRecord(
            user_id: userId,
            word_text: wordText,
            base_text: baseText,
            layer_code: layerCode,
            was_used: true,
            times_practiced: 1,
            last_practiced: ISO8601DateFormatter().string(from: Date()),
            session_id: sessionId
        )
        try await repo.upsert(record)
        print("✅ Vocabulary progress saved (UPSERT): \(wordText)")
    }

    func markWordsAsUsed(
        words: [(wordText: String, baseText: String, layerCode: String)],
        userId: String,
        sessionId: String?
    ) async throws {
        guard !words.isEmpty else { return }
        print("💾 Batch saving \(words.count) vocabulary words...")
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let records: [VocabularyProgressRecord] = words.map { word in
            VocabularyProgressRecord(
                user_id: userId,
                word_text: word.wordText,
                base_text: word.baseText,
                layer_code: word.layerCode,
                was_used: true,
                times_practiced: 1,
                last_practiced: timestamp,
                session_id: sessionId
            )
        }
        do {
            try await repo.upsert(records)
            print("✅ Batch saved \(words.count) words successfully")
        } catch {
            print("⚠️ Batch upsert failed, trying individual inserts as fallback...")
            var successCount = 0
            for word in words {
                do {
                    try await markWordAsUsed(
                        wordText: word.wordText,
                        baseText: word.baseText,
                        layerCode: word.layerCode,
                        userId: userId,
                        sessionId: sessionId
                    )
                    successCount += 1
                } catch {
                    print("   ❌ Failed to save '\(word.wordText)': \(error)")
                }
            }
            print("   ✅ Saved \(successCount)/\(words.count) words via fallback")
        }
    }

    func loadUsedWords(for userId: String) async throws -> [String] {
        let words = try await repo.loadUsedWordTexts(userId: userId)
        print("✅ Loaded \(words.count) used vocabulary words from cloud")
        return words
    }

    func getWordStats(wordText: String, userId: String) async throws -> (timesPracticed: Int, lastPracticed: Date?)? {
        try await repo.getWordStats(wordText: wordText, userId: userId)
    }
}
