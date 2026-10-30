// LayerDeckListView.swift
// LayRuna - Layer Method Deck Selection
// Premium deck browser with collapsible layer groups
// FIXED: White screen protection when entering decks
// UPDATED: Multilingual support with proper language_code filtering

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI
import Supabase

// MARK: - Layer Deck List View

/// Fixed UUID for the single "Custom Phrases" deck (local, not in Supabase).
private let customPhrasesDeckId = UUID(uuidString: "E1E1E1E1-E1E1-E1E1-E1E1-E1E1E1E1E1E1")!

struct LayerDeckListView: View {
    @State private var expandedGroupId: String? = "beginner"
    @State private var selectedLayer: Layer?
    @State private var showStudyView = false
    @State private var myDecks: [DeckDisplayModel] = []
    @State private var isLoadingMyDecks = false
    @State private var isLoadingLayer = false  // FIXED: Loading state for deck entry
    /// Lesson → Deck → Café: a layer whose deck is still locked opens its lesson first.
    @State private var lessonLayer: Layer?
    /// "Continue café" from a layer row.
    @State private var cafeLayer: Layer?
    @ObservedObject private var sessions = LearningSessionStore.shared
    
    // 🔥 NEW: Error handling states
    @State private var showErrorAlert = false
    @State private var errorMessage = ""
    
    // Get user's placement level to determine initial unlocks
    @AppStorage("placementLevelCode") private var placementLevelCode = "L0"
    
