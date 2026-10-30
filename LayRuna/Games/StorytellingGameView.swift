//
//  StorytellingGameView.swift
//  LayRuna
//
//  Immersive story game: pick category → pick level (layer-based) → listen to story → quiz.
//

import SwiftUI
import Combine

struct StorytellingGameView: View {
    @StateObject private var viewModel = StorytellingGameViewModel()
    @ObservedObject private var gameManager = GameProgressManager.shared
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        ZStack {
            backgroundGradient.ignoresSafeArea()
            
            switch viewModel.phase {
            case .categorySelect:
                categorySelectView
            case .levelSelect:
                levelSelectView
            case .loading:
                loadingView
            case .listening(let _), .engagement(let _):
                listeningView
            case .quiz(let qIndex):
                quizView(questionIndex: qIndex)
            case .complete:
                completeView
            }
        }
        .navigationTitle("games.storytelling".localized)
        .navigationBarTitleDisplayMode(.inline)
        .voiceUnavailableBanner()
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                switch viewModel.phase {
                case .levelSelect:
                    Button("common.back".localized) { viewModel.backToCategory() }
                case .listening, .engagement, .quiz:
                    Button("games.back_to_levels".localized) {
                        viewModel.stopSpeaking()
                        viewModel.backToLevel()
                    }
                default:
                    EmptyView()
                }
            }
        }
        .onAppear {
            if case .categorySelect = viewModel.phase { }
        }
        .onDisappear {
            viewModel.stopSpeaking()
            LearningProfileService.shared.refresh()
        }
    }
    
    private var backgroundGradient: some View {
        AmbientBackgroundView(theme: .purple)
    }
    
    // MARK: - Category Select
    
    private var categorySelectView: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "book.closed.fill")
                        .font(LayRunaTheme.Typography.display(28))
                        .foregroundStyle(LinearGradient(colors: [.purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text("games.storytelling".localized)
                        .font(.title.bold())
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    Text("games.storytelling_subtitle".localized)
                        .font(.subheadline)
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.top, 20)
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                    ForEach(StoryCategory.allCases) { category in
                        Button {
                            viewModel.selectCategory(category)
                        } label: {
                            VStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(category.color.opacity(0.3))
                                        .frame(width: 64, height: 64)
                                    Image(systemName: category.iconName)
                                        .font(.title)
                                        .foregroundColor(category.color)
                                }
                                Text("games.story_category_\(category.rawValue)".localized)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                            .background(
                                RoundedRectangle(cornerRadius: 20)
                                    .fill(LayRunaTheme.Purple.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20)
                                            .stroke(category.color.opacity(0.4), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 40)
        }
    }
    
    // MARK: - Level Select (compact so Start is visible without scrolling)
    
    private var levelSelectView: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let category = viewModel.selectedCategory {
                    HStack(spacing: 6) {
                        Image(systemName: category.iconName).font(.body).foregroundColor(category.color)
                        Text("games.story_category_\(category.rawValue)".localized).font(.subheadline.weight(.semibold)).foregroundColor(LayRunaTheme.Purple.textPrimary)
                    }
                    .padding(.top, 4)
                }
                Text("games.choose_level_story".localized).font(.caption).foregroundColor(LayRunaTheme.Purple.textSecondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(viewModel.levels) { level in
                        LevelButton(level: level, color: viewModel.selectedCategory?.color ?? .purple, isSelected: viewModel.selectedLevel?.number == level.number) {
                            if level.isUnlocked { viewModel.selectLevel(level) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                if let msg = viewModel.errorMessage {
                    GameEmptyView(message: msg, onDismiss: { viewModel.errorMessage = nil }).padding(.vertical, 4)
                }
                if let level = viewModel.selectedLevel, level.isUnlocked, viewModel.errorMessage == nil {
                    Button { Task { await viewModel.startStory() } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                            Text("games.start_story".localized)
                        }
                        .font(.headline).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(viewModel.selectedCategory?.color ?? LayRunaTheme.Purple.primary))
                    }
                    .padding(.horizontal, 24).padding(.top, 4)
                }
            }
            .padding(.bottom, 40)
        }
    }
    
    private var loadingView: some View {
        VStack(spacing: 20) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: LayRunaTheme.Purple.primary))
                .scaleEffect(1.2)
            Text("games.preparing_story".localized)
                .font(.headline)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
        }
    }
    
    // MARK: - Listening (immersive: image + ElevenLabs narration)
    
    private var listeningView: some View {
        VStack(spacing: 20) {
            if case .listening(let index) = viewModel.phase {
                Text("games.segment_of".localized(with: ["current": "\(index + 1)", "total": "\(viewModel.storySegments.count)"]))
                    .font(.caption)
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
            
            // Segment image: AI-generated (chain-linked to vocabulary) > custom asset > SF Symbol — larger for impact
            ZStack {
                Circle()
                    .fill((viewModel.selectedCategory?.color ?? .purple).opacity(0.25))
                    .frame(width: 260, height: 260)
                if let data = viewModel.currentSegmentImageData, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 260, height: 260)
                        .clipShape(Circle())
                } else if StoryGeneratorService.hasAsset(for: viewModel.currentSegmentImageKey) {
                    Image("story_\(viewModel.currentSegmentImageKey)")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 260, height: 260)
                        .clipShape(Circle())
                }
                Image(systemName: viewModel.currentSegmentImageName)
                    .font(LayRunaTheme.Typography.display(28))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [(viewModel.selectedCategory?.color ?? .purple), (viewModel.selectedCategory?.color ?? .purple).opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .opacity((viewModel.currentSegmentImageData != nil || StoryGeneratorService.hasAsset(for: viewModel.currentSegmentImageKey)) ? 0 : 1)
            }
            .padding(.vertical, 12)
            
            ScrollView {
                Text(viewModel.currentSegmentText)
                    .font(.title3)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .multilineTextAlignment(.leading)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(LayRunaTheme.Purple.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .stroke(LayRunaTheme.Purple.textMuted.opacity(0.25), lineWidth: 1)
                    )
            )
            .padding(.horizontal, 20)
            
            Button {
                viewModel.onSegmentTapped()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.isSpeaking ? "stop.fill" : "play.fill")
                    Text(viewModel.isSpeaking ? "games.pause_story".localized : "games.continue_story".localized)
                }
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(viewModel.isSpeaking ? Color.orange : (viewModel.selectedCategory?.color ?? .purple))
                )
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
    }
    
    // MARK: - Quiz
    
    private func quizView(questionIndex: Int) -> some View {
        Group {
            if questionIndex < viewModel.quizQuestions.count {
                let q = viewModel.quizQuestions[questionIndex]
                VStack(spacing: 24) {
                    Text("games.story_quiz_title".localized)
                        .font(.headline)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    
                    Text("games.story_quiz_question".localized(with: ["num": "\(questionIndex + 1)", "total": "\(viewModel.quizQuestions.count)"]))
                        .font(.subheadline)
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    
                    Text(q.question)
                        .font(.body.weight(.medium))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 8)
                    
                    if q.isSequence {
                        sequenceQuizContent(order: viewModel.sequenceAnswerOrder, questionIndex: questionIndex)
                    } else {
                        multipleChoiceContent(q: q)
                    }
                }
                .padding(.vertical, 24)
                .onAppear {
                    if q.isSequence && viewModel.sequenceAnswerOrder.isEmpty {
                        viewModel.updateSequenceOrderForCurrentQuizQuestion()
                    }
                }
            }
        }
    }
    
    private func multipleChoiceContent(q: StoryQuizQuestion) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(q.options.enumerated()), id: \.offset) { i, option in
                Button {
                    viewModel.answerQuiz(selectedIndex: i)
                } label: {
                    Text(option)
                        .font(.body.weight(.medium))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(LayRunaTheme.Purple.surface)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
    }
    
    private func sequenceQuizContent(order: [String], questionIndex: Int) -> some View {
        VStack(spacing: 16) {
            Text("games.story_quiz_sequence_hint".localized)
                .font(.caption)
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
            List {
                ForEach(Array(order.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 12) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundColor(LayRunaTheme.Purple.textMuted)
                        Text(item)
                            .font(.body.weight(.medium))
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(LayRunaTheme.Purple.surface)
                    .listRowSeparator(.visible)
                }
                .onMove { source, destination in
                    viewModel.moveSequenceItems(from: source, to: destination)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 200)
            Button {
                viewModel.answerSequenceQuiz(orderedItems: viewModel.sequenceAnswerOrder)
            } label: {
                Text("games.story_quiz_check".localized)
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(RoundedRectangle(cornerRadius: 14).fill(viewModel.selectedCategory?.color ?? .purple))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
        }
        .padding(.horizontal, 20)
    }
    
    private var completeView: some View {
        LevelCompleteView(
            level: viewModel.selectedLevel?.number ?? 1,
            score: viewModel.score,
            xpEarned: viewModel.xpEarned,
            stars: viewModel.starsEarned,
            isNewHighScore: viewModel.isNewHighScore,
            isPerfect: viewModel.correctAnswers == viewModel.quizQuestions.count,
            nextLevelUnlocked: viewModel.nextLevelUnlocked,
            wasFirstGameToday: viewModel.wasFirstGameToday,
            streakDays: gameManager.currentStreak,
            reviewItems: viewModel.quizReviewItems.isEmpty ? nil : viewModel.quizReviewItems,
            onPlayAgain: { viewModel.playAgain() },
            onNextLevel: { viewModel.advanceToNextLevel() },
            onExit: { dismiss() }
        )
    }
}

#Preview {
    NavigationStack {
        StorytellingGameView()
    }
}
