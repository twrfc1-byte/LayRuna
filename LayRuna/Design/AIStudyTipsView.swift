//
//  AIStudyTipsView.swift
//  LayRuna
//
//  AI-powered personalized study tips based on:
//  - Current level/layer progress
//  - Tutor memory (learning style, interests, goals)
//  - Game performance
//  - Struggling words patterns
//

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI
import Combine

// MARK: - Study Tip Model

struct StudyTip: Identifiable, Codable {
    let id: UUID
    let category: TipCategory
    let title: String
    let content: String
    let actionSuggestion: String?
    let icon: String
    let color: String  // Store as string for Codable
    let isPersonalized: Bool
    let generatedAt: Date
    
    enum CodingKeys: String, CodingKey {
        case id, category, title, content, actionSuggestion, icon, color, isPersonalized, generatedAt
    }
    
    init(category: TipCategory, title: String, content: String, actionSuggestion: String? = nil, icon: String, color: Color, isPersonalized: Bool = false) {
        self.id = UUID()
        self.category = category
        self.title = title
        self.content = content
        self.actionSuggestion = actionSuggestion
        self.icon = icon
        self.color = color.description
        self.isPersonalized = isPersonalized
        self.generatedAt = Date()
    }
    
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        category = try c.decode(TipCategory.self, forKey: .category)
        title = try c.decode(String.self, forKey: .title)
        content = try c.decode(String.self, forKey: .content)
        actionSuggestion = try c.decodeIfPresent(String.self, forKey: .actionSuggestion)
        icon = try c.decode(String.self, forKey: .icon)
        color = try c.decode(String.self, forKey: .color)
        isPersonalized = try c.decode(Bool.self, forKey: .isPersonalized)
        generatedAt = try c.decode(Date.self, forKey: .generatedAt)
    }
    
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(category, forKey: .category)
        try c.encode(title, forKey: .title)
        try c.encode(content, forKey: .content)
        try c.encode(actionSuggestion, forKey: .actionSuggestion)
        try c.encode(icon, forKey: .icon)
        try c.encode(color, forKey: .color)
        try c.encode(isPersonalized, forKey: .isPersonalized)
        try c.encode(generatedAt, forKey: .generatedAt)
    }
    
    var displayColor: Color {
        switch color {
        case _ where color.contains("blue"): return .blue
        case _ where color.contains("green"): return .green
        case _ where color.contains("orange"): return .orange
        case _ where color.contains("purple"): return .purple
        case _ where color.contains("red"): return .red
        case _ where color.contains("yellow"): return .yellow
        case _ where color.contains("pink"): return .pink
        default: return .blue
        }
    }
}

enum TipCategory: String, Codable, CaseIterable {
    case technique
    case vocabulary
    case speaking
    case listening
    case motivation
    case personalized
    
    var displayName: String {
        switch self {
        case .technique: return "tips.category_technique".localized
        case .vocabulary: return "tips.category_vocabulary".localized
        case .speaking: return "tips.category_speaking".localized
        case .listening: return "tips.category_listening".localized
        case .motivation: return "tips.category_motivation".localized
        case .personalized: return "tips.category_personalized".localized
        }
    }
    
    var icon: String {
        switch self {
        case .technique: return "brain.head.profile"
        case .vocabulary: return "character.book.closed"
        case .speaking: return "mic.fill"
        case .listening: return "ear.fill"
        case .motivation: return "flame.fill"
        case .personalized: return "sparkles"
        }
    }
    
    var color: Color {
        switch self {
        case .technique: return .blue
        case .vocabulary: return .purple
        case .speaking: return .orange
        case .listening: return .green
        case .motivation: return .red
        case .personalized: return .yellow
        }
    }
}

// MARK: - Main View

