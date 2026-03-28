//
//  ScenarioGameView.swift
//  LayRuna
//
//  Immersive scenario-based conversation game
//  UPGRADED: Voice support - NPC speaks via TTS, user responds verbally
//

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI
import Combine
import AVFoundation
import Speech

struct ScenarioGameView: View {
    @StateObject private var viewModel = ScenarioGameViewModel()
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        ZStack {
            scenarioBackground
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                switch viewModel.gameState {
                case .levelSelect:
                    scenarioLevelSelectView
                case .selection:
                    scenarioSelectionView
                case .briefing:
                    briefingView
                case .playing:
                    conversationView
                case .completed:
                    completionView
                }
            }
        }
        .navigationTitle(viewModel.gameState == .levelSelect ? "games.select_level".localized : (viewModel.gameState == .selection ? "Scenarios" : ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.gameState == .selection {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("common.back".localized) {
                        viewModel.backToLevelSelect()
                    }
                    .foregroundColor(.white)
                }
            }
            if viewModel.gameState == .playing {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("common.exit".localized) {
                        viewModel.exitScenario()
                    }
                    .foregroundColor(.white)
                }
            }
        }
        .onDisappear {
            viewModel.cleanup()
            LearningProfileService.shared.refresh()
        }
    }
    
    // MARK: - Scenario Background
    private var scenarioBackground: some View {
        Group {
            if let scenario = viewModel.currentScenario {
                LinearGradient(
                    colors: scenario.backgroundColors,
                    startPoint: .top,
                    endPoint: .bottom
                )
                .overlay(
                    Image(systemName: scenario.backgroundIcon)
                        .font(LayRunaTheme.Typography.display(32))
                        .foregroundColor(.white.opacity(0.1))
                        .offset(x: 100, y: -50)
                )
            } else {
                LinearGradient(
                    colors: [Color.green.opacity(0.2), Color.teal.opacity(0.1)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }
    
    // MARK: - Scenario Level Select View (compact so Choose Scenario is visible without scrolling)
    private var scenarioLevelSelectView: some View {
        ScrollView {
            VStack(spacing: 12) {
                VStack(spacing: 4) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(LayRunaTheme.Typography.title(28))
                        .foregroundColor(.green)
                    Text("games.scenario_conversations".localized).font(.headline)
                    Text("games.select_level_then_scenario".localized).font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
                }
                .padding(.top, 8)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(viewModel.levels) { level in
                        LevelButton(level: level, color: .green, isSelected: viewModel.selectedLevel?.number == level.number) {
                            viewModel.selectLevel(level)
                        }
                    }
                }
                .padding(.horizontal)
                if let level = viewModel.selectedLevel, level.isUnlocked {
                    Button { viewModel.confirmLevelAndShowScenarios() } label: {
                        HStack(spacing: 6) {
                            Text("games.choose_scenario".localized)
                            Image(systemName: "arrow.right")
                        }
                        .font(.headline).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.green))
                    }
                    .padding(.horizontal, 24).padding(.top, 4)
                }
            }
            .padding(.vertical, 12).padding(.bottom, 16)
        }
    }
    
    // MARK: - Scenario Selection View
    private var scenarioSelectionView: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(LayRunaTheme.Typography.display(28))
                        .foregroundColor(.green)
                    
                    Text("games.choose_your_scenario".localized)
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    
                    Text("games.practice_real_conversations_with_voice".localized)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    
                    // Voice mode indicator
                    HStack(spacing: 8) {
                        Image(systemName: "mic.fill")
                        Text("games.voice_enabled".localized)
                    }
                    .font(.caption)
                    .foregroundColor(.green)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.green.opacity(0.1))
                    .cornerRadius(16)
                }
                .padding(.top, 32)
                
                LazyVStack(spacing: 16) {
                    ForEach(viewModel.availableScenarios) { scenario in
                        ScenarioSelectionCard(
                            scenario: scenario,
                            isLocked: scenario.isLocked,
                            completionStars: scenario.completionStars
                        ) {
                            viewModel.selectScenario(scenario)
                        }
                    }
                }
                .padding(.horizontal)
                
                VStack(spacing: 12) {
                    Text("games.more_scenarios_coming_soon".localized)
                        .font(.headline)
                        .foregroundColor(.secondary)
                    
                    HStack(spacing: 16) {
                        ScenarioComingSoonBadge(icon: "airplane", title: "games.airport".localized)
                        ScenarioComingSoonBadge(icon: "cross.case.fill", title: "games.doctor".localized)
                        ScenarioComingSoonBadge(icon: "building.2.fill", title: "games.hotel".localized)
                    }
                }
                .padding(.vertical, 24)
            }
            .padding(.bottom, 32)
        }
    }
    
    // MARK: - Briefing View
    private var briefingView: some View {
        VStack(spacing: 24) {
            Spacer()
            
            if let scenario = viewModel.currentScenario {
                ZStack {
                    Circle()
                        .fill(scenario.accentColor.opacity(0.2))
                        .frame(width: 140, height: 140)
                    
                    Image(systemName: scenario.icon)
                        .font(LayRunaTheme.Typography.display(32))
                        .foregroundColor(scenario.accentColor)
                }
                
                VStack(spacing: 12) {
                    Text(scenario.title)
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    
                    Text(scenario.location)
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
                
                VStack(alignment: .leading, spacing: 16) {
                    Text("games.your_mission".localized)
                        .font(.headline)
                    
                    Text(scenario.briefing)
                        .font(.body)
                        .foregroundColor(.secondary)
                    
                    Divider()
                    
                    HStack {
                        Image(systemName: "mic.fill")
                            .foregroundColor(.green)
                        Text("games.speak_your_responses_out_loud".localized)
                            .font(.subheadline)
                            .foregroundColor(.green)
                    }
                    
                    Divider()
                    
                    Text("games.key_phrases_to_use".localized)
                        .font(.headline)
                    
                    ScenarioPhraseChips(phrases: scenario.targetPhrases, color: scenario.accentColor)
                }
                .padding()
                .background(Color(.systemBackground))
                .cornerRadius(20)
                .padding(.horizontal)
            }
            
            Spacer()
            
            Button {
                viewModel.startScenario()
            } label: {
                HStack {
                    Image(systemName: "play.fill")
                    Text("games.begin_scenario".localized)
                }
                .font(.title2.bold())
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding()
                .background(viewModel.currentScenario?.accentColor ?? .green)
                .cornerRadius(16)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
    }
    
    // MARK: - Conversation View
    private var conversationView: some View {
        VStack(spacing: 0) {
            // Progress Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("games.phrases_used".localized)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                    
                    HStack(spacing: 4) {
                        ForEach(0..<(viewModel.currentScenario?.targetPhrases.count ?? 5), id: \.self) { index in
                            Circle()
                                .fill(index < viewModel.phrasesUsed.count ? Color.green : LayRunaTheme.Purple.textMuted.opacity(0.5))
                                .frame(width: 10, height: 10)
                        }
                    }
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                    Text("games.turn_count".localized.replacingOccurrences(of: "{turn}", with: "\(viewModel.currentTurn)"))
                        .font(.caption)
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    
                    Text("games.turns_left".localized.replacingOccurrences(of: "{turns}", with: "\(viewModel.turnsRemaining)"))
                        .font(.headline)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                }
            }
            .padding()
            .background(LayRunaTheme.Purple.surface.opacity(0.95))
            
            // Conversation Messages
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 16) {
                        ForEach(viewModel.conversationMessages) { message in
                            ScenarioChatBubble(message: message)
                                .id(message.id)
                        }
                        
                        if viewModel.isNPCTyping {
                            ScenarioTypingIndicator()
                                .id("typing")
                        }
                        
                        if viewModel.isNPCSpeaking {
                            NPCSpeakingIndicator()
                                .id("speaking")
                        }
                    }
                    .padding()
                }
                .onChange(of: viewModel.conversationMessages.count) { _, _ in
                    withAnimation {
                        proxy.scrollTo(viewModel.conversationMessages.last?.id, anchor: .bottom)
                    }
                }
            }
            
            // Response Area
            VStack(spacing: 12) {
                if viewModel.isListening {
                    // Voice Recording UI
                    VStack(spacing: 16) {
                        // Live transcription
                        if !viewModel.liveTranscription.isEmpty {
                            Text(viewModel.liveTranscription)
                                .font(.body)
                                .foregroundColor(.primary)
                                .padding()
                                .frame(maxWidth: .infinity)
                                .background(Color(.systemBackground))
                                .cornerRadius(12)
                        }
                        
                        // Recording indicator
                        HStack(spacing: 12) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 12, height: 12)
                                .scaleEffect(viewModel.audioLevel > 0.1 ? 1.3 : 1.0)
                                .animation(.easeInOut(duration: 0.1), value: viewModel.audioLevel)
                            
                            Text("games.listening".localized)
                                .font(.headline)
                                .foregroundColor(.red)
                            
                            Spacer()
                            
                            Button {
                                viewModel.stopListening()
                            } label: {
                                Text("games.done".localized)
                                    .font(.headline)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 24)
                                    .padding(.vertical, 10)
                                    .background(Color.green)
                                    .cornerRadius(20)
                            }
                        }
                        .padding()
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(12)
                    }
                    .padding(.horizontal)
                } else if let options = viewModel.currentOptions {
                    // Response Options with Voice Button
                    VStack(spacing: 8) {
                        if let err = viewModel.speechErrorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(LayRunaTheme.Purple.warning)
                                Text(err)
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                Spacer()
                                Button("common.close".localized) { viewModel.speechErrorMessage = nil }
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .foregroundColor(LayRunaTheme.Purple.primary)
                            }
                            .padding(12)
                            .background(LayRunaTheme.Purple.warning.opacity(0.15))
                            .cornerRadius(10)
                        }
                        Button {
                            viewModel.startListening()
                        } label: {
                            HStack {
                                Image(systemName: "mic.fill")
                                Text("games.tap_to_speak".localized)
                            }
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(
                                LinearGradient(colors: [.green, .teal], startPoint: .leading, endPoint: .trailing)
                            )
                            .cornerRadius(12)
                        }
                        .disabled(viewModel.isNPCSpeaking)
                        .opacity(viewModel.isNPCSpeaking ? 0.5 : 1)
                        
                        // 🔧 FIX: Show no-match feedback when voice didn't match any option
                        if let noMatch = viewModel.voiceNoMatch {
                            VStack(spacing: 6) {
                                HStack(spacing: 6) {
                                    Image(systemName: "quote.bubble")
                                        .foregroundColor(.orange)
                                    Text("games.you_said".localized(with: ["text": noMatch]))
                                        .font(.subheadline)
                                        .foregroundColor(.primary)
                                }
                                Text("games.try_saying_options_or_tap".localized)
                                    .font(.caption)
                                    .foregroundColor(.orange)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity)
                            .background(Color.orange.opacity(0.1))
                            .cornerRadius(10)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        } else {
                            Text("games.or_tap_a_response_below".localized)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        // Text response options
                        ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                            ScenarioResponseButton(
                                option: option,
                                accentColor: viewModel.currentScenario?.accentColor ?? .green
                            ) {
                                print("🎯 Tapped response: \(option.targetText)")
                                viewModel.selectResponse(option)
                            }
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical, 12)
            .background(Color(.systemBackground))
        }
    }
    
    // MARK: - Completion View
    private var completionView: some View {
        VStack(spacing: 32) {
            Spacer()
            
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [.green, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 140, height: 140)
                
                Image(systemName: "checkmark.circle.fill")
                    .font(LayRunaTheme.Typography.display(32))
                    .foregroundColor(.white)
            }
            .shadow(color: .green.opacity(0.5), radius: 20)
            
            VStack(spacing: 12) {
                Text("games.scenario_complete".localized)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                
                if let scenario = viewModel.currentScenario {
                    Text(scenario.completionMessage)
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                
                if viewModel.voiceResponseCount > 0 {
                    HStack {
                        Image(systemName: "mic.fill")
                        Text("games.voice_responses".localized.replacingOccurrences(of: "{count}", with: "\(viewModel.voiceResponseCount)"))
                    }
                    .font(.subheadline)
                    .foregroundColor(.green)
                }
            }
            
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { index in
                    Image(systemName: index < viewModel.earnedStars ? "star.fill" : "star")
                        .font(LayRunaTheme.Typography.title(28))
                        .foregroundColor(.yellow)
                }
            }
            
            VStack(spacing: 16) {
                ScenarioStatRow(label: "games.phrases_used_2".localized, value: "\(viewModel.phrasesUsed.count)/\(viewModel.currentScenario?.targetPhrases.count ?? 0)")
                ScenarioStatRow(label: "games.voice_responses".localized, value: "\(viewModel.voiceResponseCount)")
                ScenarioStatRow(label: "games.turns_taken".localized, value: "\(viewModel.currentTurn)")
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .padding(.horizontal)
            
            Spacer()
            
            VStack(spacing: 12) {
                Button {
                    viewModel.replayScenario()
                } label: {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text("games.play_again".localized)
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.green)
                    .cornerRadius(12)
                }
                
                Button {
                    viewModel.backToSelection()
                } label: {
                    Text("games.choose_another_scenario".localized)
                        .font(.headline)
                        .foregroundColor(.green)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.green.opacity(0.1))
                        .cornerRadius(12)
                }
                
                Button { dismiss() } label: {
                    Text("games.back_to_games".localized)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
    }
}

