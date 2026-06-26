// TutorLessonView.swift
// LayRuna — Classroom-style tutor lesson (avatar, teaching beats, timed questions).

import SwiftUI
import Combine

struct TutorLessonView: View {
    /// We apply explicit horizontal padding to the main regions (top bar, step/progress, cards, bottom buttons)
    /// so fullScreenCover/safe-area edge cases can't leave content flush to the screen.
    private let lessonHorizontalMargin: CGFloat = 0
    /// Keeps line length comfortable on large phones / iPad (centered).
    private let lessonContentMaxWidth: CGFloat = 560
    
    @ObservedObject var viewModel: TutorLessonViewModel
    @ObservedObject private var elevenLabs = ElevenLabsService.shared
    @ObservedObject private var tts = SpeechSynthesizerService.shared
    
    let onContinue: () -> Void
    /// Primary path after lesson: open Decks / flashcards for this layer.
    let onPracticeVocabulary: (() -> Void)?
    let onPracticeCafe: (() -> Void)?
    /// When set, shows a clearly-labeled skip pill in the top bar (e.g. the auto-presented
    /// pre-layer recap, which the user may want to bypass and go straight to flashcards).
    let skipButtonTitle: String?

    @State private var avatarMood: TutorAvatarMood = .listening
    @State private var audioLevel: CGFloat = 0
    @State private var audioTimer: Timer?
    @State private var avatarSpeaking: Bool = false
    @State private var loadingDotCount = 0

    init(
        viewModel: TutorLessonViewModel,
        onContinue: @escaping () -> Void,
        onPracticeVocabulary: (() -> Void)? = nil,
        onPracticeCafe: (() -> Void)? = nil,
        skipButtonTitle: String? = nil
    ) {
        self.viewModel = viewModel
        self.onContinue = onContinue
        self.onPracticeVocabulary = onPracticeVocabulary
        self.onPracticeCafe = onPracticeCafe
        self.skipButtonTitle = skipButtonTitle
    }
    
    private var isSpeaking: Bool {
        elevenLabs.isSpeaking || tts.isSpeaking
    }
    