    var body: some View {
        ZStack {
            // Background
            AmbientBackgroundView(theme: .purple)
            
            ScrollView {
                VStack(spacing: LayRunaTheme.Spacing.lg) {
                    // Header
                    headerSection
                    
                    // Progress overview
                    progressOverview
                    
                    // My Decks section (AI-generated and custom)
                    if !myDecks.isEmpty || isLoadingMyDecks {
                        myDecksSection
                    }
                    
                    // Layer groups (curriculum)
                    curriculumHeader
                    
                    ForEach(LayerMethodCurriculum.groups) { group in
                        LayerGroupSection(
                            group: group,
                            isExpanded: expandedGroupId == group.id,
                            placementLevelCode: placementLevelCode,
                            onToggle: {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                    expandedGroupId = expandedGroupId == group.id ? nil : group.id
                                }
                            },
                            summaries: sessions.summaries,
                            onSelectLayer: { layer in
                                selectLayer(layer)
                            },
                            onContinueLesson: { layer in
                                lessonLayer = layer
                            },
                            onContinueCafe: { layer in
                                cafeLayer = layer
                            }
                        )
                    }
                    
                    // Bottom spacing for tab bar
                    Spacer()
                        .frame(height: 100)
                }
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                .padding(.top, LayRunaTheme.Spacing.lg)
            }
            
            // FIXED: Loading overlay when entering deck
            if isLoadingLayer {
                LayRunaTheme.Purple.background.opacity(0.92)
                    .ignoresSafeArea()
                
                VStack(spacing: LayRunaTheme.Spacing.md) {
                    ProgressView()
                        .scaleEffect(1.5)
                        .tint(LayRunaTheme.Purple.textPrimary)
                    
                    Text("common.loading_deck".localized)
                        .font(LayRunaTheme.Typography.body(14))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                }
            }
        }
        .onAppear {
            loadMyDecks()
            // Open lessons / café scenes ("Continue"): one query per appearance.
            Task { await sessions.refreshSummaries() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openCurriculumLayerInDecks)) { note in
            guard let raw = note.userInfo?["layerCode"] as? String else { return }
            let code = raw.lowercased()
            guard LayerMethodCurriculum.allLayerCodes.contains(where: { $0.lowercased() == code }) else {
                print("⚠️ openCurriculumLayerInDecks: unknown layer code \(raw)")
                return
            }
            let canonical = LayerMethodCurriculum.allLayerCodes.first(where: { $0.lowercased() == code }) ?? code
            let layer = LayerMethodCurriculum.layer(for: canonical)
            if let group = LayerMethodCurriculum.group(for: canonical) {
                expandedGroupId = group.id
            }
            selectLayer(layer)
        }
        .onReceive(NotificationCenter.default.publisher(for: .decksDidChange)) { _ in
            // Refresh My Decks when a new deck is created
            print("📚 Decks changed notification received - refreshing My Decks")
            loadMyDecks()
        }
        .fullScreenCover(isPresented: $showStudyView) {
            // FIXED: Only show if we have a valid layer
            if let layer = selectedLayer {
                LayerStudyView(
                    layer: layer,
                    onDismiss: {
                        showStudyView = false
                        selectedLayer = nil
                    },
                    onStartNextLayer: { next in
                        showStudyView = false
                        selectedLayer = nil
                        selectLayer(next)
                    }
                )
            } else {
                // Fallback - this shouldn't happen but just in case
                VStack {
                    Text("decks.error_loading".localized)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    
                    Button("button.go_back".localized) {
                        showStudyView = false
                    }
                    .padding()
                    .background(LayRunaTheme.Purple.primary)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(LayRunaTheme.Purple.background.ignoresSafeArea())
            }
        }
        .fullScreenCover(item: $lessonLayer) { layer in
            ClassroomLessonSheet(
                layer: layer,
                onContinue: { lessonLayer = nil },
                onPracticeVocabulary: {
                    lessonLayer = nil
                    // Lesson done → the deck is open now.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        selectLayer(layer)
                    }
                }
            )
        }
        .fullScreenCover(item: $cafeLayer) { layer in
            NavigationStack {
                LayRunaCafeView(layer: layer, onClose: { cafeLayer = nil })
            }
        }
        // 🔥 NEW: Error alert when deck loading fails
        .alert("deck.error_loading_title".localized, isPresented: $showErrorAlert) {
            Button("alerts.ok".localized, role: .cancel) {
                showErrorAlert = false
            }
        } message: {
            Text(errorMessage)
        }
    }
    
    // MARK: - FIXED: Safe layer selection
    
    private func selectLayer(_ layer: Layer) {
        // Lock order Lesson → Deck → Café: the deck opens after the layer's lesson
        // (grandfathered when already started or covered by placement).
        if LayerUnlockHelper.isLayerUnlocked(layer, placementLevelCode: placementLevelCode),
           !LayerUnlockHelper.isDeckOpen(layer, placementLevelCode: placementLevelCode) {
            lessonLayer = layer
            return
        }
        isLoadingLayer = true
        print("🎯 User tapped layer: \(layer.code) - \(layer.name)")
        
        Task {
            do {
                // Fetch cards from Supabase for this layer
                let cards = try await fetchCardsForLayer(layerCode: layer.code)
                
                guard !cards.isEmpty else {
                    let baseLanguage = UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "en-US"
                    let targetLanguage = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
                    
                    print("❌ No cards found in Supabase for layer \(layer.code)")
                    print("   Base: \(baseLanguage), Target: \(targetLanguage)")
                    print("   This deck might not exist for this language pair yet.")
                    
                    await MainActor.run {
                        isLoadingLayer = false
                        errorMessage = "deck.no_cards_for_layer".localized(with: ["code": layer.code.uppercased(), "base": baseLanguage, "target": targetLanguage])
                        showErrorAlert = true
                    }
                    return
                }
                
                print("✅ Successfully loaded \(cards.count) cards for layer \(layer.code)")
                
                // Convert to LayerFlashcards
                let layerCards = cards.map { card in
                    LayerFlashcard(
                        id: card.id,
                        baseText: card.front,
                        targetText: card.back
                    )
                }
                
                // Create layer with fetched cards
                var layerWithCards = layer
                layerWithCards.flashcards = layerCards
                
                await MainActor.run {
                    self.selectedLayer = layerWithCards
                    self.isLoadingLayer = false
                    self.showStudyView = true
                    print("🎓 Opening study view for layer \(layer.code)")
                }
            } catch {
                print("❌ Failed to fetch cards for layer \(layer.code): \(error)")
                print("   Error type: \(type(of: error))")
                print("   Error details: \(error.localizedDescription)")
                
                await MainActor.run {
                    isLoadingLayer = false
                    
                    // Provide specific error message based on error type
                    let baseLang = UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "en-US"
                    let targetLang = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
                    if error as? DecodingError != nil {
                        errorMessage = "deck.failed_load_data".localized
                    } else if error.localizedDescription.contains("404") ||
                              error.localizedDescription.contains("not found") ||
                              error.localizedDescription.contains("No rows") {
                        errorMessage = "deck.not_found".localized(with: ["base": baseLang, "target": targetLang, "code": layer.code.uppercased()])
                    } else {
                        errorMessage = "deck.failed_load".localized(with: ["error": error.localizedDescription])
                    }
                    
                    showErrorAlert = true
                }
            }
        }
    }
    
    /// Fetch cards from Supabase for a curriculum layer (via DeckRepository).
    private func fetchCardsForLayer(layerCode: String) async throws -> [CardData] {
        let fullTargetCode = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
        let targetLanguageCode = String(fullTargetCode.prefix(2))
        let fullBaseCode = UserDefaults.standard.string(forKey: "baseLanguageCode") ?? "en-US"
        let baseLanguageCode = String(fullBaseCode.prefix(2))
        print("🌍 Fetching deck for: Layer \(layerCode), Target: \(targetLanguageCode), Base: \(baseLanguageCode)")
        return try await DeckRepository.shared.fetchCardsForLayer(
            layerCode: layerCode,
            targetLanguageCode: targetLanguageCode,
            baseLanguageCode: baseLanguageCode
        )
    }
    
    // MARK: - Load My Decks from Supabase
    
    private func loadMyDecks() {
        isLoadingMyDecks = true
        
        Task {
            do {
                // Query directly for user's AI decks (owner_id = user AND layer_code IS NULL)
                let userId = UserSession.shared.userIdForServices.uuidString
                
                struct UserDeckRow: Decodable {
                    let id: UUID
                    let title: String
                    let layerCode: String?
                    
                    enum CodingKeys: String, CodingKey {
                        case id
                        case title
                        case layerCode = "layer_code"
                    }
                }
                
                // Query decks owned by this user
                let response: [UserDeckRow] = try await LayRunaSupabaseService.shared.client
                    .from("decks")
                    .select("id, title, layer_code")
                    .eq("owner_id", value: userId)
                    .order("created_at", ascending: false)
                    .execute()
                    .value
                
                // Filter to only AI decks (no layer_code)
                let aiDecks = response.filter { $0.layerCode == nil }
                
                print("📚 Fetched \(response.count) user decks, \(aiDecks.count) are AI-generated")
                for deck in aiDecks {
                    print("   → \(deck.title)")
                }
                
                // Translate deck titles to user's base language
                let titles = aiDecks.map { $0.title }
                
                // Get base language on main actor
                let baseLanguage = await MainActor.run {
                    LocalizationService.shared.currentLanguage
                }
                
                let translations = await DeckTitleTranslationService.shared.translateBatch(titles, to: baseLanguage)
                
                await MainActor.run {
                    let customPhrasesDeck = DeckDisplayModel(
                        id: customPhrasesDeckId,
                        title: "decks.custom_phrases".localized,
                        level: "Custom",
                        category: "Custom",
                        totalCards: CustomPhraseStore.shared.items.count,
                        masteredCards: 0,
                        isAIGenerated: false,
                        backgroundImage: nil
                    )
                    let aiDeckModels = aiDecks.map { deck in
                        let userTitle = UserDefaults.standard.string(forKey: "deck_title_\(deck.id.uuidString)")
                        let displayTitle = userTitle ?? (translations[deck.title] ?? deck.title)
                        return DeckDisplayModel(
                            id: deck.id,
                            title: displayTitle,
                            level: determineLevelFromTitle(deck.title),
                            category: determineCategoryFromTitle(deck.title),
                            totalCards: 0,
                            masteredCards: 0,
                            isAIGenerated: true,
                            backgroundImage: nil
                        )
                    }
                    self.myDecks = [customPhrasesDeck] + aiDeckModels
                    isLoadingMyDecks = false
                }
            } catch {
                print("❌ Failed to load my decks: \(error)")
                await MainActor.run {
                    isLoadingMyDecks = false
                }
            }
        }
    }
    
    /// Check if a deck is part of the Layers Method curriculum (not user-created)
    private func isCurriculumDeck(_ deck: Deck) -> Bool {
        let title = deck.title.lowercased()
        
        // Pattern 1: Matches "layer 3a", "layer 10b", etc.
        let layerPattern = #"^layer\s*\d+[a-z]"#
        if title.range(of: layerPattern, options: .regularExpression) != nil {
            return true
        }
        
        // Pattern 2: Check against all known layer codes
        for code in LayerMethodCurriculum.allLayerCodes {
            let layerName = LayerMethodCurriculum.localizedLayerName(for: code).lowercased()
            if title.hasPrefix("\(code):") || title.hasPrefix("\(code) ") ||
               title.hasPrefix("layer \(code)") || title.lowercased() == layerName {
                return true
            }
        }
        
        return false
    }
    
    // MARK: - Open Custom Phrases Deck (single local deck, same study UI as AI deck)
    
    private func openCustomPhrasesDeck() {
        let cards = CustomPhraseStore.shared.asLayerFlashcards()
        guard !cards.isEmpty else {
            errorMessage = "decks.custom_phrases_empty".localized
            showErrorAlert = true
            return
        }
        let layer = Layer(
            code: "custom",
            name: "decks.custom_phrases".localized,
            description: "study_hub.custom_phrases_subtitle".localized,
            cards: cards,
            sortOrder: 9999
        )
        selectedLayer = layer
        showStudyView = true
    }
    
    // MARK: - Open AI Deck as Layer
    
    private func openAIDeck(_ deck: DeckDisplayModel) {
        isLoadingLayer = true
        
        Task {
            do {
                // Try to fetch cards from Supabase for this deck
                let cards = try await fetchCardsForDeck(deckId: deck.id)
                
                guard !cards.isEmpty else {
                    print("No cards found for deck")
                    await MainActor.run { isLoadingLayer = false }
                    return
                }
                
                // Dedupe by card id so we never show duplicate cards (e.g. if DB had duplicate inserts)
                var seenIds = Set<UUID>()
                var uniqueById = cards.filter { seenIds.insert($0.id).inserted }
                // Also dedupe by content (front, back) so the same phrase never appears twice
                var seenContent = Set<String>()
                let uniqueCards = uniqueById.filter { card in
                    let key = "\(card.front)|\(card.back)"
                    return seenContent.insert(key).inserted
                }
                if uniqueById.count != uniqueCards.count {
                    print("📋 AI deck: removed \(uniqueById.count - uniqueCards.count) duplicate card(s) by content")
                }
                
                // Convert to LayerFlashcards — pass card.id so progress and drills stay stable
                let layerCards = uniqueCards.map { card in
                    LayerFlashcard(
                        id: card.id,
                        baseText: card.front,
                        targetText: card.back,
                        sortOrder: 0
                    )
                }
                
                // Create a Layer from the deck
                let layer = Layer(
                    code: "ai-\(deck.id.uuidString.prefix(8))",
                    name: deck.title,
                    description: "deck.ai_generated".localized,
                    cards: layerCards,
                    sortOrder: 999
                )
                
                print("📋 AI deck '\(deck.title)': \(uniqueCards.count) unique cards (from \(cards.count) fetched)")
                await MainActor.run {
                    selectedLayer = layer
                    isLoadingLayer = false
                    showStudyView = true
                }
            } catch {
                print("Failed to load deck cards: \(error)")
                await MainActor.run { isLoadingLayer = false }
            }
        }
    }
    
    private func fetchCardsForDeck(deckId: UUID) async throws -> [CardData] {
        try await DeckRepository.shared.fetchCards(deckId: deckId)
    }
    
    private func determineLevelFromTitle(_ title: String) -> String {
        let lower = title.lowercased()
        if lower.contains("advanced") || lower.contains("c1") || lower.contains("c2") {
            return "Advanced"
        } else if lower.contains("intermediate") || lower.contains("b1") || lower.contains("b2") {
            return "Intermediate"
        } else {
            return "Beginner"
        }
    }
    
    private func determineCategoryFromTitle(_ title: String) -> String {
        let lower = title.lowercased()
        if lower.contains("business") || lower.contains("work") {
            return "Business"
        } else if lower.contains("travel") {
            return "Travel"
        } else if lower.contains("food") || lower.contains("restaurant") {
            return "Food"
        } else {
            return "Custom"
        }
    }
    
    // MARK: - Header
    
    private var headerSection: some View {
        // Read directly from UserDefaults to get latest value
        let targetLang = UserDefaults.standard.string(forKey: "targetLanguageName") ?? "Spanish"
        return VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text("curriculum.title".localized.replacingOccurrences(of: "{language}", with: targetLang))
                .font(LayRunaTheme.Typography.display(28))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text("curriculum.subtitle".localized.replacingOccurrences(of: "{language}", with: targetLang))
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    // MARK: - Progress Overview
    
    private var progressOverview: some View {
        HStack(spacing: LayRunaTheme.Spacing.md) {
            ProgressStatCard(
                icon: "checkmark.circle.fill",
                value: "\(completedLayersCount)",
                label: "decks.layers_done".localized,
                color: .green
            )
            
            ProgressStatCard(
                icon: "flame.fill",
                value: "\(currentStreak)",
                label: "decks.day_streak".localized,
                color: .orange
            )
            
            ProgressStatCard(
                icon: "star.fill",
                value: "\(totalXP)",
                label: "decks.total_xp".localized,
                color: .yellow
            )
        }
    }
    
    private var completedLayersCount: Int {
        var count = 0
        for layer in LayerMethodCurriculum.allLayersSorted {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            if progress >= 0.9 { count += 1 }
        }
        return count
    }
    
    private var currentStreak: Int {
        UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
    }
    
    private var totalXP: Int {
        UserDefaults.standard.integer(forKey: "LayRuna_total_xp")
    }
    
    // MARK: - My Decks Section
    
    private var myDecksSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundColor(LayRunaTheme.Purple.primaryLight)
                Text("decks.my_decks".localized)
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }
            
            if isLoadingMyDecks {
                HStack {
                    ProgressView()
                        .tint(LayRunaTheme.Purple.textPrimary)
                    Text("common.loading".localized)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
                .padding()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: LayRunaTheme.Spacing.md) {
                        ForEach(myDecks) { deck in
                            MyDeckCard(deck: deck) {
                                if deck.id == customPhrasesDeckId {
                                    openCustomPhrasesDeck()
                                } else {
                                    openAIDeck(deck)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Purple.surface)
        )
    }
    
    // MARK: - Curriculum Header
    
    private var curriculumHeader: some View {
        HStack {
            Image(systemName: "book.fill")
                .foregroundColor(LayRunaTheme.Purple.primary)
            Text("decks.layers_method".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Spacer()
            
            Text("\(completedLayersCount)/\(LayerMethodCurriculum.allLayersSorted.count)")
                .font(LayRunaTheme.Typography.mono(12))
                .foregroundColor(LayRunaTheme.Purple.primary)
        }
    }
}

// MARK: - Progress Stat Card

struct ProgressStatCard: View {
    let icon: String
    let value: String
    let label: String
    let color: Color
    
    var body: some View {
        VStack(spacing: LayRunaTheme.Spacing.sm) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.title(20))
                .foregroundColor(color)
            
            Text(value)
                .font(LayRunaTheme.Typography.headline(18))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text(label)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                .fill(LayRunaTheme.Purple.surface)
        )
    }
}