// MARK: - NPC Speaking Indicator
struct NPCSpeakingIndicator: View {
    @State private var scale: CGFloat = 1.0
    
    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundColor(.blue)
                    .scaleEffect(scale)
                    .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: scale)
                
                Text("games.speaking".localized)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(.systemGray5))
            .cornerRadius(16)
            .onAppear { scale = 1.2 }
            
            Spacer()
        }
    }
}

// MARK: - Supporting Views (unchanged)

struct ScenarioSelectionCard: View {
    let scenario: ScenarioData
    let isLocked: Bool
    let completionStars: Int
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(isLocked ? Color.gray.opacity(0.2) : scenario.accentColor.opacity(0.2))
                        .frame(width: 70, height: 70)
                    
                    Image(systemName: isLocked ? "lock.fill" : scenario.icon)
                        .font(LayRunaTheme.Typography.title(24))
                        .foregroundColor(isLocked ? .gray : scenario.accentColor)
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Text(scenario.title)
                        .font(.headline)
                        .foregroundColor(isLocked ? .gray : .primary)
                    
                    Text(scenario.location)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    if !isLocked {
                        HStack(spacing: 4) {
                            ForEach(0..<3, id: \.self) { index in
                                Image(systemName: index < completionStars ? "star.fill" : "star")
                                    .font(.caption)
                                    .foregroundColor(.yellow)
                            }
                        }
                    }
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .foregroundColor(isLocked ? .gray : .secondary)
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
    }
}

