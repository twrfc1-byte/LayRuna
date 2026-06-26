// LayerStudyView.swift
// LayRuna - Layer Method Study Session
// VERSION: IMPROVED - See Answer button, centered text, compact grading
//
// CHANGES FROM ORIGINAL:
// - "See Answer" button instead of tap-to-flip
// - Centered card text
// - "Listen" and "Listen Again" buttons (clear labels)
// - Compact grading (no scrolling)
// - All on one screen

import SwiftUI

private struct PreLayerLessonRoute: Identifiable, Equatable {
    let id = UUID()
    let previousLayer: Layer
    let entryLayer: Layer
}

// MARK: - Sheet content (eases Swift type-checking on LayerStudyView)

private struct LayerStudyPreLayerLessonSheet: View {
    let previousLayer: Layer
    let entryLayer: Layer
    let onDone: () -> Void
    @StateObject private var viewModel: TutorLessonViewModel

    init(previousLayer: Layer, entryLayer: Layer, onDone: @escaping () -> Void) {
        self.previousLayer = previousLayer
        self.entryLayer = entryLayer
        self.onDone = onDone
        _viewModel = StateObject(
            wrappedValue: TutorLessonViewModel(preLayerRecap: previousLayer, entryLayer: entryLayer)
        )
    }

    var body: some View {
        TutorLessonView(
            viewModel: viewModel,
            onContinue: onDone,
            onPracticeVocabulary: {
                onDone()
                NotificationCenter.default.post(name: .switchToDecksTab, object: nil)
                NotificationCenter.default.post(
                    name: .openCurriculumLayerInDecks,
                    object: nil,
                    userInfo: ["layerCode": entryLayer.code]
                )
            },
            onPracticeCafe: nil,
            skipButtonTitle: "common.skip".localized
        )
    }
}

private struct LayerStudyPostLayerLessonSheet: View {
    let layer: Layer
    let prefetched: TutorLessonPreparedPayload?
    let onContinue: () -> Void
    let onPracticeVocabulary: () -> Void
    let onPracticeCafe: () -> Void
    @StateObject private var viewModel: TutorLessonViewModel

    init(
        layer: Layer,
        prefetched: TutorLessonPreparedPayload?,
        onContinue: @escaping () -> Void,
        onPracticeVocabulary: @escaping () -> Void,
        onPracticeCafe: @escaping () -> Void
    ) {
        self.layer = layer
        self.prefetched = prefetched
        self.onContinue = onContinue
        self.onPracticeVocabulary = onPracticeVocabulary
        self.onPracticeCafe = onPracticeCafe
        _viewModel = StateObject(
            wrappedValue: TutorLessonViewModel(postLayerCompleted: layer, prefetched: prefetched)
        )
    }

    var body: some View {
        TutorLessonView(
            viewModel: viewModel,
            onContinue: onContinue,
            onPracticeVocabulary: onPracticeVocabulary,
            onPracticeCafe: onPracticeCafe
        )
    }
}

private struct LayerStudyPostLayerCafeSheet: View {
    let layer: Layer
    let onDismissFlow: () -> Void

    var body: some View {
        NavigationStack {
            LayRunaCafeView(layer: layer, onClose: onDismissFlow)
        }
    }
}

private struct LayerStudyDeckCompletionSheet: View {
    let layer: Layer
    let placementLevelCode: String
    let totalReviewed: Int
    let totalCorrect: Int
    let score: Int
    let sessionXP: Int
    let onContinue: () -> Void
    let onRetry: () -> Void
    let onPracticeCafe: () -> Void
    let onRepeatLesson: () -> Void
    let onStartNextLayer: ((Layer) -> Void)?
    let onCelebrationAppear: () -> Void

    var body: some View {
        DeckCompletionCover(
            layer: layer,
            placementLevelCode: placementLevelCode,
            totalReviewed: totalReviewed,
            totalCorrect: totalCorrect,
            score: score,
            sessionXP: sessionXP,
            onContinue: onContinue,
            onRetry: onRetry,
            onPracticeCafe: onPracticeCafe,
            onRepeatLesson: onRepeatLesson,
            onStartNextLayer: onStartNextLayer,
            onCelebrationAppear: onCelebrationAppear
        )
    }
}