    var body: some View {
        ZStack {
            AmbientBackgroundView(theme: .purple)
            
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, LayRunaTheme.Spacing.md)
                
                progressBar
                    .padding(.horizontal, LayRunaTheme.Spacing.md)
                    .padding(.bottom, LayRunaTheme.Spacing.md)
                
                avatarSection
                
                Group {
                    switch viewModel.flowPhase {
                    case .loading:
                        loadingPanel
                    case .playingInstruction, .instructionContinue:
                        instructionScroll
                    case .questionCountdown, .questionFeedback:
                        questionPanel
                    case .vocabularyRecap:
                        vocabularyRecapPanel
                    case .finished:
                        lessonEndedEarlyPanel
                    }
                }
                .frame(maxHeight: .infinity)
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                
                bottomButtons
                    .padding(.horizontal, LayRunaTheme.Spacing.md)
                    .padding(.top, LayRunaTheme.Spacing.sm)
                    .padding(.bottom, LayRunaTheme.Spacing.xl)
            }
            // Pad the column first so maxWidth expansion cannot squeeze text against the physical screen edge.
            .padding(.horizontal, lessonHorizontalMargin)
            .frame(maxWidth: lessonContentMaxWidth)
            .frame(maxWidth: .infinity)
            // Extra inset inside the safe area so “Step n of m” and long titles clear the curved edges.
            .safeAreaPadding(.horizontal, 0)
            // fullScreenCover roots can lay out tight to the window edge; reserve space below status bar / Dynamic Island.
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: LayRunaTheme.Spacing.lg)
            }
        }
        .onAppear {
            // Prevent overlapping voices when entering from Café or prior screens.
            ElevenLabsService.shared.stop()
            SpeechSynthesizerService.shared.stop()
            viewModel.markSeenImmediately()
            avatarMood = .listening
            avatarSpeaking = isSpeaking
            Task {
                await viewModel.runLesson()
            }
        }
        .onDisappear {
            audioTimer?.invalidate()
            audioTimer = nil
            viewModel.stopPlayback()
        }
        .onChange(of: isSpeaking) { _, speaking in
            avatarSpeaking = speaking
            if speaking {
                avatarMood = .listening
                audioTimer?.invalidate()
                audioTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { _ in
                    Task { @MainActor in
                        withAnimation(.easeInOut(duration: 0.12)) {
                            audioLevel = CGFloat.random(in: 0.38...0.78)
                        }
                    }
                }
            } else {
                audioTimer?.invalidate()
                audioTimer = nil
                audioLevel = 0
                if viewModel.flowPhase == .finished || viewModel.flowPhase == .vocabularyRecap {
                    avatarMood = .happy
                }
            }
        }
        .onChange(of: viewModel.flowPhase) { _, newPhase in
            if newPhase == .loading {
                loadingDotCount = 0
            }
            if newPhase == .vocabularyRecap {
                avatarMood = .happy
            }
        }
        .onReceive(Timer.publish(every: 0.45, on: .main, in: .common).autoconnect()) { _ in
            guard viewModel.flowPhase == .loading else { return }
            loadingDotCount = (loadingDotCount + 1) % 4
        }
    }

    private var loadingPanel: some View {
        VStack(spacing: LayRunaTheme.Spacing.md) {
            ZStack {
                Circle()
                    .fill(LayRunaTheme.Purple.primary.opacity(0.14))
                    .frame(width: 84, height: 84)
                Image(systemName: "sparkles")
                    .font(LayRunaTheme.Typography.title(28))
                    .foregroundColor(LayRunaTheme.Purple.primary)
            }

            Text("Loading your personalized lesson\(String(repeating: ".", count: loadingDotCount))")
                .font(LayRunaTheme.Typography.headline(18))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            Text("This can take a few seconds while we prepare your next classroom step.")
                .font(LayRunaTheme.Typography.body(14))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, LayRunaTheme.Spacing.lg)
        .padding(.vertical, LayRunaTheme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LayRunaTheme.Purple.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(LayRunaTheme.Purple.primary.opacity(0.12), lineWidth: 1)
        )
        .padding(.top, LayRunaTheme.Spacing.sm)
        .padding(.bottom, LayRunaTheme.Spacing.md)
    }
    
    private var progressBar: some View {
        let segmentCount = viewModel.segments.count
        let total = max(segmentCount + 1, 1)
        let step: Int = {
            if viewModel.flowPhase == .vocabularyRecap {
                return segmentCount + 1
            }
            return min(viewModel.stepIndex + 1, max(segmentCount, 1))
        }()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: LayRunaTheme.Spacing.sm) {
                Text(viewModel.lessonTitle)
                    .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.78)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                    .fixedSize(horizontal: false, vertical: true)
                Text("tutor.lesson.classroom.step_progress".localized(with: [
                    "current": "\(step)",
                    "total": "\(total)"
                ]))
                .font(LayRunaTheme.Typography.caption(13))
                .fontWeight(.medium)
                .foregroundColor(LayRunaTheme.Purple.textMuted)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: true, vertical: true)
                .frame(alignment: .trailing)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(LayRunaTheme.Purple.surface)
                    Capsule()
                        .fill(LayRunaTheme.Purple.primary)
                        .frame(width: max(0, geo.size.width * CGFloat(step) / CGFloat(total)))
                }
            }
            .frame(height: 6)
        }
    }
    
    private var instructionScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
                Text(viewModel.attributedInstruction)
                    .font(LayRunaTheme.Typography.body(17))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                if !viewModel.instructionBaseTranslation.isEmpty {
                    Rectangle()
                        .fill(LayRunaTheme.Purple.textMuted.opacity(0.25))
                        .frame(height: 1)
                        .padding(.vertical, LayRunaTheme.Spacing.xs)
                    Text(viewModel.instructionBaseTranslation)
                        .font(LayRunaTheme.Typography.body(15))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(LayRunaTheme.Spacing.lg)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LayRunaTheme.Purple.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(LayRunaTheme.Purple.primary.opacity(0.1), lineWidth: 1)
            )
            .padding(.top, LayRunaTheme.Spacing.sm)
            .padding(.bottom, LayRunaTheme.Spacing.md)
        }
        .scrollIndicators(.visible)
    }
    
    private var questionPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
                if viewModel.flowPhase == .questionCountdown {
                    HStack {
                        Image(systemName: "clock.fill")
                            .foregroundColor(LayRunaTheme.Purple.primary)
                        Text("tutor.lesson.classroom.time_left".localized(with: ["seconds": "\(viewModel.timeRemaining)"]))
                            .font(LayRunaTheme.Typography.headline(16))
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        Spacer()
                    }
                }
                
                Text(viewModel.currentPrompt)
                    .font(LayRunaTheme.Typography.body(17))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(5)
                
                ForEach(Array(viewModel.currentOptions.enumerated()), id: \.offset) { idx, option in
                    optionButton(index: idx, label: option)
                }
                
                if viewModel.flowPhase == .questionFeedback {
                    feedbackBlock
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(LayRunaTheme.Spacing.lg)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LayRunaTheme.Purple.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(LayRunaTheme.Purple.primary.opacity(0.1), lineWidth: 1)
            )
            .padding(.top, LayRunaTheme.Spacing.sm)
            .padding(.bottom, LayRunaTheme.Spacing.md)
        }
        .scrollIndicators(.visible)
    }
    
    private func optionButton(index: Int, label: String) -> some View {
        let locked = viewModel.flowPhase == .questionFeedback
        let selected = viewModel.selectedOptionIndex == index
        let correctIdx = viewModel.correctIndexForCurrentStep()
        let isCorrectOption = correctIdx == index
        
        let border: Color = {
            if locked {
                if isCorrectOption { return LayRunaTheme.Purple.success }
                if selected && !isCorrectOption { return LayRunaTheme.Purple.error }
            } else if selected {
                return LayRunaTheme.Purple.primary
            }
            return LayRunaTheme.Purple.textMuted.opacity(0.35)
        }()
        let bg: Color = {
            if locked {
                if isCorrectOption { return LayRunaTheme.Purple.success.opacity(0.15) }
                if selected && !isCorrectOption { return LayRunaTheme.Purple.error.opacity(0.12) }
            } else if selected {
                return LayRunaTheme.Purple.primary.opacity(0.12)
            }
            return LayRunaTheme.Purple.surface.opacity(0.5)
        }()
        
        let letter = index < 26
            ? String(UnicodeScalar(65 + index)!)
            : "\(index + 1)"
        
        return Button {
            if !locked { viewModel.selectOption(index) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(letter)
                    .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textMuted)
                    .frame(width: 22)
                Text(label)
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(bg))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .disabled(locked)
    }
    
    private var feedbackBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let ok = viewModel.answerWasCorrect {
                Label(
                    ok ? "tutor.lesson.classroom.correct_label".localized : "tutor.lesson.classroom.incorrect_label".localized,
                    systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill"
                )
                .font(LayRunaTheme.Typography.body(15))
                .foregroundColor(ok ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.error)
            }
            if !viewModel.currentExplanation.isEmpty {
                Text(viewModel.currentExplanation)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
        }
        .padding(.top, 8)
    }
    
    private var vocabularyRecapPanel: some View {
        ScrollView {
            VStack(spacing: LayRunaTheme.Spacing.md) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 48))
                    .foregroundColor(LayRunaTheme.Purple.success)
                Text("tutor.lesson.classroom.lesson_complete".localized)
                    .font(LayRunaTheme.Typography.display(22))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .multilineTextAlignment(.center)
                Text("tutor.lesson.classroom.lesson_complete_hint".localized)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, LayRunaTheme.Spacing.md)

                vocabularyRecapList
            }
            .padding(.top, LayRunaTheme.Spacing.sm)
            .padding(.bottom, LayRunaTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity)
    }

    private var lessonEndedEarlyPanel: some View {
        ScrollView {
            VStack(spacing: LayRunaTheme.Spacing.md) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundColor(LayRunaTheme.Purple.textMuted)
                Text("tutor.lesson.classroom.lesson_ended_early".localized)
                    .font(LayRunaTheme.Typography.headline(18))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, LayRunaTheme.Spacing.lg)
            .padding(.bottom, LayRunaTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity)
    }

    private var vocabularyRecapList: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text("tutor.lesson.classroom.vocabulary_recap_heading".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)

            if viewModel.lessonVocabularyRecap.isEmpty {
                Text("tutor.lesson.classroom.vocabulary_empty".localized)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            } else {
                ForEach(Array(viewModel.lessonVocabularyRecap.enumerated()), id: \.element.id) { index, card in
                    HStack(alignment: .center, spacing: 10) {
                        Text("\(index + 1).")
                            .font(LayRunaTheme.Typography.body(14))
                            .fontWeight(.semibold)
                            .foregroundColor(LayRunaTheme.Purple.textMuted)
                            .frame(width: 28, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(card.targetText.uppercased())
                                .font(LayRunaTheme.Typography.body(16))
                                .fontWeight(.bold)
                                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                            Text(card.baseText)
                                .font(LayRunaTheme.Typography.body(14))
                                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Button {
                            viewModel.speakVocabularyWord(card.targetText)
                        } label: {
                            Text("tutor.lesson.classroom.listen".localized)
                                .font(LayRunaTheme.Typography.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(LayRunaTheme.Purple.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .stroke(LayRunaTheme.Purple.primary, lineWidth: 1.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LayRunaTheme.Purple.surface)
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, LayRunaTheme.Spacing.md)
    }
    
    private var bottomButtons: some View {
        VStack(spacing: 10) {
            switch viewModel.flowPhase {
            case .playingInstruction:
                Button {
                    viewModel.skipInstructionAudio()
                } label: {
                    Text("tutor.lesson.classroom.skip_audio".localized)
                        .font(LayRunaTheme.Typography.body(15))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Capsule().fill(LayRunaTheme.Purple.surface))
                }
            case .instructionContinue:
                Button {
                    Task { await viewModel.continueFromInstruction() }
                } label: {
                    Text("tutor.lesson.classroom.next_beat".localized)
                        .font(LayRunaTheme.Typography.headline(16))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Capsule().fill(LayRunaTheme.Purple.primary))
                }
            case .questionFeedback:
                Button {
                    Task { await viewModel.continueFromQuestionFeedback() }
                } label: {
                    Text("tutor.lesson.continue".localized)
                        .font(LayRunaTheme.Typography.headline(16))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Capsule().fill(LayRunaTheme.Purple.primary))
                }
            case .vocabularyRecap:
                if let onPracticeVocabulary {
                    Button {
                        viewModel.stopPlayback()
                        onPracticeVocabulary()
                    } label: {
                        Text("tutor.lesson.classroom.practice_vocabulary".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(Capsule().fill(LayRunaTheme.Purple.primary))
                    }
                } else {
                    Button {
                        viewModel.stopPlayback()
                        onContinue()
                    } label: {
                        Text("tutor.lesson.continue".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(Capsule().fill(LayRunaTheme.Purple.primary))
                    }
                }
                if let onPracticeCafe {
                    Button {
                        viewModel.stopPlayback()
                        onPracticeCafe()
                    } label: {
                        Text("complete.practice_cafe".localized)
                            .font(LayRunaTheme.Typography.body(15))
                            .fontWeight(.semibold)
                            .foregroundColor(LayRunaTheme.Purple.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Capsule().stroke(LayRunaTheme.Purple.primary, lineWidth: 2))
                    }
                }
            case .finished:
                Button {
                    onContinue()
                } label: {
                    Text("tutor.lesson.continue".localized)
                        .font(LayRunaTheme.Typography.headline(16))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Capsule().fill(LayRunaTheme.Purple.primary))
                }
            case .loading:
                EmptyView()
            case .questionCountdown:
                EmptyView()
            }

            Button {
                viewModel.stopPlayback()
                onContinue()
            } label: {
                Text("tutor.lesson.exit".localized)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
        }
    }
    
    private var topBar: some View {
        ZStack {
            HStack {
                Button {
                    viewModel.stopPlayback()
                    onContinue()
                } label: {
                    Image(systemName: "xmark")
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(LayRunaTheme.Purple.surface))
                }
                .accessibilityLabel("tutor.lesson.dismiss".localized)
                Spacer(minLength: 0)
                if let skipTitle = skipButtonTitle {
                    Button {
                        viewModel.stopPlayback()
                        onContinue()
                    } label: {
                        Text(skipTitle)
                            .font(LayRunaTheme.Typography.headline(15))
                            .fontWeight(.semibold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                            .padding(.horizontal, LayRunaTheme.Spacing.md)
                            .frame(height: 44)
                            .background(Capsule().fill(LayRunaTheme.Purple.surface))
                    }
                    .accessibilityLabel(skipTitle)
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            Text("tutor.lesson.title".localized)
                .font(LayRunaTheme.Typography.headline(16))
                .fontWeight(.semibold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 50)
        }
        .padding(.top, LayRunaTheme.Spacing.xs)
        .padding(.bottom, LayRunaTheme.Spacing.xs)
    }
    
    private var avatarSection: some View {
        ZStack {
            lessonBackground
            
            LayRunaSceneKitAvatarView(
                avatarId: LayRunaTutorAvatarLibrary.avatar(forPersonality: UserSession.shared.activeTutor.id)?.id ?? "sofia",
                isSpeaking: $avatarSpeaking,
                mood: $avatarMood,
                audioLevel: audioLevel
            )
            .frame(height: 200)
            .allowsHitTesting(false)
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg))
        .overlay(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .stroke(LayRunaTheme.Purple.textMuted.opacity(0.35), lineWidth: 2)
        )
        .padding(.bottom, LayRunaTheme.Spacing.md)
    }

    @ViewBuilder
    private var lessonBackground: some View {
        if let _ = UIImage(named: "classroom_background") {
            Image("classroom_background")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .scaleEffect(1.03)
                .overlay(
                    LinearGradient(
                        colors: [LayRunaTheme.Purple.background.opacity(0.32), LayRunaTheme.Purple.background.opacity(0.58)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        } else if let _ = UIImage(named: "cafe_background") {
            Image("cafe_background")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .overlay(
                    LinearGradient(
                        colors: [LayRunaTheme.Purple.background.opacity(0.45), LayRunaTheme.Purple.background.opacity(0.72)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        } else {
            AmbientBackgroundView(theme: .purple)
        }
    }
}