struct ScenarioComingSoonBadge: View {
    let icon: String
    let title: String
    
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(Color.gray.opacity(0.1))
                    .frame(width: 50, height: 50)
                
                Image(systemName: icon)
                    .foregroundColor(.gray)
            }
            
            Text(title)
                .font(.caption)
                .foregroundColor(.gray)
        }
    }
}

struct ScenarioPhraseChips: View {
    let phrases: [String]
    let color: Color
    
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
            ForEach(phrases, id: \.self) { phrase in
                Text(phrase)
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(color.opacity(0.1))
                    .foregroundColor(color)
                    .cornerRadius(16)
            }
        }
    }
}

struct ScenarioChatBubble: View {
    let message: ScenarioMessageData
    
    var body: some View {
        HStack {
            if message.isUser { Spacer() }
            
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                if !message.isUser {
                    Text(message.speakerName)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text(message.text)
                        .font(.body)
                    
                    if let translation = message.translation {
                        Text(translation)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .italic()
                    }
                    
                    if message.wasSpoken {
                        HStack(spacing: 4) {
                            Image(systemName: "mic.fill")
                                .font(.caption2)
                            Text("games.spoken".localized)
                                .font(.caption2)
                        }
                        .foregroundColor(.green)
                    }
                }
                .padding()
                .background(message.isUser ? Color.blue : Color(.systemGray5))
                .foregroundColor(message.isUser ? .white : .primary)
                .cornerRadius(20)
            }
            
            if !message.isUser { Spacer() }
        }
    }
}

struct ScenarioTypingIndicator: View {
    @State private var dotIndex = 0
    
    var body: some View {
        HStack {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Color.gray)
                        .frame(width: 8, height: 8)
                        .opacity(dotIndex == index ? 1 : 0.3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.systemGray5))
            .cornerRadius(20)
            .onAppear {
                Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
                    dotIndex = (dotIndex + 1) % 3
                }
            }
            
            Spacer()
        }
    }
}

struct ScenarioResponseButton: View {
    let option: ScenarioResponseOption
    let accentColor: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(option.targetText)
                    .font(.headline)
                    .foregroundColor(.primary)
                
                Text(option.baseText)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(accentColor.opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct ScenarioStatRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
        }
    }
}

// MARK: - Models

struct ScenarioData: Identifiable {
    let id = UUID()
    let title: String
    let location: String
    let icon: String
    let accentColor: Color
    let backgroundColors: [Color]
    let backgroundIcon: String
    let briefing: String
    let targetPhrases: [String]
    let conversation: [ScenarioDialogueTurn]
    let completionMessage: String
    var isLocked: Bool = false
    var completionStars: Int = 0
}

struct ScenarioDialogueTurn {
    let npcMessage: String
    let npcTranslation: String
    let speakerName: String
    let options: [ScenarioResponseOption]
}

struct ScenarioResponseOption {
    let targetText: String  // Language they're learning
    let baseText: String    // Their native language
    let isCorrect: Bool
    let usesTargetPhrase: String?
    
    // Backward compatibility (DEPRECATED - don't use in new code!)
    var spanish: String { targetText }
    var english: String { baseText }
    
    // Primary initializer (use this for new code!)
    init(targetText: String, baseText: String, isCorrect: Bool, usesTargetPhrase: String? = nil) {
        self.targetText = targetText
        self.baseText = baseText
        self.isCorrect = isCorrect
        self.usesTargetPhrase = usesTargetPhrase
    }
    