struct AIStudyTipsView: View {
    @StateObject private var viewModel = AIStudyTipsViewModel()
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationView {
            ZStack {
                LayRunaTheme.Purple.backgroundDeep.ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 20) {
                        // Learning Profile Summary
                        if viewModel.hasLearningProfile {
                            learningProfileCard
                        }
                        
                        // Personalized Tips Section
                        if !viewModel.personalizedTips.isEmpty {
                            tipsSection(
                                title: "tips.personalized_for_you".localized,
                                icon: "sparkles",
                                tips: viewModel.personalizedTips,
                                color: .yellow
                            )
                        }
                        
                        // Loading indicator for AI tips
                        if viewModel.isGeneratingTips {
                            HStack(spacing: 12) {
                                ProgressView()
                                    .tint(LayRunaTheme.Purple.primary)
                                Text("tips.generating".localized)
                                    .font(.subheadline)
                                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                            }
                            .padding()
                            .background(Color.white.opacity(0.05))
                            .cornerRadius(12)
                        }
                        
                        // Category Filter
                        categoryFilter
                        
                        // General Tips by Category
                        ForEach(viewModel.filteredTips.keys.sorted(by: { $0.displayName < $1.displayName }), id: \.self) { category in
                            if let tips = viewModel.filteredTips[category], !tips.isEmpty {
                                tipsSection(
                                    title: category.displayName,
                                    icon: category.icon,
                                    tips: tips,
                                    color: category.color
                                )
                            }
                        }
                        
                        // Refresh Tips Button
                        Button {
                            viewModel.refreshTips()
                        } label: {
                            HStack {
                                Image(systemName: "arrow.clockwise")
                                Text("tips.generate_new".localized)
                            }
                            .font(.headline)
                            .foregroundColor(LayRunaTheme.Purple.primary)
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(LayRunaTheme.Purple.primary.opacity(0.1))
                            .cornerRadius(12)
                        }
                        .disabled(viewModel.isGeneratingTips)
                        .padding(.horizontal)
                        
                        Spacer().frame(height: 50)
                    }
                    .padding(.top)
                }
            }
            .navigationTitle("tips.study_tips".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("common.done".localized) { dismiss() }
                        .foregroundColor(LayRunaTheme.Purple.primary)
                }
            }
            .onAppear {
                viewModel.loadTips()
            }
        }
    }
    
    // MARK: - Learning Profile Card
    
    private var learningProfileCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "person.crop.circle.fill")
                    .foregroundColor(LayRunaTheme.Purple.primary)
                Text("tips.learning_profile".localized)
                    .font(.headline)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                Spacer()
            }
            
            VStack(alignment: .leading, spacing: 8) {
                if let level = viewModel.currentLevel {
                    profileRow(icon: "chart.bar.fill", label: "tips.current_level".localized, value: "Layer \(level)")
                }
                
                if viewModel.masteredWords > 0 {
                    profileRow(icon: "star.fill", label: "tips.words_mastered".localized, value: "\(viewModel.masteredWords)")
                }
                
                if viewModel.strugglingCount > 0 {
                    profileRow(icon: "exclamationmark.triangle.fill", label: "tips.needs_review".localized, value: "\(viewModel.strugglingCount) words")
                }
                
                if let streak = viewModel.studyStreak, streak > 0 {
                    profileRow(icon: "flame.fill", label: "tips.study_streak".localized, value: "\(streak) days")
                }
                
                if !viewModel.learningGoals.isEmpty {
                    profileRow(icon: "target", label: "tips.goals".localized, value: viewModel.learningGoals.joined(separator: ", "))
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(LayRunaTheme.Purple.primary.opacity(0.3), lineWidth: 1)
                )
        )
        .padding(.horizontal)
    }
    
    private func profileRow(icon: String, label: String, value: String) -> some View {
        HStack {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .frame(width: 20)
            
            Text(label)
                .font(.caption)
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
            
            Spacer()
            
            Text(value)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
        }
    }
    
    // MARK: - Category Filter
    
    private var categoryFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                TipFilterChip(title: "tips.all".localized, isSelected: viewModel.selectedCategory == nil) {
                    viewModel.selectedCategory = nil
                }
                
                ForEach(TipCategory.allCases.filter { $0 != .personalized }, id: \.self) { category in
                    TipFilterChip(
                        title: category.displayName,
                        isSelected: viewModel.selectedCategory == category,
                        color: category.color
                    ) {
                        viewModel.selectedCategory = category
                    }
                }
            }
            .padding(.horizontal)
        }
    }
    
    // MARK: - Tips Section
    
    private func tipsSection(title: String, icon: String, tips: [StudyTip], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                Text(title)
                    .font(.headline)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }
            .padding(.horizontal)
            
            VStack(spacing: 10) {
                ForEach(tips) { tip in
                    TipCardView(tip: tip)
                }
            }
            .padding(.horizontal)
        }
    }
}

// MARK: - Tip Filter Chip

struct TipFilterChip: View {
    let title: String
    let isSelected: Bool
    var color: Color = .white
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(isSelected ? .white : LayRunaTheme.Purple.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(isSelected ? color.opacity(0.3) : Color.white.opacity(0.05))
                )
                .overlay(
                    Capsule()
                        .stroke(isSelected ? color : Color.clear, lineWidth: 1)
                )
        }
    }
}

