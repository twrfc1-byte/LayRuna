//
//  CustomPhraseStore.swift
//  LayRuna
//
//  Single "Custom Phrases" deck: all user-added phrases (AI-translated).
//  When signed in: stored in Supabase (per user) so each profile has its own phrases.
//  When signed out: stored locally (guest key only) so phrases don't mix between accounts.
//

import Combine
import Foundation
import SwiftUI
import Supabase

struct CustomPhraseItem: Identifiable, Codable, Equatable {
    let id: UUID
    let front: String   // base language (what user typed)
    let back: String   // target language (AI translation)
    let addedAt: Date

    init(id: UUID = UUID(), front: String, back: String, addedAt: Date = Date()) {
        self.id = id
        self.front = front
        self.back = back
        self.addedAt = addedAt
    }
}

// Supabase row format (added_at as string for reliable JSON decoding)
private struct CustomPhraseRow: Codable {
    let id: UUID
    let user_id: UUID
    let front: String
    let back: String
    let added_at: String?
}

@MainActor
final class CustomPhraseStore: ObservableObject {
    static let shared = CustomPhraseStore()

    private let supabase = LayRunaSupabaseService.shared.client
    private let tableName = "custom_phrases"

    /// Local-only key for guest (not signed in). Signed-in users use Supabase only.
    private let guestKey = "LayRuna_custom_phrase_cards_guest"

    @Published private(set) var items: [CustomPhraseItem] = []
    private var authCancellable: AnyCancellable?

    private init() {
        loadFromLocalGuest()
        Task { await refreshFromStorage() }
        authCancellable = LayRunaAuthService.shared.$authState
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    await self?.refreshFromStorage()
                }
            }
    }

    /// Call from sign-out so in-memory list is cleared and guest data loaded (no cross-account leak).
    func clearAndLoadGuest() {
        loadFromLocalGuest()
    }

    /// Load from Supabase for current authenticated user, or from local guest when not signed in.
    func refreshFromStorage() async {
        guard UserSession.shared.isAuthenticated else {
            loadFromLocalGuest()
            return
        }
        let userId = UserSession.shared.userIdForServices
        await loadFromSupabase(userId: userId)
    }

    /// Load phrases from Supabase for the given user (call from restoreUserProgress).
    func loadFromSupabase(userId: UUID) async {
        do {
            let rows: [CustomPhraseRow] = try await supabase
                .from(tableName)
                .select()
                .eq("user_id", value: userId.uuidString)
                .order("added_at", ascending: false)
                .execute()
                .value
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let fallbackFormatter = ISO8601DateFormatter()
            fallbackFormatter.formatOptions = [.withInternetDateTime]
            let loaded = rows.map { row in
                let addedAt: Date = {
                    guard let s = row.added_at else { return Date() }
                    return formatter.date(from: s) ?? fallbackFormatter.date(from: s) ?? Date()
                }()
                return CustomPhraseItem(id: row.id, front: row.front, back: row.back, addedAt: addedAt)
            }
            items = loaded
            print("📥 Custom phrases: loaded \(loaded.count) from Supabase for user \(userId.uuidString.prefix(8))...")
        } catch {
            print("⚠️ Custom phrases: failed to load from Supabase: \(error)")
            items = []
        }
    }

    private func loadFromLocalGuest() {
        guard let data = UserDefaults.standard.data(forKey: guestKey),
              let decoded = try? JSONDecoder().decode([CustomPhraseItem].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func saveLocalGuest() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: guestKey)
    }

    /// Add one phrase (front = base, back = target). Persists to Supabase when signed in, else local guest.
    func add(front: String, back: String) {
        let trimmedFront = front.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBack = back.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFront.isEmpty, !trimmedBack.isEmpty else { return }
        if items.contains(where: { $0.front == trimmedFront && $0.back == trimmedBack }) { return }

        if UserSession.shared.isAuthenticated {
            let id = UUID()
            let addedAt = Date()
            let item = CustomPhraseItem(id: id, front: trimmedFront, back: trimmedBack, addedAt: addedAt)
            items.insert(item, at: 0)
            Task {
                await addToSupabase(id: id, front: trimmedFront, back: trimmedBack, addedAt: addedAt, onFailure: { [weak self] in
                    Task { @MainActor in
                        self?.items.removeAll { $0.id == id }
                    }
                })
            }
            return
        }

        let item = CustomPhraseItem(front: trimmedFront, back: trimmedBack)
        items.insert(item, at: 0)
        saveLocalGuest()
    }

    private func addToSupabase(id: UUID, front: String, back: String, addedAt: Date, onFailure: @escaping () -> Void) async {
        let userId = UserSession.shared.userIdForServices
        do {
            try await supabase
                .from(tableName)
                .insert([
                    "id": id.uuidString,
                    "user_id": userId.uuidString,
                    "front": front,
                    "back": back,
                    "added_at": ISO8601DateFormatter().string(from: addedAt)
                ])
                .execute()
            print("📤 Custom phrase saved to Supabase")
        } catch {
            print("⚠️ Custom phrase save to Supabase failed: \(error)")
            onFailure()
        }
    }

    /// Remove a phrase by id. Deletes from Supabase when signed in, else local only.
    func remove(id: UUID) {
        guard let removed = items.first(where: { $0.id == id }) else { return }
        if UserSession.shared.isAuthenticated {
            items.removeAll { $0.id == id }
            Task {
                await removeFromSupabase(id: id, restoredItem: removed)
            }
            return
        }
        items.removeAll { $0.id == id }
        saveLocalGuest()
    }

    private func removeFromSupabase(id: UUID, restoredItem: CustomPhraseItem) async {
        do {
            try await supabase
                .from(tableName)
                .delete()
                .eq("id", value: id.uuidString)
                .execute()
        } catch {
            print("⚠️ Custom phrase delete from Supabase failed: \(error)")
            await MainActor.run {
                items.insert(restoredItem, at: 0)
            }
        }
    }

    /// All cards as LayerFlashcards for study (single deck).
    func asLayerFlashcards() -> [LayerFlashcard] {
        items.map { item in
            LayerFlashcard(
                id: item.id,
                baseText: item.front,
                targetText: item.back,
                sortOrder: 0
            )
        }
    }

    /// Whether there are any custom phrases to study.
    var hasPhrases: Bool { !items.isEmpty }
}