    // Backward-compatible initializer (for existing code)
    init(spanish: String, english: String, isCorrect: Bool, usesTargetPhrase: String? = nil) {
        self.targetText = spanish
        self.baseText = english
        self.isCorrect = isCorrect
        self.usesTargetPhrase = usesTargetPhrase
    }
}

struct ScenarioMessageData: Identifiable {
    let id = UUID()
    let text: String
    let translation: String?
    let isUser: Bool
    let speakerName: String
    var wasSpoken: Bool = false
}

// MARK: - View Model

@MainActor
class ScenarioGameViewModel: ObservableObject {
    enum GameState {
        case levelSelect
        case selection
        case briefing
        case playing
        case completed
    }
    
    @Published var gameState: GameState = .levelSelect
    @Published var levels: [GameLevel] = []
    @Published var selectedLevel: GameLevel?
    @Published var availableScenarios: [ScenarioData] = []
    @Published var currentScenario: ScenarioData?
    @Published var conversationMessages: [ScenarioMessageData] = []
    @Published var currentOptions: [ScenarioResponseOption]?
    @Published var currentTurn: Int = 0
    @Published var phrasesUsed: Set<String> = []
    @Published var isNPCTyping: Bool = false
    @Published var isNPCSpeaking: Bool = false
    @Published var earnedStars: Int = 0
    @Published var voiceResponseCount: Int = 0
    
    // Voice recognition
    @Published var isListening: Bool = false
    @Published var liveTranscription: String = ""
    @Published var audioLevel: CGFloat = 0
    @Published var voiceNoMatch: String? = nil  // Shows what user said when no match found
    @Published var speechErrorMessage: String? = nil  // User-visible error when tap-to-speak fails
    
    private var speechRecognizer: SFSpeechRecognizer?
    private var hasTapInstalled = false  // Prevents removeTap when no tap was installed
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var audioEngine = AVAudioEngine()
    
    var turnsRemaining: Int {
        guard let scenario = currentScenario else { return 0 }
        return max(0, scenario.conversation.count - currentTurn)
    }
    
    private let gameManager = GameProgressManager.shared
    private let vocabService = GameVocabularyService.shared
    
    init() {
        loadLevels()
        loadScenarios()
        setupSpeechRecognition()
    }
    
    func loadLevels() {
        levels = (1...13).map { num in
            let starUnlocked = gameManager.isLevelUnlocked(num)
            return GameLevel(
                number: num,
                isUnlocked: starUnlocked,
                stars: gameManager.starsForLevel(game: "scenario", level: num),
                highScore: gameManager.highScore(for: "scenario", level: num)
            )
        }
        if selectedLevel == nil {
            let rec = GameVocabularyService.shared.recommendedLevel()
            selectedLevel = levels.first { $0.number == rec && $0.isUnlocked } ?? levels.first { $0.isUnlocked }
        }
    }
    
    func selectLevel(_ level: GameLevel) {
        guard level.isUnlocked else { return }
        selectedLevel = level
    }
    
    func confirmLevelAndShowScenarios() {
        gameState = .selection
    }
    
    func backToLevelSelect() {
        gameState = .levelSelect
    }
    