// MARK: - Tip Card View

struct TipCardView: View {
    let tip: StudyTip
    @State private var isExpanded = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                ZStack {
                    Circle()
                        .fill(tip.displayColor.opacity(0.2))
                        .frame(width: 36, height: 36)
                    
                    Image(systemName: tip.icon)
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(tip.displayColor)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(tip.title)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        
                        if tip.isPersonalized {
                            Image(systemName: "sparkles")
                                .font(.caption)
                                .foregroundColor(.yellow)
                        }
                    }
                    
                    Text(tip.content)
                        .font(.caption)
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                        .lineLimit(isExpanded ? nil : 2)
                }
                
                Spacer()
                
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
            }
            
            if isExpanded, let action = tip.actionSuggestion {
                HStack {
                    Image(systemName: "lightbulb.fill")
                        .font(.caption)
                        .foregroundColor(.yellow)
                    
                    Text("tips.try_this".localized.replacingOccurrences(of: "{action}", with: action))
                        .font(.caption)
                        .foregroundColor(.yellow.opacity(0.9))
                }
                .padding(.leading, 46)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.05))
        )
    }
}

// MARK: - View Model

@MainActor
class AIStudyTipsViewModel: ObservableObject {
    @Published var personalizedTips: [StudyTip] = []
    @Published var generalTips: [StudyTip] = []
    @Published var selectedCategory: TipCategory?
    @Published var isGeneratingTips = false
    
    // Learning profile data
    @Published var currentLevel: Int?
    @Published var masteredWords: Int = 0
    @Published var strugglingCount: Int = 0
    @Published var studyStreak: Int?
    @Published var learningGoals: [String] = []
    
    private let tutorMemory = TutorMemoryService.shared
    
    var hasLearningProfile: Bool {
        currentLevel != nil || masteredWords > 0 || !learningGoals.isEmpty
    }
    
    var filteredTips: [TipCategory: [StudyTip]] {
        var result: [TipCategory: [StudyTip]] = [:]
        
        let tipsToFilter = selectedCategory == nil ? generalTips : generalTips.filter { $0.category == selectedCategory }
        
        for tip in tipsToFilter {
            if result[tip.category] == nil {
                result[tip.category] = []
            }
            result[tip.category]?.append(tip)
        }
        
        return result
    }
    
    // MARK: - Load Tips
    
    func loadTips() {
        loadLearningProfile()
        loadGeneralTips()
        generatePersonalizedTips()
    }
    
    func refreshTips() {
        personalizedTips = []
        generatePersonalizedTips()
    }
    
    // MARK: - Load Learning Profile
    
    private func loadLearningProfile() {
        // Get current level from layer progress
        for level in (1...13).reversed() {
            let layerCodes = ["\(level)a", "\(level)b", "\(level)c"]
            for code in layerCodes {
                let progress = UserDefaults.standard.double(forKey: "layer_progress_\(code)")
                if progress > 0 {
                    currentLevel = level
                    break
                }
            }
            if currentLevel != nil { break }
        }
        
        // Calculate mastered words
        var mastered = 0
        for layer in LayerMethodCurriculum.allLayersSorted {
            let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
            if progress >= 0.9 {
                mastered += layer.cardCount
            }
        }
        masteredWords = mastered
        
        // Count struggling words
        var struggling = 0
        for layer in LayerMethodCurriculum.allLayersSorted {
            if let savedStruggling = UserDefaults.standard.array(forKey: "layer_struggling_\(layer.code)") as? [String] {
                struggling += savedStruggling.count
            }
        }
        strugglingCount = struggling
        
        // Get streak
        studyStreak = UserDefaults.standard.integer(forKey: "LayRuna_streak_days")
        
        // Get learning goals from tutor memory
        learningGoals = tutorMemory.memory.learningGoals
    }
    
    // MARK: - General Tips
    