// MARK: - Layer Group Section

struct LayerGroupSection: View {
    let group: LayerGroup
    let isExpanded: Bool
    let placementLevelCode: String
    let onToggle: () -> Void
    var summaries: [String: LearningSessionSummary] = [:]
    let onSelectLayer: (Layer) -> Void
    var onContinueLesson: (Layer) -> Void = { _ in }
    var onContinueCafe: (Layer) -> Void = { _ in }
    
    var body: some View {
        VStack(spacing: 0) {
            // Group Header
            Button(action: onToggle) {
                HStack {
                    Image(systemName: group.icon)
                        .font(LayRunaTheme.Typography.title(24))
                        .foregroundColor(Color(hex: group.color))
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        
                        Text("decks.layers_count".localized(with: ["count": "\(group.layers.count)"]) + " • " + "decks.cards_count".localized(with: ["count": "\(group.totalCards)"]))
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                    
                    Spacer()
                    
                    // Progress ring OR checkmark if fully complete
                    if isGroupFullyComplete {
                        Image(systemName: "checkmark.circle.fill")
                            .font(LayRunaTheme.Typography.title(28))
                            .foregroundColor(LayRunaTheme.Purple.success)
                    } else {
                        LayerGroupProgressRing(progress: groupProgress, size: 36)
                    }
                    
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
                .padding(LayRunaTheme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .fill(LayRunaTheme.Purple.surface)
                )
            }
            .buttonStyle(.plain)
            
            // Expanded content
            if isExpanded {
                VStack(spacing: LayRunaTheme.Spacing.sm) {
                    ForEach(group.layers) { layer in
                        let unlocked = isLayerUnlocked(layer)
                        VStack(spacing: 6) {
                            LayerRowView(
                                layer: layer,
                                isUnlocked: unlocked,
                                progress: layerProgress(for: layer),
                                lockReason: lockReason(for: layer),
                                onSelect: { onSelectLayer(layer) }
                            )
                            if unlocked, let lesson = summaries[LearningSessionStore.summaryKey(.lesson, layer.code)] {
                                ResumeContinuePill(summary: lesson) { onContinueLesson(layer) }
                            }
                            if unlocked, LayerUnlockHelper.isCafeOpen(layerCode: layer.code),
                               let cafe = summaries[LearningSessionStore.summaryKey(.cafe, layer.code)] {
                                ResumeContinuePill(summary: cafe) { onContinueCafe(layer) }
                            }
                        }
                    }
                }
                .padding(.top, LayRunaTheme.Spacing.sm)
            }
        }
    }
    
    private var groupProgress: Double {
        let layers = group.layers
        guard !layers.isEmpty else { return 0 }
        
        var totalProgress: Double = 0
        for layer in layers {
            totalProgress += layerProgress(for: layer)
        }
        return totalProgress / Double(layers.count)
    }
    
    /// Check if ALL layers in this group are fully complete (study 90%+ AND café done)
    private var isGroupFullyComplete: Bool {
        let layers = group.layers
        guard !layers.isEmpty else { return false }
        
        for layer in layers {
            let progress = layerProgress(for: layer)
            let cafeComplete = CafeLockHelper.isCafeCompleted(for: layer.code)
            
            // If any layer is not fully complete, group is not complete
            if progress < 0.9 || !cafeComplete {
                return false
            }
        }
        return true
    }
    
    private func layerProgress(for layer: Layer) -> Double {
        UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
    }
    
    private func isLayerUnlocked(_ layer: Layer) -> Bool {
        LayerUnlockHelper.isLayerUnlocked(layer, placementLevelCode: placementLevelCode)
    }

    /// Why the layer (or its deck) is locked, for UI display. Lesson → Deck → Café.
    func lockReason(for layer: Layer) -> String? {
        if let reason = LayerUnlockHelper.lockReason(for: layer, placementLevelCode: placementLevelCode) {
            return reason
        }
        if !LayerUnlockHelper.isDeckOpen(layer, placementLevelCode: placementLevelCode) {
            return "layer.lock.lesson_this".localized
        }
        return nil
    }
    
    private func getPreviousLayer(for layer: Layer) -> Layer? {
        let allLayers = LayerMethodCurriculum.allLayersSorted
        guard let currentIndex = allLayers.firstIndex(where: { $0.code == layer.code }),
              currentIndex > 0 else { return nil }
        return allLayers[currentIndex - 1]
    }
}

// MARK: - Layer unlock helper (shared: Decks, Classroom, Café, completion screen)
//
// Lock order (CONTRACT "Lock order", same as the web app's rules.ts):
// - Within a layer: Lesson → Deck → Café.
//   · The deck opens once the layer's lesson is complete (grandfathered when the deck was already
//     started, i.e. progress > 0, or when placement covers the layer).
//   · The Café opens once the deck reaches 90%.
// - The next layer unlocks when all three are done for the previous layer, unless placement unlocks it.
// - Safety net: a layer studied to 90%+ always stays unlocked.
enum LayerUnlockHelper {
    static func layerProgress(for layer: Layer) -> Double {
        layerProgress(code: layer.code)
    }