    private func setupSpeechRecognition() {
        // 🔧 FIX: Use the user's actual target language, not hardcoded Spanish
        let targetLangCode = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es-ES"
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: targetLangCode))
        print("🎙️ ScenarioGame speech recognizer set to: \(targetLangCode)")
    }
    
    // MARK: - Voice Functions
    
    func startListening() {
        TutorVoiceService.shared.stop()
        voiceNoMatch = nil
        speechErrorMessage = nil
        
        guard let speechRecognizer = speechRecognizer, speechRecognizer.isAvailable else {
            print("🎙️ Speech recognition not available for locale: \(speechRecognizer?.locale.identifier ?? "nil")")
            speechErrorMessage = "games.speech_not_available".localized
            return
        }
        
        guard !isNPCSpeaking else {
            print("🎙️ Waiting for NPC to finish speaking")
            return
        }
        
        Task { @MainActor in
            let micGranted = await requestMicrophonePermission()
            guard micGranted else {
                speechErrorMessage = "games.mic_permission_required".localized
                return
            }
            
            SFSpeechRecognizer.requestAuthorization { [weak self] status in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch status {
                    case .authorized:
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            self.beginRecording()
                        }
                    case .denied:
                        self.speechErrorMessage = "games.speech_permission_denied".localized
                    case .restricted:
                        self.speechErrorMessage = "games.speech_restricted".localized
                    case .notDetermined:
                        self.speechErrorMessage = "games.speech_not_determined".localized
                    @unknown default:
                        self.speechErrorMessage = "games.speech_not_available".localized
                    }
                }
            }
        }
    }
    
    private func requestMicrophonePermission() async -> Bool {
        if #available(iOS 17.0, *) {
            let status = AVAudioApplication.shared.recordPermission
            switch status {
            case .granted: return true
            case .denied: return false
            case .undetermined:
                return await withCheckedContinuation { cont in
                    AVAudioApplication.requestRecordPermission { granted in cont.resume(returning: granted) }
                }
            @unknown default: return false
            }
        } else {
            let status = AVAudioSession.sharedInstance().recordPermission
            switch status {
            case .granted: return true
            case .denied: return false
            case .undetermined:
                return await withCheckedContinuation { cont in
                    AVAudioSession.sharedInstance().requestRecordPermission { granted in cont.resume(returning: granted) }
                }
            @unknown default: return false
            }
        }
    }
    
    private func beginRecording() {
        recognitionTask?.cancel()
        recognitionTask = nil
        
        if hasTapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasTapInstalled = false
        }
        
        // 🔧 FIX: Use .playAndRecord (not .record) so it transitions smoothly
        // from ElevenLabs TTS playback. Use .default mode (not .measurement).
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            print("🎙️ Audio session error: \(error)")
            speechErrorMessage = "games.recording_failed".localized
            return
        }
        
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        
        let inputNode = audioEngine.inputNode
        guard let recognitionRequest = recognitionRequest else { return }
        
        recognitionRequest.shouldReportPartialResults = true
        
        // 🔧 FIX: Validate the recording format before installing tap
        // After audio session switch, the format can have 0 channels on some devices
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        guard recordingFormat.sampleRate > 0 && recordingFormat.channelCount > 0 else {
            print("🎙️ Invalid audio format: sampleRate=\(recordingFormat.sampleRate), channels=\(recordingFormat.channelCount)")
            // Retry after a brief delay to let the audio session settle
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.beginRecording()
            }
            return
        }
        
        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            DispatchQueue.main.async {
                if let result = result {
                    self?.liveTranscription = result.bestTranscription.formattedString
                }
                
                if error != nil || result?.isFinal == true {
                    self?.finishRecording()
                }
            }
        }
        
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
            let level = self?.calculateAudioLevel(buffer: buffer) ?? 0
            DispatchQueue.main.async {
                self?.audioLevel = CGFloat(level)
            }
        }
        hasTapInstalled = true
        
        audioEngine.prepare()
        
        do {
            try audioEngine.start()
            isListening = true
            liveTranscription = ""
            print("🎙️ Recording started successfully")
        } catch {
            print("🎙️ Audio engine error: \(error)")
            speechErrorMessage = "games.recording_failed".localized
            isListening = false
            if hasTapInstalled {
                inputNode.removeTap(onBus: 0)
                hasTapInstalled = false
            }
        }
    }
    
    func stopListening() {
        finishRecording()
        matchTranscriptionToResponse()
    }
    
    private func finishRecording() {
        guard isListening || audioEngine.isRunning else { return }
        
        audioEngine.stop()
        if hasTapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasTapInstalled = false
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        isListening = false
        
        // Reset audio session back to playback for TTS
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }
    
    private func calculateAudioLevel(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData else { return 0 }
        let channelDataValue = channelData.pointee
        let channelDataValueArray = stride(from: 0, to: Int(buffer.frameLength), by: buffer.stride).map { channelDataValue[$0] }
        let rms = sqrt(channelDataValueArray.map { $0 * $0 }.reduce(0, +) / Float(buffer.frameLength))
        return rms
    }
    
    private func matchTranscriptionToResponse() {
        guard let options = currentOptions, !liveTranscription.isEmpty else {
            liveTranscription = ""
            return
        }
        
        let spokenWords = normalizeForMatching(liveTranscription)
        
        guard !spokenWords.isEmpty else {
            print("🎙️ Empty transcription after normalization")
            liveTranscription = ""
            return
        }
        
        // Find best matching option using containment-based scoring
        var bestMatch: ScenarioResponseOption?
        var bestScore = 0.0
        
        for option in options {
            let optionWords = normalizeForMatching(option.targetText)
            guard !optionWords.isEmpty else { continue }
            
            let score = calculateMatchScore(spoken: spokenWords, option: optionWords)
            
            print("🎙️ Match '\(option.targetText)': \(String(format: "%.0f", score * 100))%")
            
            if score > bestScore {
                bestScore = score
                bestMatch = option
            }
        }
        
        // Accept if we have a clear option match (conversation can stay on-script)
        if let match = bestMatch, bestScore >= 0.35 {
            voiceNoMatch = nil
            voiceResponseCount += 1
            HapticHelper.correctAnswer()
            selectResponse(match, wasSpoken: true)
            print("🎙️ ✅ Voice matched: \(match.targetText) (score: \(String(format: "%.0f", bestScore * 100))%)")
            liveTranscription = ""
            return
        }
        
        // Conversational acceptance: if the user said something that uses target phrases
        // (or any reasonable utterance), accept it so the game feels like a real conversation.
        // The barista "understands" and we advance; user sees what they said in the chat.
        guard let scenario = currentScenario else {
            voiceNoMatch = liveTranscription
            liveTranscription = ""
            return
        }
        let detectedPhrases = detectPhrasesInUtterance(spokenWords: spokenWords, targetPhrases: scenario.targetPhrases)
        let seemsConversational = spokenWords.count >= 2 || !detectedPhrases.isEmpty
        if seemsConversational {
            voiceNoMatch = nil
            voiceResponseCount += 1
            HapticHelper.correctAnswer()
            // Advance with the best available option so the NPC response fits (e.g. barista replies appropriately)
            let optionToUse = bestMatch ?? options.first(where: { $0.isCorrect }) ?? options[0]
            acceptConversationalResponse(
                userSaid: liveTranscription.trimmingCharacters(in: .whitespacesAndNewlines),
                optionToAdvanceWith: optionToUse,
                phrasesToCredit: detectedPhrases
            )
            print("🎙️ ✅ Conversational accept: '\(liveTranscription)' → credited phrases: \(detectedPhrases), advancing with option")
            liveTranscription = ""
            return
        }
        
        HapticHelper.softTap()
        print("🎙️ ❌ No match for: '\(liveTranscription)' (best: \(String(format: "%.0f", bestScore * 100))%)")
        voiceNoMatch = liveTranscription
        liveTranscription = ""
    }
    
    /// Detect which target phrases appear in the user's utterance (normalized word set).
    /// Credits a phrase if a majority of its words appear, or for short phrases (1–2 words) if any word matches.
    private func detectPhrasesInUtterance(spokenWords: Set<String>, targetPhrases: [String]) -> Set<String> {
        var detected: Set<String> = []
        for phrase in targetPhrases {
            let phraseWords = normalizeForMatching(phrase)
            guard !phraseWords.isEmpty else { continue }
            let overlap = spokenWords.intersection(phraseWords)
            let threshold = phraseWords.count <= 2 ? 1 : (phraseWords.count / 2) + 1
            if overlap.count >= threshold {
                detected.insert(phrase)
            }
        }
        return detected
    }
    
    /// Accept what the user said as valid conversation: show their words in the chat, credit phrases, advance turn.
    /// The NPC (e.g. barista) "understands" and responds with the next scripted line.
    private func acceptConversationalResponse(userSaid: String, optionToAdvanceWith: ScenarioResponseOption, phrasesToCredit: Set<String>) {
        voiceNoMatch = nil
        currentOptions = nil
        liveTranscription = ""
        
        let displayText = userSaid.isEmpty ? optionToAdvanceWith.targetText : userSaid
        let userMessage = ScenarioMessageData(
            text: displayText,
            translation: optionToAdvanceWith.baseText,
            isUser: true,
            speakerName: "You",
            wasSpoken: true
        )
        conversationMessages.append(userMessage)
        
        for phrase in phrasesToCredit { phrasesUsed.insert(phrase) }
        if let phrase = optionToAdvanceWith.usesTargetPhrase { phrasesUsed.insert(phrase) }
        
        currentTurn += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.showNPCMessage()
        }
    }
    
    /// Normalize text for matching: lowercase, strip punctuation, split into word set
    private func normalizeForMatching(_ text: String) -> Set<String> {
        let cleaned = text
            .lowercased()
            .folding(options: .diacriticInsensitive, locale: nil) // é → e, ñ → n for fuzzy matching
            .components(separatedBy: .whitespaces)
            .map { word in
                // Strip ALL punctuation: periods, commas, question marks, exclamation marks, etc.
                word.trimmingCharacters(in: .punctuationCharacters)
            }
            .filter { !$0.isEmpty }
        
        return Set(cleaned)
    }
    
    /// Calculate match score using bidirectional containment
    /// - If the user said a subset of the option → measures how much of the option they covered
    /// - If the user said a superset → measures how much of their speech is in the option
    /// Takes the MAX of both directions so partial matches work
    private func calculateMatchScore(spoken: Set<String>, option: Set<String>) -> Double {
        let intersection = spoken.intersection(option)
        
        guard !intersection.isEmpty else { return 0 }
        
        // Direction 1: What % of the OPTION's words did the user say?
        // Handles: user says "buenos dias" matching "buenos dias un cafe con leche por favor"
        let optionCoverage = Double(intersection.count) / Double(option.count)
        
        // Direction 2: What % of the USER's words appear in the option?
        // Handles: user says "hola como estas quiero cafe" matching "hola quiero cafe"
        let spokenRelevance = Double(intersection.count) / Double(spoken.count)
        
        // Use the BETTER of the two scores — either direction indicates a match
        // Weight spoken relevance slightly higher (if most of what they said matches, it's likely right)
        return max(optionCoverage, spokenRelevance * 1.1)
    }
    
    // MARK: - NPC Speech
    
    private func speakNPCMessage(_ text: String) {
        isNPCSpeaking = true
        
        // 🔧 FIX: Brief delay to let audio session settle after recording stops
        // Prevents Code=-50 error when transitioning from .playAndRecord → .playback
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000) // 300ms
            
            let targetLanguage = UserDefaults.standard.string(forKey: "targetLanguageDbCode") ?? "es"
            await TutorVoiceService.shared.speak(text, language: targetLanguage)
            
            await MainActor.run {
                isNPCSpeaking = false
            }
        }
    }
    
    // MARK: - Scenario Loading
    
    private func loadScenarios() {
        availableScenarios = [
            ScenarioData(
                title: "games.at_the_café".localized,
                location: "Barcelona, Spain",
                icon: "cup.and.saucer.fill",
                accentColor: .brown,
                backgroundColors: [.brown.opacity(0.3), .orange.opacity(0.2)],
                backgroundIcon: "cup.and.saucer.fill",
                briefing: "You're at a cozy café in Barcelona. Order a coffee and pastry, and pay for your order.",
                targetPhrases: ["Buenos días", "Un café con leche", "Por favor", "¿Cuánto cuesta?", "Gracias"],
                conversation: cafeConversation,
                completionMessage: "You successfully ordered at the café!"
            ),
            ScenarioData(
                title: "games.at_the_market".localized,
                location: "La Boqueria, Barcelona",
                icon: "basket.fill",
                accentColor: .green,
                backgroundColors: [.green.opacity(0.3), .yellow.opacity(0.2)],
                backgroundIcon: "carrot.fill",
                briefing: "You're shopping at the famous La Boqueria market. Buy some fresh fruit and negotiate!",
                targetPhrases: ["¿Cuánto cuesta?", "Quiero", "Muy caro", "¿Tiene...?", "Me llevo"],
                conversation: marketConversation,
                completionMessage: "Great shopping skills at the market!"
            ),
            ScenarioData(
                title: "games.asking_directions".localized,
                location: "Gothic Quarter, Barcelona",
                icon: "map.fill",
                accentColor: .blue,
                backgroundColors: [.blue.opacity(0.3), .cyan.opacity(0.2)],
                backgroundIcon: "signpost.right.and.left.fill",
                briefing: "You're lost and need to find the cathedral. Ask locals for help!",
                targetPhrases: ["Perdone", "¿Dónde está...?", "A la derecha", "A la izquierda", "Muchas gracias"],
                conversation: directionsConversation,
                completionMessage: "You found your way!"
            ),
            ScenarioData(
                title: "games.restaurant_dinner".localized,
                location: "El Born, Barcelona",
                icon: "fork.knife",
                accentColor: .red,
                backgroundColors: [.red.opacity(0.3), .orange.opacity(0.2)],
                backgroundIcon: "fork.knife",
                briefing: "Have dinner at a nice restaurant. Get a table, order, and pay!",
                targetPhrases: ["Una mesa para dos", "La carta", "Quiero pedir", "La cuenta", "Está delicioso"],
                conversation: restaurantConversation,
                completionMessage: "Wonderful dining experience!"
            )
        ]
    }
    
    // MARK: - Conversations (same as before but shortened for brevity)
    
    private var cafeConversation: [ScenarioDialogueTurn] {
        [
            ScenarioDialogueTurn(
                npcMessage: "¡Hola! Bienvenido. ¿Qué le pongo?",
                npcTranslation: "Hello! Welcome. What can I get you?",
                speakerName: "Barista",
                options: [
                    ScenarioResponseOption(targetText: "Buenos días. Un café con leche, por favor.", baseText: "Good morning. A coffee with milk, please.", isCorrect: true, usesTargetPhrase: "Buenos días"),
                    ScenarioResponseOption(targetText: "Hola. Quiero un café, por favor.", baseText: "Hello. I want a coffee, please.", isCorrect: true, usesTargetPhrase: "Por favor"),
                    ScenarioResponseOption(targetText: "Un café solo, por favor.", baseText: "A black coffee, please.", isCorrect: true, usesTargetPhrase: nil)
                ]
            ),
            ScenarioDialogueTurn(
                npcMessage: "¡Perfecto! ¿Grande o pequeño?",
                npcTranslation: "Perfect! Large or small?",
                speakerName: "Barista",
                options: [
                    ScenarioResponseOption(targetText: "Grande, por favor.", baseText: "Large, please.", isCorrect: true, usesTargetPhrase: "Por favor"),
                    ScenarioResponseOption(targetText: "Pequeño, por favor.", baseText: "Small, please.", isCorrect: true, usesTargetPhrase: "Por favor"),
                    ScenarioResponseOption(targetText: "Mediano, por favor.", baseText: "Medium, please.", isCorrect: true, usesTargetPhrase: "Por favor")
                ]
            ),
            ScenarioDialogueTurn(
                npcMessage: "Son cuatro euros.",
                npcTranslation: "That's four euros.",
                speakerName: "Barista",
                options: [
                    ScenarioResponseOption(targetText: "Aquí tiene. Gracias.", baseText: "Here you go. Thank you.", isCorrect: true, usesTargetPhrase: "Gracias"),
                    ScenarioResponseOption(targetText: "Perfecto. Muchas gracias.", baseText: "Perfect. Thank you very much.", isCorrect: true, usesTargetPhrase: "Gracias"),
                    ScenarioResponseOption(targetText: "Vale. Adiós.", baseText: "OK. Goodbye.", isCorrect: false, usesTargetPhrase: nil)
                ]
            )
        ]
    }
    
    private var marketConversation: [ScenarioDialogueTurn] {
        [
            ScenarioDialogueTurn(
                npcMessage: "¡Buenos días! ¿Qué le pongo?",
                npcTranslation: "Good morning! What can I get you?",
                speakerName: "Vendor",
                options: [
                    ScenarioResponseOption(targetText: "¿Tiene fresas?", baseText: "Do you have strawberries?", isCorrect: true, usesTargetPhrase: "¿Tiene...?"),
                    ScenarioResponseOption(targetText: "Quiero fruta, por favor.", baseText: "I want fruit, please.", isCorrect: true, usesTargetPhrase: "Quiero"),
                    ScenarioResponseOption(targetText: "Buenos días. ¿Qué tiene hoy?", baseText: "Good morning. What do you have today?", isCorrect: true, usesTargetPhrase: "¿Tiene...?")
                ]
            ),
            ScenarioDialogueTurn(
                npcMessage: "¡Sí! Tres euros el kilo.",
                npcTranslation: "Yes! Three euros per kilo.",
                speakerName: "Vendor",
                options: [
                    ScenarioResponseOption(targetText: "¿Cuánto cuesta medio kilo?", baseText: "How much is half a kilo?", isCorrect: true, usesTargetPhrase: "¿Cuánto cuesta?"),
                    ScenarioResponseOption(targetText: "Es muy caro. ¿Algo más barato?", baseText: "It's too expensive. Anything cheaper?", isCorrect: true, usesTargetPhrase: "Muy caro"),
                    ScenarioResponseOption(targetText: "Muy bien, me llevo un kilo.", baseText: "Very good, I'll take a kilo.", isCorrect: true, usesTargetPhrase: "Me llevo")
                ]
            ),
            ScenarioDialogueTurn(
                npcMessage: "Para usted, dos euros.",
                npcTranslation: "For you, two euros.",
                speakerName: "Vendor",
                options: [
                    ScenarioResponseOption(targetText: "Me llevo medio kilo. Gracias.", baseText: "I'll take half a kilo. Thanks.", isCorrect: true, usesTargetPhrase: "Me llevo"),
                    ScenarioResponseOption(targetText: "Perfecto, aquí tiene. Gracias.", baseText: "Perfect, here you go. Thanks.", isCorrect: true, usesTargetPhrase: nil),
                    ScenarioResponseOption(targetText: "No, gracias. Es muy caro.", baseText: "No, thanks. It's too expensive.", isCorrect: false, usesTargetPhrase: "Muy caro")
                ]
            )
        ]
    }
    
    private var directionsConversation: [ScenarioDialogueTurn] {
        [
            ScenarioDialogueTurn(
                npcMessage: "¿Sí? ¿Le puedo ayudar?",
                npcTranslation: "Yes? Can I help you?",
                speakerName: "Local",
                options: [
                    ScenarioResponseOption(targetText: "Perdone, ¿dónde está la catedral?", baseText: "Excuse me, where is the cathedral?", isCorrect: true, usesTargetPhrase: "Perdone"),
                    ScenarioResponseOption(targetText: "Hola, ¿dónde está la catedral, por favor?", baseText: "Hello, where is the cathedral, please?", isCorrect: true, usesTargetPhrase: "¿Dónde está...?"),
                    ScenarioResponseOption(targetText: "Sí, busco la catedral.", baseText: "Yes, I'm looking for the cathedral.", isCorrect: true, usesTargetPhrase: nil)
                ]
            ),
            ScenarioDialogueTurn(
                npcMessage: "Siga recto y gire a la derecha.",
                npcTranslation: "Go straight and turn right.",
                speakerName: "Local",
                options: [
                    ScenarioResponseOption(targetText: "¿A la derecha? Muchas gracias.", baseText: "To the right? Thank you very much.", isCorrect: true, usesTargetPhrase: "A la derecha"),
                    ScenarioResponseOption(targetText: "Muchas gracias por su ayuda.", baseText: "Thank you very much for your help.", isCorrect: true, usesTargetPhrase: "Muchas gracias"),
                    ScenarioResponseOption(targetText: "¿Está lejos de aquí?", baseText: "Is it far from here?", isCorrect: true, usesTargetPhrase: nil)
                ]
            )
        ]
    }
    
    private var restaurantConversation: [ScenarioDialogueTurn] {
        [
            ScenarioDialogueTurn(
                npcMessage: "Buenas noches. ¿Tienen reserva?",
                npcTranslation: "Good evening. Do you have a reservation?",
                speakerName: "Host",
                options: [
                    ScenarioResponseOption(targetText: "No. Una mesa para dos, por favor.", baseText: "No. A table for two, please.", isCorrect: true, usesTargetPhrase: "Una mesa para dos"),
                    ScenarioResponseOption(targetText: "Buenas noches. Una mesa para dos.", baseText: "Good evening. A table for two.", isCorrect: true, usesTargetPhrase: "Una mesa para dos"),
                    ScenarioResponseOption(targetText: "No tenemos reserva, ¿hay sitio?", baseText: "We don't have a reservation, is there room?", isCorrect: true, usesTargetPhrase: nil)
                ]
            ),
            ScenarioDialogueTurn(
                npcMessage: "Síganme. Aquí tienen la carta.",
                npcTranslation: "Follow me. Here's the menu.",
                speakerName: "Host",
                options: [
                    ScenarioResponseOption(targetText: "Gracias. Quiero pedir la paella.", baseText: "Thanks. I want to order the paella.", isCorrect: true, usesTargetPhrase: "Quiero pedir"),
                    ScenarioResponseOption(targetText: "Muchas gracias. ¿Qué nos recomienda?", baseText: "Thank you. What do you recommend?", isCorrect: true, usesTargetPhrase: "La carta"),
                    ScenarioResponseOption(targetText: "Gracias. Necesitamos un momento.", baseText: "Thanks. We need a moment.", isCorrect: true, usesTargetPhrase: nil)
                ]
            ),
            ScenarioDialogueTurn(
                npcMessage: "¿Qué tal está?",
                npcTranslation: "How is it?",
                speakerName: "Waiter",
                options: [
                    ScenarioResponseOption(targetText: "Está delicioso. La cuenta, por favor.", baseText: "It's delicious. The bill, please.", isCorrect: true, usesTargetPhrase: "Está delicioso"),
                    ScenarioResponseOption(targetText: "Muy bueno. ¿Nos trae la cuenta?", baseText: "Very good. Could you bring us the bill?", isCorrect: true, usesTargetPhrase: "La cuenta"),
                    ScenarioResponseOption(targetText: "Está muy rico, gracias.", baseText: "It's very tasty, thank you.", isCorrect: true, usesTargetPhrase: "Está delicioso")
                ]
            )
        ]
    }
    
    // MARK: - Actions
    
    func selectScenario(_ scenario: ScenarioData) {
        currentScenario = scenario
        gameState = .briefing
    }
    
    func startScenario() {
        guard currentScenario != nil else { return }
        
        gameState = .playing
        currentTurn = 0
        phrasesUsed = []
        conversationMessages = []
        voiceResponseCount = 0
        liveTranscription = ""
        
        // Configure audio for playback
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        
        showNPCMessage()
    }
    
    private func showNPCMessage() {
        guard let scenario = currentScenario,
              currentTurn < scenario.conversation.count else {
            completeScenario()
            return
        }
        
        let turn = scenario.conversation[currentTurn]
        
        isNPCTyping = true
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.isNPCTyping = false
            
            let message = ScenarioMessageData(
                text: turn.npcMessage,
                translation: turn.npcTranslation,
                isUser: false,
                speakerName: turn.speakerName
            )
            
            self?.conversationMessages.append(message)
            self?.currentOptions = turn.options
            
            // Speak the NPC message
            self?.speakNPCMessage(turn.npcMessage)
        }
    }
    
    func selectResponse(_ option: ScenarioResponseOption, wasSpoken: Bool = false) {
        print("🎯 selectResponse called: '\(option.targetText)' (spoken: \(wasSpoken), turn: \(currentTurn))")
        
        voiceNoMatch = nil
        if !wasSpoken { HapticHelper.correctAnswer() }
        
        let userMessage = ScenarioMessageData(
            text: option.targetText,
            translation: option.baseText,
            isUser: true,
            speakerName: "You",
            wasSpoken: wasSpoken
        )
        conversationMessages.append(userMessage)
        currentOptions = nil
        liveTranscription = ""
        
        if let phrase = option.usesTargetPhrase {
            phrasesUsed.insert(phrase)
        }
        
        currentTurn += 1
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.showNPCMessage()
        }
    }
    
    private func completeScenario() {
        guard let scenario = currentScenario else { return }
        
        let phrasePercentage = Double(phrasesUsed.count) / Double(scenario.targetPhrases.count)
        
        // More forgiving so natural conversation (not just scripted options) can earn 3 stars
        if phrasePercentage >= 0.6 {
            earnedStars = 3
        } else if phrasePercentage >= 0.4 {
            earnedStars = 2
        } else {
            earnedStars = 1
        }
        
        // Bonus star for using voice so talking like in a real scenario is rewarded
        if voiceResponseCount >= 2 && earnedStars < 3 {
            earnedStars += 1
        }
        
        // 📊 Record via GameProgressManager (XP, stars, streaks, Goal Station)
        let levelNum = selectedLevel?.number ?? 1
        let _ = gameManager.completeLevel(
            game: "scenario",
            level: levelNum,
            score: phrasesUsed.count * 10,
            stars: earnedStars,
            baseXP: phrasesUsed.count * 15 + voiceResponseCount * 10,
            isPerfect: phrasePercentage >= 0.8
        )
        
        // 📊 Record words studied for Goal Station & profile tracking
        LearningTracker.shared.recordWordsStudied(phrasesUsed.count)
        
        let key = "scenario_\(scenario.title.lowercased().replacingOccurrences(of: " ", with: "_"))_stars"
        let previousStars = UserDefaults.standard.integer(forKey: key)
        if earnedStars > previousStars {
            UserDefaults.standard.set(earnedStars, forKey: key)
        }
        
        gameState = .completed
        TutorIntelligenceService.shared.recordSuccessfulStrategy("scenario_completed")
    }
    
    func replayScenario() {
        startScenario()
    }
    
    func backToSelection() {
        currentScenario = nil
        gameState = .selection
    }
    
    func exitScenario() {
        cleanup()
        backToSelection()
    }
    
    func cleanup() {
        TutorVoiceService.shared.stop()
        finishRecording()
    }
}

#Preview {
    NavigationStack {
        ScenarioGameView()
    }
}