struct LayerStudyView: View {
    let layer: Layer
    let isPracticeMode: Bool
    let onDismiss: () -> Void
    /// When user taps "Continue to next deck" on completion screen; parent should dismiss and open next layer.
    var onStartNextLayer: ((Layer) -> Void)? = nil
    
    @AppStorage("placementLevelCode") private var placementLevelCode = "L0"
    @StateObject private var viewModel: LayerStudyViewModel
    @State private var showingCompletionView = false
    @State private var pulseAnimation = false
    @State private var isFlipped = false
    
    // Tutor Lesson Mode
    @State private var showPostLayerTutorLesson = false
    @State private var postLessonPrefetched: TutorLessonPreparedPayload?
    @State private var showPostLayerCafe = false
    @State private var openCafeAfterPostLesson = false
    @State private var preLayerLessonRoute: PreLayerLessonRoute?
    
    init(layer: Layer, isPracticeMode: Bool = false, onDismiss: @escaping () -> Void, onStartNextLayer: ((Layer) -> Void)? = nil) {
        self.layer = layer
        self.isPracticeMode = isPracticeMode
        self.onDismiss = onDismiss
        self.onStartNextLayer = onStartNextLayer
        self._viewModel = StateObject(wrappedValue: LayerStudyViewModel(layer: layer, isPracticeMode: isPracticeMode))
    }
    
    var body: some View {
        deckStudyWithSheetsAndAlert
    }
    
    /// Inner card column only — isolates heavy flashcard / grading views from the outer shell.
    private var deckStudyCardColumn: some View {
        VStack(spacing: LayRunaTheme.Spacing.md) {
            Spacer().frame(height: 12)
            compactTutor
            Spacer()
            if let card = viewModel.currentCard {
                flashcardView(card: card)
            }
            Spacer()
            if isFlipped {
                compactGradingSection
            } else {
                seeAnswerButton
            }
            Spacer().frame(height: 20)
        }
        .padding(.horizontal, LayRunaTheme.Spacing.md)
    }
    
    @ViewBuilder
    private var deckStudyRecoveryBanner: some View {
        if viewModel.showError, let error = viewModel.currentError {
            RecoveryBannerView(
                message: error.errorDescription ?? "common.error".localized,
                onRetry: error.isRetryable ? { viewModel.dismissError() } : nil,
                onDismiss: { viewModel.dismissError() },
                supportURL: LayRunaConfig.supportURL
            )
        }
    }
    
    private var deckStudyCore: some View {
        ZStack {
            AmbientBackgroundView(theme: .purple)
            VStack(spacing: 0) {
                deckStudyRecoveryBanner
                navBar
                progressBar
                deckStudyCardColumn
            }
        }
    }
    
    private var deckStudyAfterSessionCompletedOnChange: some View {
        deckStudyCore
            .onChange(of: viewModel.state) { _, newState in
                if newState == .completed {
                    showingCompletionView = true
                }
            }
    }
    
    private var deckStudyAfterCardIndexOnChange: some View {
        deckStudyAfterSessionCompletedOnChange
            .onChange(of: viewModel.currentCardIndex) { _, _ in
                isFlipped = false
            }
    }
    