    private func loadGeneralTips() {
        generalTips = [
            // Technique tips
            StudyTip(
                category: .technique,
                title: "tips.best_time_to_study".localized,
                content: "tips.morning_sessions".localized,
                actionSuggestion: "tips.morning_sessions_action".localized,
                icon: "clock.fill",
                color: .blue
            ),
            StudyTip(
                category: .technique,
                title: "tips.spaced_repetition".localized,
                content: "tips.spaced_repetition".localized,
                actionSuggestion: "tips.spaced_repetition_action".localized,
                icon: "repeat",
                color: .blue
            ),
            StudyTip(
                category: .technique,
                title: "tips.active_recall".localized,
                content: "tips.active_recall_content".localized,
                actionSuggestion: "tips.active_recall_action".localized,
                icon: "brain.head.profile",
                color: .blue
            ),
            
            // Speaking tips
            StudyTip(
                category: .speaking,
                title: "tips.speak_out_loud".localized,
                content: "tips.speak_out_loud_content".localized,
                actionSuggestion: "tips.speak_out_loud_action".localized,
                icon: "mic.fill",
                color: .orange
            ),
            StudyTip(
                category: .speaking,
                title: "tips.record_yourself".localized,
                content: "tips.record_yourself_content".localized,
                actionSuggestion: "tips.record_yourself_action".localized,
                icon: "waveform",
                color: .orange
            ),
            StudyTip(
                category: .speaking,
                title: "tips.shadowing_technique".localized,
                content: "tips.shadowing_technique_content".localized,
                actionSuggestion: "tips.shadowing_technique_action".localized,
                icon: "person.wave.2.fill",
                color: .orange
            ),
            
            // Vocabulary tips
            StudyTip(
                category: .vocabulary,
                title: "tips.context_is_king".localized,
                content: "tips.context_is_king_content".localized,
                actionSuggestion: "tips.context_is_king_action".localized,
                icon: "text.book.closed",
                color: .purple
            ),
            StudyTip(
                category: .vocabulary,
                title: "tips.word_families".localized,
                content: "tips.word_families_content".localized,
                actionSuggestion: "tips.word_families_action".localized,
                icon: "rectangle.3.group",
                color: .purple
            ),
            StudyTip(
                category: .vocabulary,
                title: "tips.the_8020_rule".localized,
                content: "tips.the_8020_rule_content".localized,
                actionSuggestion: "tips.the_8020_rule_action".localized,
                icon: "chart.pie.fill",
                color: .purple
            ),
            
            // Listening tips
            StudyTip(
                category: .listening,
                title: "tips.listen_multiple_times".localized,
                content: "tips.listen_multiple_times_content".localized,
                actionSuggestion: "tips.listen_multiple_times_action".localized,
                icon: "ear.fill",
                color: .green
            ),
            StudyTip(
                category: .listening,
                title: "tips.vary_your_speed".localized,
                content: "tips.vary_your_speed_content".localized,
                actionSuggestion: "tips.vary_your_speed_action".localized,
                icon: "speedometer",
                color: .green
            ),
            
            // Motivation tips
            StudyTip(
                category: .motivation,
                title: "tips.streak_power".localized,
                content: "tips.streak_power_content".localized,
                actionSuggestion: "tips.streak_power_action".localized,
                icon: "flame.fill",
                color: .red
            ),
            StudyTip(
                category: .motivation,
                title: "tips.celebrate_progress".localized,
                content: "tips.celebrate_progress_content".localized,
                actionSuggestion: "tips.celebrate_progress_action".localized,
                icon: "trophy.fill",
                color: .red
            ),
            StudyTip(
                category: .motivation,
                title: "tips.embrace_mistakes".localized,
                content: "tips.embrace_mistakes_content".localized,
                actionSuggestion: "tips.embrace_mistakes_action".localized,
                icon: "arrow.uturn.up",
                color: .red
            )
        ]
    }
    
    // MARK: - Generate Personalized Tips with AI
    
    private func generatePersonalizedTips() {
        isGeneratingTips = true
        
        Task {
            // Build context from tutor memory and learning data
            let context = buildLearningContext()
            
            // Generate AI tips
            let aiTips = await generateAITips(context: context)
            
            await MainActor.run {
                self.personalizedTips = aiTips
                self.isGeneratingTips = false
            }
        }
    }
    