    static func layerProgress(code: String) -> Double {
        max(
            UserDefaults.standard.double(forKey: "layer_progress_\(code)"),
            UserDefaults.standard.double(forKey: "layer_progress_\(code.lowercased())")
        )
    }

    static func previousLayer(for layer: Layer) -> Layer? {
        let allLayers = LayerMethodCurriculum.allLayersSorted
        guard let currentIndex = allLayers.firstIndex(where: { $0.code == layer.code }),
              currentIndex > 0 else { return nil }
        return allLayers[currentIndex - 1]
    }

    /// Placement covers this layer (the learner tested out of it). Rules unchanged:
    /// layer-code placements (1a, 2a, 4a, 7a, 10a; CEFR a1…c1 mapped) unlock everything up to that layer;
    /// numeric placements (L0…L5) unlock layers whose leading number is ≤ the level.
    static func placementUnlocks(_ layer: Layer, placementLevelCode: String) -> Bool {
        var code = placementLevelCode.trimmingCharacters(in: .whitespaces).lowercased()
        let cefrToLayer: [String: String] = ["a1": "1a", "a2": "2a", "b1": "4a", "b2": "7a", "c1": "10a"]
        if let layerCode = cefrToLayer[code] { code = layerCode }
        let allLayers = LayerMethodCurriculum.allLayersSorted
        if ["1a", "2a", "4a", "7a", "10a"].contains(code),
           let placementIndex = allLayers.firstIndex(where: { $0.code == code }),
           let layerIndex = allLayers.firstIndex(where: { $0.code == layer.code }) {
            return layerIndex <= placementIndex
        }
        let placementNum = code.hasPrefix("l") ? String(code.dropFirst()) : code
        if let placementIdx = Int(placementNum.first?.description ?? "0") {
            let layerIdx = Int(layer.code.first?.description ?? "0") ?? 0
            return layerIdx <= placementIdx
        }
        return false
    }