    private var deckStudyWithViewModelStateChanges: some View {
        deckStudyAfterCardIndexOnChange
            .onChange(of: viewModel.state) { _, newState in
                if newState == .recording {
                    pulseAnimation = true
                }
                if newState == .showingResult && viewModel.spokeBeforeFlip && !isFlipped {
                    viewModel.revealAnswer()
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                        isFlipped = true
                    }
                }
            }
    }
    
    private var deckStudyWithSummaryOverlay: some View {
        deckStudyWithViewModelStateChanges
            .overlay {
                if viewModel.showingMainSummary {
                    mainPhaseSummaryOverlay
                }
            }
    }
    
    private var deckStudyWithPreLayerAppear: some View {
        deckStudyWithSummaryOverlay
            .onAppear {
                if TutorLessonEligibility.shouldShowPreLayerReview(layer: layer, isPracticeMode: isPracticeMode),
                   let prev = TutorLessonEligibility.previousLayerMasteredForPreLesson(layer: layer) {
                    ElevenLabsService.shared.stop()
                    SpeechSynthesizerService.shared.stop()
                    preLayerLessonRoute = PreLayerLessonRoute(previousLayer: prev, entryLayer: layer)
                } else if TutorLessonEligibility.shouldShowReturnRecapForIncompleteLayer(layer: layer, isPracticeMode: isPracticeMode) {
                    ElevenLabsService.shared.stop()
                    SpeechSynthesizerService.shared.stop()
                    preLayerLessonRoute = PreLayerLessonRoute(previousLayer: layer, entryLayer: layer)
                }
            }
    }
    
    private var deckStudyAfterPreLayerRouteOnChange: some View {
        deckStudyWithPreLayerAppear
            .onChange(of: preLayerLessonRoute) { _, new in
                if new != nil {
                    ElevenLabsService.shared.stop()
                    SpeechSynthesizerService.shared.stop()
                }
            }
    }
    
    private var deckStudyAfterPostLessonFlagOnChange: some View {
        deckStudyAfterPreLayerRouteOnChange
            .onChange(of: showPostLayerTutorLesson) { _, new in
                if new {
                    ElevenLabsService.shared.stop()
                    SpeechSynthesizerService.shared.stop()
                }
            }
    }
    
    private var deckStudyWithLifecycle: some View {
        deckStudyAfterPostLessonFlagOnChange
            .onChange(of: showingCompletionView) { _, isShowing in
                if !isShowing && !showPostLayerTutorLesson {
                    postLessonPrefetched = nil
                }
            }
    }
    
    private var deckStudyWithPreLayerCover: some View {
        deckStudyWithLifecycle
            .fullScreenCover(item: $preLayerLessonRoute) { route in
                LayerStudyPreLayerLessonSheet(
                    previousLayer: route.previousLayer,
                    entryLayer: route.entryLayer,
                    onDone: { preLayerLessonRoute = nil }
                )
            }
    }
    
    private var deckStudyWithCompletionCover: some View {
        deckStudyWithPreLayerCover
            .fullScreenCover(isPresented: $showingCompletionView) {
                LayerStudyDeckCompletionSheet(
                    layer: layer,
                    placementLevelCode: placementLevelCode,
                    totalReviewed: viewModel.totalReviewed,
                    totalCorrect: viewModel.totalCorrect,
                    score: viewModel.score,
                    sessionXP: viewModel.sessionXP,
                    onContinue: {
                        showingCompletionView = false
                        onDismiss()
                    },
                    onRetry: {
                        showingCompletionView = false
                        viewModel.resetSession()
                    },
                    onPracticeCafe: { openCafeFlowFromCompletion() },
                    onRepeatLesson: { startPostLessonOnlyReplay() },
                    onStartNextLayer: onStartNextLayer,
                    onCelebrationAppear: { startPostLayerTutorPrefetchIfNeeded() }
                )
            }
    }
    
    private var deckStudyWithPostLessonCover: some View {
        deckStudyWithCompletionCover
            .fullScreenCover(isPresented: $showPostLayerTutorLesson) {
                LayerStudyPostLayerLessonSheet(
                    layer: layer,
                    prefetched: postLessonPrefetched,
                    onContinue: {
                        showPostLayerTutorLesson = false
                        if openCafeAfterPostLesson {
                            openCafeAfterPostLesson = false
                            showPostLayerCafe = true
                        }
                    },
                    onPracticeVocabulary: {
                        openCafeAfterPostLesson = false
                        showPostLayerTutorLesson = false
                        NotificationCenter.default.post(name: .switchToDecksTab, object: nil)
                        NotificationCenter.default.post(
                            name: .openCurriculumLayerInDecks,
                            object: nil,
                            userInfo: ["layerCode": layer.code]
                        )
                    },
                    onPracticeCafe: {
                        showPostLayerTutorLesson = false
                        openCafeAfterPostLesson = false
                        showPostLayerCafe = true
                    }
                )
            }
    }
    
    private var deckStudyWithSheets: some View {
        deckStudyWithPostLessonCover
            .fullScreenCover(isPresented: $showPostLayerCafe) {
                LayerStudyPostLayerCafeSheet(layer: layer) {
                    showPostLayerCafe = false
                    onDismiss()
                }
            }
    }
    
    private var deckStudyWithSheetsAndAlert: some View {
        deckStudyWithSheets
            .alert(
                viewModel.currentError?.errorDescription ?? "common.error".localized,
                isPresented: $viewModel.showError,
                presenting: viewModel.currentError
            ) { error in
                if error.canOpenSettings {
                    Button("common.settings".localized) { viewModel.openSettings() }
                    Button("common.cancel".localized, role: .cancel) { viewModel.dismissError() }
                } else {
                    if error.isRetryable {
                        Button("common.retry".localized) { viewModel.dismissError() }
                    }
                    Button("alerts.ok".localized, role: error.isRetryable ? .cancel : .none) { viewModel.dismissError() }
                }
            } message: { error in
                Text(error.recoverySuggestion ?? "common.please_try_again".localized)
            }
    }
    
    private var mainPhaseSummaryOverlay: some View {
        ZStack {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
            VStack(spacing: LayRunaTheme.Spacing.lg) {
                Text("study.main_phase_done".localized)
                    .font(LayRunaTheme.Typography.headline(18))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                Text("study.main_phase_score".localized
                    .replacingOccurrences(of: "{correct}", with: "\(viewModel.totalCorrect)")
                    .replacingOccurrences(of: "{total}", with: "\(viewModel.totalReviewed)")
                    .replacingOccurrences(of: "{percent}", with: "\(viewModel.score)"))
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                Text("study.main_phase_review_hint".localized.replacingOccurrences(of: "{count}", with: "\(viewModel.reviewQueueCount)"))
                    .font(LayRunaTheme.Typography.caption(13))
                    .foregroundColor(LayRunaTheme.Purple.textMuted)
                    .multilineTextAlignment(.center)
                Button(action: { viewModel.startReviewPhase() }) {
                    Text("study.review_cards_button".localized.replacingOccurrences(of: "{count}", with: "\(viewModel.reviewQueueCount)"))
                        .font(LayRunaTheme.Typography.body(15))
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(LayRunaTheme.Purple.primary))
                }
                Button(action: { viewModel.skipReviewAndComplete() }) {
                    HStack {
                        Image(systemName: "cup.and.saucer.fill")
                        Text("complete.practice_cafe".localized)
                    }
                    .font(LayRunaTheme.Typography.body(15))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Capsule().stroke(LayRunaTheme.Purple.primary, lineWidth: 2))
                }
                .padding(.top, 4)
            }
            .padding(LayRunaTheme.Spacing.xl)
            .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg).fill(LayRunaTheme.Purple.surface))
            .padding(.horizontal, 32)
        }
    }
    
    // MARK: - Nav Bar
    
    private var navBar: some View {
        HStack {
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(LayRunaTheme.Typography.headline(18))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(LayRunaTheme.Purple.surface))
            }
            
            Spacer()
            
            VStack(spacing: 2) {
                Text("decks.layer".localized(with: ["layer": layer.code.uppercased()]))
                    .font(LayRunaTheme.Typography.mono(12))
                    .foregroundColor(LayRunaTheme.Purple.primary)
                
                Text(layer.name)
                    .font(LayRunaTheme.Typography.headline(14))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }
            
            Spacer()
            
            VStack(spacing: 2) {
                Text("\(viewModel.score)%")
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(viewModel.score >= 90 ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.textPrimary)
                
                Text(viewModel.cardCountDisplay)
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
        }
        .padding(.horizontal, LayRunaTheme.Spacing.md)
        .padding(.top, LayRunaTheme.Spacing.md)
    }
    
    // MARK: - Progress Bar
    
    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(LayRunaTheme.Purple.textMuted.opacity(0.25))
                
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Gold.primary],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: geo.size.width * viewModel.progress)
            }
        }
        .frame(height: 4)
    }
    
    // MARK: - Compact Tutor
    
    private var compactTutor: some View {
        HStack(spacing: 12) {
            Text(tutorEmoji)
                .font(LayRunaTheme.Typography.title(28))
            
            Text(viewModel.tutorMessage)
                .font(LayRunaTheme.Typography.body(14))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .lineLimit(2)
            
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(LayRunaTheme.Purple.surface)
        )
    }
    
    private var tutorEmoji: String {
        switch viewModel.tutorMood {
        case .happy: return "😊"
        case .encouraging: return "💪"
        case .thinking: return "🤔"
        case .listening: return "👂"
        case .concerned: return "😅"
        case .neutral: return "🙂"
        }
    }
    
    // MARK: - Flashcard View
    
    private func flashcardView(card: LayerFlashcard) -> some View {
        ZStack {
            cardFront(card: card)
                .opacity(isFlipped ? 0 : 1)
                .rotation3DEffect(
                    .degrees(isFlipped ? 180 : 0),
                    axis: (x: 0, y: 1, z: 0)
                )
            
            cardBack(card: card)
                .opacity(isFlipped ? 1 : 0)
                .rotation3DEffect(
                    .degrees(isFlipped ? 0 : -180),
                    axis: (x: 0, y: 1, z: 0)
                )
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: isFlipped)
    }
    
    // MARK: - Card Front
    
    private func cardFront(card: LayerFlashcard) -> some View {
        VStack(spacing: 20) {
            Spacer().frame(height: 10)
            
            Text(card.promptText)
                .font(.system(size: dynamicFontSize(for: card.promptText), weight: .bold))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)  // ✅ Ensure full width for perfect centering
                .padding(.horizontal, 24)    // ✅ Increased padding for better spacing
                .minimumScaleFactor(0.5)  // Allow text to shrink if needed
                .lineLimit(4)
            
            Spacer().frame(height: 10)
            
            // Microphone button
            VStack(spacing: 8) {
                Button {
                    if viewModel.state == .recording {
                        viewModel.stopRecording()
                    } else {
                        viewModel.startRecording()
                    }
                } label: {
                    ZStack {
                        // Pulse animation when recording
                        if viewModel.state == .recording {
                            Circle()
                                .fill(Color.red.opacity(0.3))
                                .frame(width: 80, height: 80)
                                .scaleEffect(pulseAnimation ? 1.3 : 1.0)
                                .opacity(pulseAnimation ? 0 : 0.5)
                                .animation(
                                    .easeInOut(duration: 1.0).repeatForever(autoreverses: false),
                                    value: pulseAnimation
                                )
                        }
                        
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: viewModel.state == .recording
                                        ? [Color.red, Color.red]
                                        : [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 64, height: 64)
                            .shadow(color: (viewModel.state == .recording ? Color.red : LayRunaTheme.Purple.primary).opacity(0.4), radius: 12)
                        
                        if viewModel.state == .evaluating {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: LayRunaTheme.Purple.primary))
                        } else {
                            Image(systemName: viewModel.state == .recording ? "stop.fill" : "mic.fill")
                                .font(LayRunaTheme.Typography.title(24))
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        }
                    }
                }
                .disabled(viewModel.state == .evaluating)
                .accessibilityLabel(viewModel.state == .recording ? "study.recording_tap_to_stop".localized : "study.speak_answer".localized)
                .accessibilityHint(viewModel.state == .recording ? "accessibility.tap_to_stop".localized : "accessibility.tap_to_speak".localized)
                .minTouchTarget()
                .onAppear { pulseAnimation = true }
                
                Text(viewModel.state == .recording ? "study.recording_tap_to_stop".localized : "study.speak_answer".localized)
                    .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Gold.primary)
                
                // Bonus XP hint (min 12pt for readability)
                if !viewModel.spokeBeforeFlip {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(LayRunaTheme.Typography.caption(12))
                        Text("study.xp_bonus".localized)
                            .font(LayRunaTheme.Typography.caption(12))
                    }
                    .foregroundColor(LayRunaTheme.Gold.primary.opacity(0.85))
                }
            }
            
            // Pronunciation result
            if viewModel.spokeBeforeFlip && !viewModel.recognizedText.isEmpty {
                pronunciationResultBadge
            }
            
            Spacer().frame(height: 10)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 320)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(LayRunaTheme.Purple.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(LayRunaTheme.Purple.primary.opacity(0.4), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Card Back
    
    private func cardBack(card: LayerFlashcard) -> some View {
        VStack(spacing: 0) {
            // Top section: Flag + Answer text (flexible spacing)
            VStack(spacing: 8) {
                Spacer()
                
                Text(targetLanguageFlag)
                    .font(.system(size: 40))
                    .padding(.top, 8)
                
                Text(card.answerText)
                    .font(.system(size: dynamicAnswerFontSize(for: card.answerText), weight: .bold))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .minimumScaleFactor(0.5)
                    .lineLimit(4)
                
                Spacer()
            }
            .frame(maxHeight: .infinity)
            
            // Bottom section: Pronunciation bubble + Try Again (fixed spacing from bottom)
            VStack(spacing: 10) {
                // "What I heard" bubble - shows transcription + score (only if user spoke)
                if !viewModel.recognizedText.isEmpty && viewModel.pronunciationScore > 0 {
                    VStack(spacing: 6) {
                        // "You said:" with transcription
                        HStack(spacing: 6) {
                            Text("👂")
                                .font(LayRunaTheme.Typography.body(14))
                            
                            Text("study.you_said".localized)
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                            +
                            Text(" \"\(viewModel.recognizedText)\"")
                                .font(LayRunaTheme.Typography.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        }
                        .lineLimit(1)
                        
                        // Score dots + percentage + checkmark
                        HStack(spacing: 6) {
                            // Score dots
                            HStack(spacing: 3) {
                                ForEach(0..<5) { index in
                                    Circle()
                                        .fill(index < Int(viewModel.pronunciationScore * 5)
                                            ? LayRunaTheme.Gold.primary
                                            : LayRunaTheme.Purple.textMuted.opacity(0.4))
                                        .frame(width: 6, height: 6)
                                }
                            }
                            
                            Text("study.percent_match".localized(with: ["percent": "\(Int(viewModel.pronunciationScore * 100))"]))
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(viewModel.pronunciationScore >= 0.7 ? LayRunaTheme.Gold.primary : LayRunaTheme.Purple.textSecondary)
                            
                            if viewModel.pronunciationScore >= 0.7 {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(LayRunaTheme.Purple.success)
                                    .font(LayRunaTheme.Typography.caption(12))
                            } else {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(LayRunaTheme.Purple.warning)
                                    .font(LayRunaTheme.Typography.caption(12))
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(LayRunaTheme.Purple.surfaceLight)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(
                                        viewModel.pronunciationScore >= 0.7
                                            ? LayRunaTheme.Gold.primary.opacity(0.3)
                                            : LayRunaTheme.Purple.primary.opacity(0.3),
                                        lineWidth: 1
                                    )
                            )
                    )
                    .padding(.horizontal, 20)
                }
                
                // Try Again button (fixed position from bottom)
                Button {
                    // Flip back to front to retry pronunciation
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                        isFlipped = false
                    }
                    // Reset pronunciation tracking
                    viewModel.resetPronunciationForRetry()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "mic.fill")
                            .font(LayRunaTheme.Typography.body(14))
                        Text(viewModel.pronunciationScore >= 0.7 ? "study.practice_again".localized : "common.try_again".localized)
                            .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                    }
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(LayRunaTheme.Purple.primary.opacity(0.2))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(LayRunaTheme.Purple.primary.opacity(0.4), lineWidth: 1)
                            )
                    )
                }
                .padding(.horizontal, 20)
                
                // Optional tip (only if exists)
                if let tip = card.tip {
                    Button {
                        viewModel.showTip.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(LayRunaTheme.Typography.caption(12))
                            Text(viewModel.showTip ? tip : "Tip")
                                .font(LayRunaTheme.Typography.caption(12))
                                .lineLimit(viewModel.showTip ? 3 : 1)
                        }
                        .foregroundColor(LayRunaTheme.Gold.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.yellow.opacity(0.1))
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                }
            }
            .padding(.bottom, 16)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .frame(height: 320)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(LayRunaTheme.Purple.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(LayRunaTheme.Purple.primary.opacity(0.4), lineWidth: 2)
                )
        )
    }
    
    private var targetLanguageFlag: String {
        let langCode = UserSession.shared.targetLanguageShortCode
        switch langCode {
        case "es": return "🇪🇸"
        case "fr": return "🇫🇷"
        case "de": return "🇩🇪"
        case "it": return "🇮🇹"
        case "pt": return "🇵🇹"
        case "ca": return "🏴"
        case "ja": return "🇯🇵"
        case "ko": return "🇰🇷"
        case "zh": return "🇨🇳"
        default: return "🌍"
        }
    }
    
    // MARK: - See Answer Button
    
    private var seeAnswerButton: some View {
        Button {
            viewModel.revealAnswer()
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                isFlipped = true
            }
        } label: {
            HStack {
                Image(systemName: "eye.fill")
                    .font(LayRunaTheme.Typography.title(20))
                Text("study.see_answer".localized)
                    .font(LayRunaTheme.Typography.headline(18))
                    .fontWeight(.bold)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .background(
                LinearGradient(
                    colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .cornerRadius(16)
            .shadow(color: LayRunaTheme.Purple.primary.opacity(0.4), radius: 12)
        }
    }
    
    // MARK: - Compact Grading
    
    private var compactGradingSection: some View {
        VStack(spacing: 16) {
            Text("study.how_feel".localized)
                .font(LayRunaTheme.Typography.body(15))
                .fontWeight(.semibold)
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
            
            HStack(spacing: 12) {
                Button {
                    gradeCard(.again)
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "xmark.circle.fill")
                            .font(LayRunaTheme.Typography.title(24))
                            .foregroundColor(LayRunaTheme.Purple.error)
                        
                        Text("study.hard".localized)
                            .font(LayRunaTheme.Typography.body(14))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 80)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.red.opacity(0.2))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.red.opacity(0.4), lineWidth: 1)
                            )
                    )
                }
                .accessibilityLabel("study.hard".localized)
                .accessibilityHint("accessibility.mark_hard".localized)
                
                Button {
                    gradeCard(.good)
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(LayRunaTheme.Typography.title(24))
                            .foregroundColor(.green)
                        
                        Text("study.good".localized)
                            .font(LayRunaTheme.Typography.body(14))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 80)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.green.opacity(0.2))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.green.opacity(0.4), lineWidth: 1)
                            )
                    )
                }
                .accessibilityLabel("study.good".localized)
                .accessibilityHint("accessibility.mark_good".localized)
                
                Button {
                    gradeCard(.easy)
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "star.fill")
                            .font(LayRunaTheme.Typography.title(24))
                            .foregroundColor(LayRunaTheme.Purple.primary)
                        
                        Text("study.easy".localized)
                            .font(LayRunaTheme.Typography.body(14))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 80)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.blue.opacity(0.2))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.blue.opacity(0.4), lineWidth: 1)
                            )
                    )
                }
                .accessibilityLabel("study.easy".localized)
                .accessibilityHint("accessibility.mark_easy".localized)
            }
            
            // Listen Again button (moved below grading buttons)
            Button {
                viewModel.speakAnswer()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise")
                        .font(LayRunaTheme.Typography.body(16))
                    Text("study.listen_again".localized)
                        .font(LayRunaTheme.Typography.body(16))
                        .fontWeight(.semibold)
                }
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LayRunaTheme.Gold.primary.opacity(0.3))
                )
            }
            
            HStack(spacing: 4) {
                Image(systemName: "bolt.fill")
                    .foregroundColor(LayRunaTheme.Gold.primary)
                Text("study.session_xp".localized(with: ["xp": "\(viewModel.sessionXP)"]))
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Gold.primary)
            }
        }
    }
    
    private func gradeCard(_ grade: SRSGrade) {
        viewModel.gradeCard(grade)
        withAnimation(.easeInOut(duration: 0.2)) {
            isFlipped = false
        }
    }
    
    // MARK: - Pronunciation Result Badge
    
    private var pronunciationResultBadge: some View {
        HStack(spacing: 8) {
            // Score indicator
            HStack(spacing: 3) {
                ForEach(0..<5) { index in
                    Circle()
                        .fill(index < Int(viewModel.pronunciationScore * 5)
                            ? LayRunaTheme.Gold.primary
                            : LayRunaTheme.Purple.textMuted.opacity(0.4))
                        .frame(width: 6, height: 6)
                }
            }
            
            Text("study.percent_match".localized(with: ["percent": "\(Int(viewModel.pronunciationScore * 100))"]))
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(viewModel.pronunciationScore >= 0.7 ? LayRunaTheme.Gold.primary : LayRunaTheme.Purple.textSecondary)
            
            if viewModel.pronunciationScore >= 0.7 {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .font(LayRunaTheme.Typography.body(14))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(LayRunaTheme.Purple.surface)
        )
    }
    
    // MARK: - Helper Functions
    
    /// Dynamic font size based on text length (for question/prompt side)
    private func dynamicFontSize(for text: String) -> CGFloat {
        let length = text.count
        
        if length <= 15 {
            return 32  // Short phrases: "Hello"
        } else if length <= 30 {
            return 28  // Medium phrases: "Good morning"
        } else if length <= 50 {
            return 24  // Long phrases: "This is for me and this is for you"
        } else {
            return 20  // Very long phrases
        }
    }
    
    /// Dynamic font size for answer (slightly larger since it's what they're learning)
    private func dynamicAnswerFontSize(for text: String) -> CGFloat {
        let length = text.count
        
        if length <= 15 {
            return 36  // Short answers: "Hola"
        } else if length <= 30 {
            return 30  // Medium answers: "Buenos días"
        } else if length <= 50 {
            return 26  // Long answers: "¿Dónde está mi tarjeta?"
        } else {
            return 22  // Very long answers
        }
    }
    
    // MARK: - Tutor Lesson Mode
    
    private func startPostLayerTutorPrefetchIfNeeded() {
        guard TutorLessonEligibility.shouldShowPostLayerLesson(
            layer: layer,
            sessionScore: viewModel.score,
            isPracticeMode: isPracticeMode
        ) else { return }
        
        Task {
            let payload = await TutorLessonPrefetch.preparePostLayer(completedLayer: layer)
            await MainActor.run {
                postLessonPrefetched = payload
            }
        }
    }

    private func openCafeFlowFromCompletion() {
        // User explicitly tapped "Practice in Café" from completion screen.
        // Do not interpose classroom lesson here; lesson replay is available via the dedicated button.
        openCafeAfterPostLesson = false
        showingCompletionView = false
        showPostLayerCafe = true
    }

    private func startPostLessonOnlyReplay() {
        openCafeAfterPostLesson = false
        if postLessonPrefetched != nil {
            showPostLayerTutorLesson = true
            return
        }
        Task {
            let payload = await TutorLessonPrefetch.preparePostLayer(completedLayer: layer)
            await MainActor.run {
                postLessonPrefetched = payload
                showPostLayerTutorLesson = true
            }
        }
    }
}