    private func buildLearningContext() -> String {
        var context: [String] = []
        
        // Level info
        if let level = currentLevel {
            context.append("Current level: \(level)")
        } else {
            context.append("Current level: Beginner (just starting)")
        }
        
        // Progress
        context.append("Words mastered: \(masteredWords)")
        if strugglingCount > 0 {
            context.append("Words needing review: \(strugglingCount)")
        }
        
        // Streak
        if let streak = studyStreak {
            if streak == 0 {
                context.append("Study streak: No active streak (encourage to start one)")
            } else if streak < 7 {
                context.append("Study streak: \(streak) days (building momentum)")
            } else {
                context.append("Study streak: \(streak) days (great consistency!)")
            }
        }
        
        // Tutor memory
        let memory = tutorMemory.memory
        
        if let name = memory.studentName {
            context.append("Student name: \(name)")
        }
        
        if !memory.interests.isEmpty {
            context.append("Interests: \(memory.interests.joined(separator: ", "))")
        }
        
        if let occupation = memory.occupation {
            context.append("Occupation: \(occupation)")
        }
        
        if !memory.learningGoals.isEmpty {
            context.append("Learning goals: \(memory.learningGoals.joined(separator: ", "))")
        }
        
        if !memory.weakAreas.isEmpty {
            context.append("Weak areas: \(memory.weakAreas.joined(separator: ", "))")
        }
        
        if !memory.strongAreas.isEmpty {
            context.append("Strong areas: \(memory.strongAreas.joined(separator: ", "))")
        }
        
        if !memory.preferredTopics.isEmpty {
            context.append("Preferred conversation topics: \(memory.preferredTopics.joined(separator: ", "))")
        }
        
        if let lastSession = memory.lastSessionSummary {
            context.append("Last session: \(lastSession)")
        }
        
        // Game performance
        let gameManager = GameProgressManager.shared
        context.append("Total game XP: \(gameManager.totalXP)")
        context.append("Total stars earned: \(gameManager.totalStars)")
        
        return context.joined(separator: "\n")
    }
    
    private func generateAITips(context: String) async -> [StudyTip] {
        // Try to use OpenAI for personalized tips
        guard let apiKey = Optional(LayRunaConfig.openAIKey),
              !apiKey.isEmpty else {
            print("⚠️ No OpenAI API key - using rule-based tips")
            return generateRuleBasedTips()
        }
        
        // ✅ Get user's base language for generating tips in their native language
        let baseLanguageName = await MainActor.run {
            LocalizationService.shared.currentLanguageName
        }
        
        let prompt = """
        You are a language learning coach. Based on the following learner profile, generate 3-4 highly personalized study tips in \(baseLanguageName).
        
        IMPORTANT: Generate all tips in \(baseLanguageName), not English. The user speaks \(baseLanguageName).
        
        LEARNER PROFILE:
        \(context)
        
        Generate tips that are:
        1. Specific to their level and progress
        2. Related to their interests and goals if known
        3. Actionable with concrete suggestions
        4. Encouraging but honest
        5. Written in \(baseLanguageName)
        
        Respond in JSON format only:
        [
            {
                "title": "Short catchy title in \(baseLanguageName)",
                "content": "2-3 sentence tip content in \(baseLanguageName)",
                "action": "Specific action they can take in \(baseLanguageName)",
                "icon": "SF Symbol name (like star.fill, book.fill, mic.fill)",
                "color": "blue, green, orange, purple, red, or yellow"
            }
        ]
        """
        
        do {
            let url = URL(string: "https://api.openai.com/v1/chat/completions")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 30
            
            let body: [String: Any] = [
                "model": "gpt-4o-mini",
                "messages": [
                    ["role": "system", "content": "You are a helpful language learning coach. Always respond with valid JSON only. Generate tips in the user's native language as specified."],
                    ["role": "user", "content": prompt]
                ],
                "max_tokens": 800,
                "temperature": 0.7
            ]
            
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                print("⚠️ OpenAI request failed")
                return generateRuleBasedTips()
            }
            
            // Parse response
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let choices = json["choices"] as? [[String: Any]],
               let firstChoice = choices.first,
               let message = firstChoice["message"] as? [String: Any],
               let content = message["content"] as? String {
                
                // Extract JSON from response (may have markdown)
                let jsonString = content
                    .replacingOccurrences(of: "```json", with: "")
                    .replacingOccurrences(of: "```", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                
                if let jsonData = jsonString.data(using: .utf8),
                   let tips = try JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]] {
                    
                    return tips.compactMap { tipDict -> StudyTip? in
                        guard let title = tipDict["title"] as? String,
                              let content = tipDict["content"] as? String else {
                            return nil
                        }
                        
                        let action = tipDict["action"] as? String
                        let icon = tipDict["icon"] as? String ?? "sparkles"
                        let colorStr = tipDict["color"] as? String ?? "yellow"
                        
                        let color: Color = {
                            switch colorStr.lowercased() {
                            case "blue": return .blue
                            case "green": return .green
                            case "orange": return .orange
                            case "purple": return .purple
                            case "red": return .red
                            case "pink": return .pink
                            default: return .yellow
                            }
                        }()
                        
                        return StudyTip(
                            category: .personalized,
                            title: title,
                            content: content,
                            actionSuggestion: action,
                            icon: icon,
                            color: color,
                            isPersonalized: true
                        )
                    }
                }
            }
            