    /// The layer itself is reachable (next-layer rule).
    static func isLayerUnlocked(_ layer: Layer, placementLevelCode: String = "L0") -> Bool {
        if layer.code == "1a" { return true }
        // A layer the user has already studied to 90%+ stays unlocked forever — you can never be
        // locked out of content you've completed. This is the safety net for stale/lost placement
        // (e.g. user_progress.placement_level reset to "1a" after a reinstall): cloud progress is
        // restored into these keys on load, so completed layers self-heal regardless of placement.
        if layerProgress(code: layer.code) >= 0.9 { return true }
        if placementUnlocks(layer, placementLevelCode: placementLevelCode) { return true }
        guard let previousLayer = previousLayer(for: layer) else { return false }
        let prevProgress = layerProgress(for: previousLayer)
        let prevLessonComplete = LocalProgressStore.lessonCompleted(previousLayer.code)
        let prevCafeComplete = CafeLockHelper.isCafeCompleted(for: previousLayer.code)
        return prevProgress >= 0.9 && prevLessonComplete && prevCafeComplete
    }

    /// Within an unlocked layer: the deck opens once its lesson is done (grandfathered when started or placed).
    static func isDeckOpen(_ layer: Layer, placementLevelCode: String = "L0") -> Bool {
        guard isLayerUnlocked(layer, placementLevelCode: placementLevelCode) else { return false }
        return LocalProgressStore.lessonCompleted(layer.code)
            || layerProgress(for: layer) > 0
            || placementUnlocks(layer, placementLevelCode: placementLevelCode)
    }