            return generateRuleBasedTips()
            
        } catch {
            print("⚠️ AI tip generation failed: \(error)")
            return generateRuleBasedTips()
        }
    }
    
    // MARK: - Rule-Based Fallback Tips
    
    private func generateRuleBasedTips() -> [StudyTip] {
        var tips: [StudyTip] = []
        let memory = tutorMemory.memory
        
        // Tip based on level
        if let level = currentLevel {
            if level <= 2 {
                tips.append(StudyTip(
                    category: .personalized,
                    title: "tips.building_your_foundation".localized,
                    content: "tips.early_stage_content".localized,
                    actionSuggestion: "tips.early_stage_action".localized,
                    icon: "building.columns.fill",
                    color: .blue,
                    isPersonalized: true
                ))
            } else if level <= 5 {
                tips.append(StudyTip(
                    category: .personalized,
                    title: "tips.youre_making_great_progress".localized,
                    content: "tips.level_milestone_content".localized.replacingOccurrences(of: "{level}", with: "\(level)"),
                    actionSuggestion: "tips.level_milestone_action".localized,
                    icon: "chart.line.uptrend.xyaxis",
                    color: .green,
                    isPersonalized: true
                ))
            } else {
                tips.append(StudyTip(
                    category: .personalized,
                    title: "tips.advanced_learner_tips".localized,
                    content: "tips.advanced_focus_content".localized.replacingOccurrences(of: "{level}", with: "\(level)"),
                    actionSuggestion: "tips.advanced_focus_action".localized,
                    icon: "graduationcap.fill",
                    color: .purple,
                    isPersonalized: true
                ))
            }
        }
        
        // Tip based on struggling words
        if strugglingCount > 5 {
            tips.append(StudyTip(
                category: .personalized,
                title: "tips.review_session_recommended".localized,
                content: "tips.struggling_words_content".localized.replacingOccurrences(of: "{count}", with: "\(strugglingCount)"),
                actionSuggestion: "tips.struggling_words_action".localized,
                icon: "arrow.counterclockwise",
                color: .orange,
                isPersonalized: true
            ))
        }
        
        // Tip based on streak
        if let streak = studyStreak {
            if streak == 0 {
                tips.append(StudyTip(
                    category: .personalized,
                    title: "tips.start_your_streak_today".localized,
                    content: "tips.build_habit_content".localized,
                    actionSuggestion: "tips.build_habit_action".localized,
                    icon: "flame.fill",
                    color: .red,
                    isPersonalized: true
                ))
            } else if streak >= 7 {
                tips.append(StudyTip(
                    category: .personalized,
                    title: "tips.streak_day_title".localized(with: ["days": "\(streak)"]),
                    content: "tips.streak_motivation_content".localized.replacingOccurrences(of: "{streak}", with: "\(streak)"),
                    actionSuggestion: "tips.streak_motivation_action".localized,
                    icon: "flame.fill",
                    color: .red,
                    isPersonalized: true
                ))
            }
        }
        
        // Tip based on interests
        if !memory.interests.isEmpty {
            let interest = memory.interests.first ?? "your interests"
            tips.append(StudyTip(
                category: .personalized,
                title: "tips.learn_what_you_love".localized,
                content: "tips.interest_based_content".localized.replacingOccurrences(of: "{interest}", with: interest),
                actionSuggestion: "tips.interest_based_action".localized.replacingOccurrences(of: "{interest}", with: interest),
                icon: "heart.fill",
                color: .pink,
                isPersonalized: true
            ))
        }
        
        // Tip based on goals
        if !memory.learningGoals.isEmpty {
            let goal = memory.learningGoals.first ?? "your goal"
            tips.append(StudyTip(
                category: .personalized,
                title: "tips.focused_on_your_goal".localized,
                content: "tips.goal_focused_content".localized.replacingOccurrences(of: "{goal}", with: goal),
                actionSuggestion: "tips.goal_focused_action".localized.replacingOccurrences(of: "{goal}", with: goal),
                icon: "target",
                color: .green,
                isPersonalized: true
            ))
        }
        
        return tips
    }
}

#Preview {
    AIStudyTipsView()
}