    /// Within a layer: the Café opens once the deck reaches 90%.
    static func isCafeOpen(layerCode: String) -> Bool {
        layerProgress(code: layerCode) >= 0.9
    }

    /// Localized reason the layer itself is locked (nil when unlocked). Order: lesson → deck → café.
    static func lockReason(for layer: Layer, placementLevelCode: String = "L0") -> String? {
        if isLayerUnlocked(layer, placementLevelCode: placementLevelCode) { return nil }
        guard let previousLayer = previousLayer(for: layer) else {
            return "decks.complete_previous_layer".localized
        }
        let code = previousLayer.code.uppercased()
        if !LocalProgressStore.lessonCompleted(previousLayer.code) {
            return "layer.lock.lesson_first".localized(with: ["layer": code])
        }
        if layerProgress(for: previousLayer) < 0.9 {
            return "layer.lock.study_first".localized(with: ["layer": code])
        }
        if !CafeLockHelper.isCafeCompleted(for: previousLayer.code) {
            return "layer.lock.cafe_first".localized(with: ["layer": code])
        }
        return "decks.complete_previous_layer".localized
    }
}

// MARK: - Layer Group Progress Ring

struct LayerGroupProgressRing: View {
    let progress: Double
    let size: CGFloat
    
    var body: some View {
        ZStack {
            Circle()
                .stroke(LayRunaTheme.Purple.textMuted.opacity(0.3), lineWidth: 3)
            
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    LayRunaTheme.Purple.primary,
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            
            Text("\(Int(progress * 100))%")
                .font(LayRunaTheme.Typography.mono(8))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Layer Row View

struct LayerRowView: View {
    let layer: Layer
    let isUnlocked: Bool
    let progress: Double
    let lockReason: String?  // NEW: Why is this layer locked?
    let onSelect: () -> Void
    
    private var isCompleted: Bool { progress >= 0.9 }
    private var cafeCompleted: Bool { CafeLockHelper.isCafeCompleted(for: layer.code) }
    /// Layer reachable but its deck opens after the lesson (Lesson → Deck → Café); tapping opens the lesson.
    private var needsLesson: Bool { isUnlocked && lockReason != nil }
    
    var body: some View {
        Button(action: {
            if isUnlocked {
                print("🎯 Layer \(layer.code) tapped - triggering selection")
                onSelect()
            } else {
                print("🔒 Layer \(layer.code) is LOCKED - reason: \(lockReason ?? "unknown")")
            }
        }) {
            HStack(spacing: LayRunaTheme.Spacing.md) {
                // Status icon
                statusIcon
                
                // Layer info
                VStack(alignment: .leading, spacing: 2) {
                    Text("decks.layer".localized(with: ["layer": layer.code.uppercased()]))
                        .font(LayRunaTheme.Typography.mono(10))
                        .foregroundColor(LayRunaTheme.Purple.primary)
                    
                    Text(layer.name)
                        .font(LayRunaTheme.Typography.headline(14))
                        .fontWeight(.semibold)
                        .foregroundColor(isUnlocked ? LayRunaTheme.Purple.textPrimary : LayRunaTheme.Purple.textMuted)
                    
                    // Show lock reason OR card count
                    if let reason = lockReason {
                        Text(reason)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(needsLesson ? LayRunaTheme.Purple.primary : LayRunaTheme.Purple.warning.opacity(0.8))
                    } else {
                        HStack(spacing: 4) {
                            Text("decks.cards_count".localized(with: ["count": "\(layer.cardCount)"]))
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(LayRunaTheme.Purple.textMuted)
                            
                            // Show café status if study is done but café isn't
                            if isCompleted && !cafeCompleted {
                                Text("decks.cafe_needed".localized)
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .foregroundColor(LayRunaTheme.Purple.warning)
                            }
                        }
                    }
                }
                
                Spacer()
                
                // Progress or lock
                if needsLesson {
                    Image(systemName: "graduationcap.fill")
                        .font(LayRunaTheme.Typography.title(20))
                        .foregroundColor(LayRunaTheme.Purple.primary)
                } else if isUnlocked {
                    if isCompleted && cafeCompleted {
                        // Fully done - study + café
                        Image(systemName: "checkmark.circle.fill")
                            .font(LayRunaTheme.Typography.title(24))
                            .foregroundColor(LayRunaTheme.Purple.success)
                    } else if isCompleted {
                        // Study done, café pending
                        Image(systemName: "cup.and.saucer.fill")
                            .font(LayRunaTheme.Typography.title(20))
                            .foregroundColor(LayRunaTheme.Purple.warning)
                    } else if progress > 0 {
                        LayerGroupProgressRing(progress: progress, size: 32)
                    } else {
                        Image(systemName: "play.circle.fill")
                            .font(LayRunaTheme.Typography.title(24))
                            .foregroundColor(LayRunaTheme.Purple.primary)
                    }
                } else {
                    Image(systemName: "lock.fill")
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                }
            }
            .padding(LayRunaTheme.Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(isUnlocked ? LayRunaTheme.Purple.surface : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .stroke(
                                isCompleted && cafeCompleted ? LayRunaTheme.Purple.success.opacity(0.4) :
                                isCompleted ? LayRunaTheme.Purple.warning.opacity(0.4) :
                                LayRunaTheme.Purple.textMuted.opacity(isUnlocked ? 0.25 : 0.12),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!isUnlocked)
    }
    
    @ViewBuilder
    private var statusIcon: some View {
        ZStack {
            Circle()
                .fill(
                    isCompleted && cafeCompleted ? LayRunaTheme.Purple.success.opacity(0.2) :
                    isCompleted ? LayRunaTheme.Purple.warning.opacity(0.2) :
                    isUnlocked ? LayRunaTheme.Purple.primary.opacity(0.2) :
                    LayRunaTheme.Purple.textMuted.opacity(0.2)
                )
                .frame(width: 40, height: 40)
            
            Text(layer.code.uppercased())
                .font(LayRunaTheme.Typography.mono(12))
                .fontWeight(.bold)
                .foregroundColor(
                    isCompleted && cafeCompleted ? LayRunaTheme.Purple.success :
                    isCompleted ? LayRunaTheme.Purple.warning :
                    isUnlocked ? LayRunaTheme.Purple.primary :
                    LayRunaTheme.Purple.textMuted
                )
        }
    }
}

// MARK: - My Deck Card

struct MyDeckCard: View {
    let deck: DeckDisplayModel
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
                // Icon
                ZStack {
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                        .fill(
                            LinearGradient(
                                colors: [LayRunaTheme.Purple.primary.opacity(0.3), LayRunaTheme.Purple.primaryLight.opacity(0.2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 50, height: 50)
                    
                    Image(systemName: deck.isAIGenerated ? "sparkles" : "rectangle.stack.fill")
                        .font(LayRunaTheme.Typography.title(20))
                        .foregroundColor(LayRunaTheme.Purple.primaryLight)
                }
                
                // Title
                Text(deck.title)
                    .font(LayRunaTheme.Typography.headline(14))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                
                // Stats
                HStack(spacing: 4) {
                    Text("decks.cards_count".localized(with: ["count": "\(deck.totalCards)"]))
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    
                    if deck.masteredCards > 0 {
                        Text("• \(Int(deck.progress * 100))%")
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.primary)
                    }
                }
                
                // Progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LayRunaTheme.Purple.textMuted.opacity(0.25))
                        
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LayRunaTheme.Purple.primary)
                            .frame(width: geo.size.width * deck.progress)
                    }
                }
                .frame(height: 3)
            }
            .frame(width: 140)
            .padding(LayRunaTheme.Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                    .fill(LayRunaTheme.Purple.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                            .stroke(LayRunaTheme.Purple.textMuted.opacity(0.25), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    LayerDeckListView()
}
