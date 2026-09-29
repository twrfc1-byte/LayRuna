// LayRunaCafeView.swift
// LayRuna - Practice Café View
// IMPROVED JAN 5: Café background, tighter avatar crop, full conversation history, larger text bubble
// LOCALIZED: All user-facing strings now use .localized
// ADDED FEB 1: Sentence Builder feature with custom word translation

import SwiftUI
import UIKit
import AVFoundation

struct LayRunaCafeView: View {
    @Environment(\.dismiss) var dismiss
    @StateObject private var viewModel = LayRunaCafeViewModel()
    @ObservedObject private var elevenLabs = ElevenLabsService.shared
    @ObservedObject private var userSession = UserSession.shared
    
    // Can initialize with either a Deck or Layer
    var deck: Deck?
    var layer: Layer?
    var onClose: (() -> Void)?
    
    @State private var avatarMood: TutorAvatarMood = .neutral
    @State private var audioLevel: CGFloat = 0
    @State private var audioTimer: Timer?
    @State private var showTranslation: Bool = false
    @State private var showVocabTray: Bool = false
    @State private var translatedText: String? = nil
    @State private var isTranslating: Bool = false
    /// When true, compress the avatar strip so the sentence builder stays visible above the keyboard.
    @State private var keyboardVisible: Bool = false
    /// Explicit bottom inset (pts) so the composer sits above the keyboard — safeAreaInset alone often fails with nested ScrollViews.
    @State private var keyboardBottomInset: CGFloat = 0
    @FocusState private var sentenceFieldFocused: Bool
    @State private var showSentenceBuilder: Bool = false
    
    /// True when audio is actually emitting from the speech engine.
    private var isTutorActuallySpeaking: Bool {
        elevenLabs.isSpeaking
    }
    
    private var avatarSectionHeight: CGFloat {
        keyboardVisible ? 120 : 200
    }
    
    /// Sentence builder: compact like the original; shrinks further once a translation exists so chat + translation stay visible.
    private var hasSentenceTranslation: Bool {
        viewModel.sentenceBuilderTranslation != nil
    }
    
    private var editorMinHeight: CGFloat {
        hasSentenceTranslation ? 72 : 88
    }
    
    private var editorMaxHeight: CGFloat {
        if hasSentenceTranslation {
            return keyboardVisible ? 96 : 112
        }
        return keyboardVisible ? 120 : 140
    }

    private var activeLayerLabel: String {
        "cafe.active_layer".localized(with: ["layer": (viewModel.currentLayerCode ?? "1a").uppercased()])
    }
    
    /// Translation preview: scrollable; smaller cap when keyboard is up so conversation stays readable.
    private var translationBoxMinHeight: CGFloat { 72 }
    private var translationBoxMaxHeight: CGFloat {
        keyboardVisible ? 140 : 200
    }
    
    /// Max height for the whole composer strip (hint + field + translation + mic). Keep this tighter so
    /// the conversation area gets more room while text inputs remain scrollable/dynamic.
    private var composerMaxHeight: CGFloat {
        keyboardVisible ? 250 : 280
    }
    
    // Initialize with a Deck (backwards compatible)
    init(deck: Deck? = nil, onClose: (() -> Void)? = nil) {
        self.deck = deck
        self.layer = nil
        self.onClose = onClose
    }
    
    // Initialize with a Layer (preferred)
    init(layer: Layer, onClose: (() -> Void)? = nil) {
        self.deck = nil
        self.layer = layer
        self.onClose = onClose
    }
    
    var body: some View {
        // LOCK CHECK: Show locked view if café not unlocked (a layer's Café opens at 90% on its deck)
        if !CafeLockHelper.isCafeUnlocked || !isLayerCafeOpen {
            lockedView
        } else {
            cafeContent
        }
    }
    
    /// Lesson → Deck → Café: when opened for a specific layer, its deck must be at 90%.
    private var isLayerCafeOpen: Bool {
        guard let layer else { return true }
        return CafeLockHelper.isCafeUnlocked(for: layer.code)
    }

    // MARK: - Locked View
    
    private var lockedView: some View {
        VStack(spacing: 24) {
            Spacer()
            
            // Lock icon
            ZStack {
                Circle()
                    .fill(Color.gray.opacity(0.2))
                    .frame(width: 120, height: 120)
                
                Image(systemName: "lock.fill")
                    .font(LayRunaTheme.Typography.title(28))
                    .foregroundColor(.gray)
            }
            
            Text("cafe.locked".localized)
                .font(LayRunaTheme.Typography.title(28))
                    .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text(isLayerCafeOpen ? CafeLockHelper.lockedMessage : CafeLockHelper.lockedMessage(for: layer?.code ?? ""))
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            
            // Progress indicator if in progress
            if let layer = CafeLockHelper.layerToComplete {
                let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
                if progress > 0 {
                    VStack(spacing: 8) {
                        ProgressView(value: progress)
                            .progressViewStyle(LinearProgressViewStyle(tint: LayRunaTheme.Purple.primary))
                            .frame(width: 200)
                        
                        Text("\(Int(progress * 100))% \("common.complete".localized)")
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                    .padding(.top, 8)
                }
            }
            
            Spacer()
            
            // Back button
            Button {
                if let onClose = onClose { onClose() } else { dismiss() }
            } label: {
                Text("cafe.back_to_study".localized)
                    .font(LayRunaTheme.Typography.body(16))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(LayRunaTheme.Purple.primary)
                    .cornerRadius(25)
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 40)
        }
        .background(
            AmbientBackgroundView(theme: .purple)
        )
    }
    
    // MARK: - Main Café Content
    
    private var cafeContent: some View {
        VStack(spacing: 0) {
            // ============ RECOVERY BANNER (network/AI/recording failures) ============
            if let message = viewModel.recoveryMessage {
                RecoveryBannerView(
                    message: message,
                    onRetry: viewModel.recoveryAllowsRetry ? { viewModel.performRecoveryRetry() } : nil,
                    onDismiss: { viewModel.dismissRecovery() },
                    supportURL: LayRunaConfig.supportURL
                )
                .zIndex(101)
            }

            // ============ TOP BAR (fixed at top, always tappable) ============
            topBar
                .frame(minHeight: 64)
                .zIndex(100)
            
            // ============ AVATAR WITH CAFÉ BACKGROUND ============
            avatarWithCafeBackground
            
            // ============ CONVERSATION HISTORY (Full, Scrollable) ============
            // layoutPriority 0: do not starve the composer — higher priority views below keep the input visible.
            conversationHistory
                .layoutPriority(0)
            
            // ============ SUGGESTION CHIPS (tutor brain) ============
            if viewModel.brainActive && !viewModel.brainSuggestions.isEmpty && !viewModel.isTyping {
                brainSuggestionChips
            }

            // ============ VOCABULARY TRAY (Collapsible) ============
            vocabularyTray
            
            // ============ INPUT (sentence builder) — height follows content up to composerMaxHeight (no empty slab). ============
            inputSection
                .layoutPriority(2)
        }
        .padding(.bottom, keyboardBottomInset)
        .background(
            AmbientBackgroundView(theme: .purple)
        )
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { notification in
            applyKeyboardNotification(notification)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
            applyKeyboardNotification(notification)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
            keyboardBottomInset = 0
        }
        .onAppear {
            if let layer = layer {
                viewModel.setupSession(with: layer)
            } else if let deck = deck {
                viewModel.setupSession(with: deck)
            } else {
                // Prefer robust auto-detection from current progress (last_completed can be stale).
                viewModel.setupSession(with: nil as Deck?)
            }
            Task { await ElevenLabsService.shared.fetchVoices() }
        }
        .onDisappear {
            audioTimer?.invalidate()
            viewModel.endSession()
            LearningProfileService.shared.refresh()
        }
        .onChange(of: isTutorActuallySpeaking) { _, speaking in
            if speaking {
                audioTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                    audioLevel = CGFloat.random(in: 0.3...0.85)
                }
            } else {
                audioTimer?.invalidate()
                audioTimer = nil
                audioLevel = 0
            }
        }
        .sheet(isPresented: $viewModel.showVocabularyProgress) {
            vocabularyProgressSheet
        }
        .sheet(isPresented: $viewModel.showSessionRecap, onDismiss: { closeCafe() }) {
            CafeSessionRecapSheet(viewModel: viewModel) {
                viewModel.showSessionRecap = false
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("common.done".localized) {
                    hideKeyboard()
                }
                .fontWeight(.semibold)
                .foregroundColor(LayRunaTheme.Purple.primary)
            }
        }
    }
    
    // MARK: - Top Bar
    
    private var topBar: some View {
        HStack {
            // EXIT BUTTON - Ensure it's tappable
            Button {
                print("🔴 Exit button tapped")
                ElevenLabsService.shared.stop()
                viewModel.endSession()
                if viewModel.userMessageCount > 0 {
                    // Show the end-of-session recap first; closing it leaves the Café.
                    viewModel.showSessionRecap = true
                } else {
                    closeCafe()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(LayRunaTheme.Purple.error)
                        .frame(width: 44, height: 44)
                    Image(systemName: "xmark")
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                }
                .contentShape(Circle())  // Ensure full circle is tappable
            }
            .buttonStyle(.plain)  // Remove any default button styling that might interfere
            
            Spacer()
            
            VStack(spacing: 2) {
                Text(viewModel.tutorName)
                    .font(LayRunaTheme.Typography.headline(17))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                Text(isTutorActuallySpeaking ? "cafe.speaking".localized : (viewModel.isRecording ? "cafe.listening".localized : "cafe.ready".localized))
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                if viewModel.brainActive && !viewModel.brainStageTitle.isEmpty {
                    brainStageChip
                } else {
                    Text(activeLayerLabel)
                        .font(LayRunaTheme.Typography.caption(11))
                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                }
                if elevenLabs.lastError != nil {
                    Text("cafe.voice_using_device".localized)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
            }
            
            Spacer()
            
            // Vocabulary progress indicator
            HStack(spacing: 4) {
                Image(systemName: viewModel.isCafeSessionComplete ? "checkmark.circle.fill" : "text.word.spacing")
                    .font(LayRunaTheme.Typography.caption(12))
                Text("cafe.words_progress".localized.replacingOccurrences(of: "{used}", with: "\(viewModel.wordsUsedThisSessionCount)").replacingOccurrences(of: "{total}", with: "\(viewModel.totalWordsCount)"))
                    .font(LayRunaTheme.Typography.mono(14))
            }
            .foregroundColor(viewModel.isCafeSessionComplete ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.textPrimary)
            .frame(width: 70)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .padding(.top, 8)
        .background(LayRunaTheme.Purple.surface)
        .contentShape(Rectangle())
    }
    
    // MARK: - Avatar with Café Background
    
    private var avatarWithCafeBackground: some View {
        ZStack {
            // Café background (BEHIND avatar)
            cafeBackgroundImage
            
            // Ready Player Me–style tutors (bundled GLB) via SceneKit + GLTFKit2
            LayRunaSceneKitAvatarView(
                avatarId: LayRunaTutorAvatarLibrary.avatar(forPersonality: UserSession.shared.activeTutor.id)?.id ?? "sofia",
                isSpeaking: Binding(
                    get: { isTutorActuallySpeaking },
                    set: { _ in }
                ),
                mood: $avatarMood,
                audioLevel: audioLevel
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            
            // Completion indicator (top-right)
            if viewModel.isCafeSessionComplete {
                VStack {
                    HStack {
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(LayRunaTheme.Typography.body(16))
                            Text("cafe.complete".localized)
                                .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                        }
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(LayRunaTheme.Purple.success)
                        .cornerRadius(20)
                        .padding(12)
                    }
                    Spacer()
                }
            }
        }
        .frame(height: avatarSectionHeight)
        .animation(.easeInOut(duration: 0.25), value: avatarSectionHeight)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(viewModel.isCafeSessionComplete ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.textMuted.opacity(0.35), lineWidth: 3)
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
    
    // Café background - light theme to match app
    @ViewBuilder
    private var cafeBackgroundImage: some View {
        if let _ = UIImage(named: "cafe_background") {
            Image("cafe_background")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(height: avatarSectionHeight)
                .blur(radius: 1.4) // subtle cinematic separation so tutor stays focal
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [LayRunaTheme.Purple.background.opacity(0.4), LayRunaTheme.Purple.background.opacity(0.7)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        } else {
            ZStack {
                LinearGradient(
                    colors: [
                        LayRunaTheme.Purple.backgroundDeep,
                        LayRunaTheme.Purple.background
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [
                        LayRunaTheme.Purple.primary.opacity(0.08),
                        Color.clear
                    ],
                    center: .topTrailing,
                    startRadius: 20,
                    endRadius: 250
                )
            }
        }
    }
    
    // MARK: - Conversation History
    
    private var conversationHistory: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(Array(viewModel.messages.enumerated()), id: \.offset) { index, message in
                        conversationBubble(message: message, index: index)
                    }
                    
                    if viewModel.isTyping {
                        HStack {
                            TypingIndicatorView()
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .id("typing")
                    }
                }
                .padding(.vertical, 12)
            }
            .frame(minHeight: 0)
            .frame(maxHeight: .infinity)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                scrollConversationToBottom(proxy: proxy)
            }
            .onChange(of: viewModel.isTyping) { _, isTyping in
                if isTyping {
                    withAnimation {
                        proxy.scrollTo("typing", anchor: .bottom)
                    }
                }
            }
            .onChange(of: keyboardVisible) { _, visible in
                if visible {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        scrollConversationToBottom(proxy: proxy)
                    }
                }
            }
            .onChange(of: sentenceFieldFocused) { _, focused in
                if focused {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        scrollConversationToBottom(proxy: proxy)
                    }
                }
            }
        }
    }
    
    private func scrollConversationToBottom(proxy: ScrollViewProxy) {
        guard !viewModel.messages.isEmpty else { return }
        let last = viewModel.messages.count - 1
        withAnimation(.easeOut(duration: 0.22)) {
            proxy.scrollTo(last, anchor: .bottom)
        }
    }
    
    // MARK: - Conversation Bubble
    
    private func conversationBubble(message: CafeMessage, index: Int) -> some View {
        HStack {
            if message.isUser {
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(message.text)
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(LayRunaTheme.Purple.primary)
                        )
                    
                    if let translation = message.translation {
                        Button {
                            // Toggle translation
                        } label: {
                            Text(translation)
                                .font(LayRunaTheme.Typography.body(14))
                                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(LayRunaTheme.Purple.surfaceLight)
                                )
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message.text)
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(LayRunaTheme.Purple.surface)
                        )
                        .onTapGesture {
                            translateMessage(message, at: index)
                        }

                    if let extras = viewModel.brainExtras[message.id] {
                        brainExtrasCards(extras)
                    }
                    
                    if let translation = message.translation {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                                .font(LayRunaTheme.Typography.caption(12))
                            Text(translation)
                                .font(LayRunaTheme.Typography.body(14))
                        }
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(LayRunaTheme.Purple.surfaceLight)
                        )
                    }
                }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .id(index)
    }
    
    // MARK: - Vocabulary Tray
    
    private var vocabularyTray: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    showVocabTray.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "text.word.spacing")
                        .font(LayRunaTheme.Typography.body(14))
                    Text("cafe.words_label".localized)
                        .font(LayRunaTheme.Typography.body(14))
                    .fontWeight(.semibold)
                    Text("(\(viewModel.wordsUsedThisSessionCount)/\(viewModel.totalWordsCount))")
                        .font(LayRunaTheme.Typography.mono(12))
                    
                    Spacer()
                    
                    Image(systemName: showVocabTray ? "chevron.down" : "chevron.up")
                        .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.semibold)
                }
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(LayRunaTheme.Purple.surface)
                .cornerRadius(10)
            }
            .padding(.horizontal, 16)
            
            if showVocabTray {
                vocabTrayWords
            }
        }
        .padding(.bottom, 0)
    }
    
    private var vocabTrayWords: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(viewModel.vocabularyWords) { word in
                    vocabWordChip(word)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
    
    private func vocabWordChip(_ word: VocabularyWord) -> some View {
        Text(word.targetText)
            .font(LayRunaTheme.Typography.caption(12))
            .foregroundColor(word.wasUsed ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(word.wasUsed ? LayRunaTheme.Purple.success.opacity(0.2) : LayRunaTheme.Purple.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(word.wasUsed ? LayRunaTheme.Purple.success.opacity(0.4) : Color.clear, lineWidth: 1)
            )
    }
    
    
    // MARK: - Input Section (Sentence Builder: type → translation → speak or send)
    
    private var inputSection: some View {
        let baseLang = UserDefaults.standard.string(forKey: "baseLanguageName") ?? "English"
        let targetLang = UserDefaults.standard.string(forKey: "targetLanguageName") ?? "Spanish"
        
        // Keep recording controls pinned while sentence builder remains dynamic/scrollable above.
        return VStack(spacing: 10) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    HStack {
                        Text("cafe.sentence_builder".localized)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                        Spacer()
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showSentenceBuilder.toggle()
                            }
                            if !showSentenceBuilder {
                                sentenceFieldFocused = false
                                hideKeyboard()
                            }
                        } label: {
                            Text(showSentenceBuilder ? "common.hide".localized : "cafe.use_sentence_builder".localized)
                                .font(LayRunaTheme.Typography.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(LayRunaTheme.Purple.primary)
                        }
                    }

                    if showSentenceBuilder {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("cafe.sentence_builder_hint".localized(with: ["lang": baseLang]))
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(LayRunaTheme.Purple.textSecondary)

                            HStack(alignment: .top, spacing: 12) {
                                ZStack(alignment: .topLeading) {
                                    if viewModel.textInput.isEmpty {
                                        Text("cafe.type_what_you_want_to_say".localized)
                                            .font(LayRunaTheme.Typography.body(16))
                                            .foregroundColor(LayRunaTheme.Purple.textMuted)
                                            .padding(.horizontal, 20)
                                            .padding(.vertical, 16)
                                    }
                                    TextField("", text: $viewModel.textInput, axis: .vertical)
                                        .font(LayRunaTheme.Typography.body(16))
                                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                        .lineLimit(hasSentenceTranslation ? 2...5 : 3...8)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 12)
                                        .frame(minHeight: editorMinHeight, maxHeight: editorMaxHeight, alignment: .topLeading)
                                        .focused($sentenceFieldFocused)
                                        .background(LayRunaTheme.Purple.surface)
                                        .cornerRadius(16)
                                        .disabled(viewModel.isTutorSpeaking)
                                        .onChange(of: viewModel.textInput) { _, _ in
                                            viewModel.clearSentenceBuilder()
                                        }
                                }
                                .frame(maxWidth: .infinity)

                                Button {
                                    Task { await viewModel.translateSentenceToTarget() }
                                } label: {
                                    if viewModel.isTranslatingSentence {
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: LayRunaTheme.Purple.primary))
                                            .frame(width: 48, height: 48)
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                            .font(LayRunaTheme.Typography.title(20))
                                            .foregroundColor(.white)
                                            .frame(width: 48, height: 48)
                                            .background(Circle().fill(LayRunaTheme.Purple.primary))
                                    }
                                }
                                .disabled(viewModel.textInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isTutorSpeaking || viewModel.isTranslatingSentence)
                            }

                            if let translation = viewModel.sentenceBuilderTranslation {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("cafe.say_this_to_tutor".localized(with: ["lang": targetLang]))
                                        .font(LayRunaTheme.Typography.caption(12))
                                        .fontWeight(.semibold)
                                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                    ScrollView {
                                        Text(translation)
                                            .font(LayRunaTheme.Typography.body(16))
                                            .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(minHeight: translationBoxMinHeight, maxHeight: translationBoxMaxHeight)
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(LayRunaTheme.Purple.surface))
                                    HStack(spacing: 12) {
                                        Button {
                                            viewModel.sendTranslatedSentence()
                                            sentenceFieldFocused = false
                                            hideKeyboard()
                                            showSentenceBuilder = false
                                        } label: {
                                            Label("cafe.send_to_tutor".localized, systemImage: "arrow.up.circle.fill")
                                                .font(LayRunaTheme.Typography.body(14))
                                                .fontWeight(.semibold)
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 16)
                                                .padding(.vertical, 10)
                                                .background(RoundedRectangle(cornerRadius: 20).fill(LayRunaTheme.Purple.primary))
                                        }
                                        .disabled(viewModel.isTutorSpeaking)
                                        Button("common.clear".localized) {
                                            viewModel.clearSentenceBuilder()
                                            sentenceFieldFocused = false
                                            hideKeyboard()
                                        }
                                        .font(LayRunaTheme.Typography.body(14))
                                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                    }
                                }
                                .padding(.top, 4)
                            }

                            if let err = viewModel.sentenceBuilderError {
                                Text(err)
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .foregroundColor(LayRunaTheme.Purple.warning)
                            }
                        }
                    }
                }
            }

            Text("cafe.then_speak_or_send".localized)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            Button {
                if viewModel.isRecording {
                    viewModel.stopRecording()
                } else {
                    sentenceFieldFocused = false
                    hideKeyboard()
                    resetAudioForRecording()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        viewModel.startRecording()
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.isRecording ? "stop.circle.fill" : "mic.fill")
                        .font(LayRunaTheme.Typography.title(20))
                    Text(viewModel.isRecording ? "cafe.stop".localized : "cafe.tap_to_speak".localized)
                        .font(LayRunaTheme.Typography.body(16))
                        .fontWeight(.semibold)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 25)
                        .fill(viewModel.isRecording ? LayRunaTheme.Purple.error : LayRunaTheme.Purple.primary)
                )
            }
            .disabled(viewModel.isTutorSpeaking)

            if viewModel.isRecording && !viewModel.liveTranscription.isEmpty {
                Text(viewModel.liveTranscription)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        // Keep recording controls static at bottom while builder content above can grow/scroll.
        .frame(maxHeight: composerMaxHeight, alignment: .bottom)
        .background(
            LayRunaTheme.Purple.background
                .shadow(color: .black.opacity(0.08), radius: 10, y: -4)
        )
    }
    
    private func resetAudioForRecording() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setActive(false, options: .notifyOthersOnDeactivation)
            Thread.sleep(forTimeInterval: 0.05)
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetoothA2DP]
            )
            try session.setActive(true)
            print("🎤 Audio session reset for recording")
        } catch {
            print("⚠️ Audio session reset failed: \(error)")
        }
    }
    
    /// Maps `keyboardFrameEnd` to how much space to clear above the keyboard (dock-style keyboards).
    private func applyKeyboardNotification(_ notification: Notification) {
        let overlap = keyboardBottomOverlap(from: notification)
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        withAnimation(.easeOut(duration: duration)) {
            keyboardBottomInset = overlap
            keyboardVisible = overlap > 1
        }
    }
    
    /// Bottom inset above the keyboard. Capped so bad coordinate frames can’t push the whole café off-screen.
    private func keyboardBottomOverlap(from notification: Notification) -> CGFloat {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return 0
        }
        let screenBounds = UIScreen.main.bounds
        let screenH = screenBounds.height
        
        if frame.maxY <= screenBounds.minY + 2 || frame.minY >= screenBounds.maxY - 2 {
            return 0
        }
        
        // Distance from bottom of screen to top of keyboard (docked layout).
        let overlapFromBottom = screenBounds.maxY - frame.minY
        
        // If coordinates are wrong, overlap can equal ~full screen and hides the entire UI.
        if overlapFromBottom > screenH * 0.55 {
            let h = min(frame.height, screenH * 0.45)
            return max(0, h)
        }
        
        return min(max(0, overlapFromBottom), screenH * 0.45)
    }
    
    // MARK: - Vocabulary Progress Sheet
    
    private var vocabularyProgressSheet: some View {
        NavigationView {
            VStack(spacing: 20) {
                progressHeader
                wordList
            }
            .navigationTitle("cafe.vocabulary_progress".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("cafe.done".localized) {
                        viewModel.showVocabularyProgress = false
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
    
    private var progressHeader: some View {
        VStack(spacing: 8) {
            Text("cafe.words_used_of_total".localized(with: ["used": "\(viewModel.wordsUsedThisSessionCount)", "total": "\(viewModel.totalWordsCount)"]))
                .font(LayRunaTheme.Typography.display(32))
                .foregroundColor(.primary)
            
            Text("cafe.words_practiced".localized)
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(.secondary)
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.gray.opacity(0.2))
                        .frame(height: 12)
                    
                    Capsule()
                        .fill(viewModel.hasCompletedVocabulary ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.primary)
                        .frame(width: geo.size.width * viewModel.vocabularyProgress, height: 12)
                }
            }
            .frame(height: 12)
            .padding(.horizontal, 40)
            .padding(.top, 8)
            
            if viewModel.hasCompletedVocabulary {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(LayRunaTheme.Purple.success)
                    Text("cafe.vocabulary_complete".localized)
                        .foregroundColor(LayRunaTheme.Purple.success)
                        .fontWeight(.semibold)
                }
                .padding(.top, 8)
            }
        }
        .padding(.top, 20)
    }
    
    private var wordList: some View {
        List {
            ForEach(viewModel.vocabularyWords) { word in
                wordRow(word)
            }
        }
        .listStyle(.plain)
    }
    
    private func wordRow(_ word: VocabularyWord) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(word.targetText)
                    .font(LayRunaTheme.Typography.headline(17))
                Text(word.baseText)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if word.wasUsed {
                Image(systemName: "checkmark.circle.fill")
                    .font(LayRunaTheme.Typography.title(24))
                    .foregroundColor(LayRunaTheme.Purple.success)
            } else {
                Image(systemName: "circle")
                    .font(LayRunaTheme.Typography.title(24))
                    .foregroundColor(.gray.opacity(0.3))
            }
        }
        .padding(.vertical, 4)
    }
    
    // MARK: - Tutor brain UI

    private func closeCafe() {
        if let onClose = onClose { onClose() } else { dismiss() }
    }

    /// Current role-play stage in the header: "Stage 2 of 4 · Order your food".
    private var brainStageChip: some View {
        HStack(spacing: 4) {
            if !viewModel.brainStageProgressText.isEmpty {
                Text(viewModel.brainStageProgressText)
                    .fontWeight(.semibold)
                Text("·")
            }
            Text(viewModel.brainStageTitle)
                .lineLimit(1)
        }
        .font(LayRunaTheme.Typography.caption(11))
        .foregroundColor(LayRunaTheme.Purple.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(LayRunaTheme.Purple.primary.opacity(0.12)))
        .frame(maxWidth: 220)
    }

    private var brainSuggestionChips: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("brain.cafe.try_saying".localized)
                .font(LayRunaTheme.Typography.caption(11))
                .foregroundColor(LayRunaTheme.Purple.textMuted)
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(viewModel.brainSuggestions, id: \.self) { suggestion in
                        Button {
                            viewModel.useBrainSuggestion(suggestion)
                        } label: {
                            Text(suggestion)
                                .font(LayRunaTheme.Typography.body(14))
                                .foregroundColor(LayRunaTheme.Purple.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(LayRunaTheme.Purple.surface))
                                .overlay(Capsule().stroke(LayRunaTheme.Purple.primary.opacity(0.4), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.isTutorSpeaking)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 6)
    }

    /// Corrections (small tip card) + out-of-character "Quick tip" (base language) under a tutor bubble.
    private func brainExtrasCards(_ extras: LayRunaCafeViewModel.BrainBubbleExtras) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !extras.corrections.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("brain.cafe.correction".localized, systemImage: "pencil.circle.fill")
                        .font(LayRunaTheme.Typography.caption(12))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.warning)
                    ForEach(Array(extras.corrections.enumerated()), id: \.offset) { _, c in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                if let wrong = c.wrong, !wrong.isEmpty {
                                    Text(wrong)
                                        .strikethrough()
                                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                                    Image(systemName: "arrow.right")
                                        .font(LayRunaTheme.Typography.caption(10))
                                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                                }
                                if let right = c.right, !right.isEmpty {
                                    Text(right)
                                        .fontWeight(.semibold)
                                        .foregroundColor(LayRunaTheme.Purple.success)
                                }
                            }
                            .font(LayRunaTheme.Typography.body(14))
                            if let tip = c.tip, !tip.isEmpty {
                                Text(tip)
                                    .font(LayRunaTheme.Typography.caption(12))
                                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(LayRunaTheme.Purple.warning.opacity(0.10)))
            }
            if let coach = extras.coachTip {
                VStack(alignment: .leading, spacing: 4) {
                    Label("brain.cafe.quick_tip".localized, systemImage: "lightbulb.fill")
                        .font(LayRunaTheme.Typography.caption(12))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.primary)
                    Text(coach)
                        .font(LayRunaTheme.Typography.body(14))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(LayRunaTheme.Purple.primary.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(LayRunaTheme.Purple.primary.opacity(0.3), lineWidth: 1))
            }
        }
        .frame(maxWidth: 320, alignment: .leading)
    }

    private func translateMessage(_ message: CafeMessage, at index: Int) {
        guard message.translation == nil else {
            viewModel.toggleMessageTranslation(at: index)
            return
        }
        
        Task {
            await viewModel.translateMessage(at: index)
        }
    }
}

// MARK: - End-of-session recap

struct CafeSessionRecapSheet: View {
    @ObservedObject var viewModel: LayRunaCafeViewModel
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label("brain.cafe.recap_time".localized, systemImage: "clock")
                        Spacer()
                        Text(viewModel.sessionTimeFormatted)
                            .font(LayRunaTheme.Typography.mono(15))
                    }
                    if viewModel.brainActive || viewModel.brainStageCount > 0 {
                        HStack {
                            Label("brain.cafe.recap_stages".localized, systemImage: "flag.checkered")
                            Spacer()
                            Text("\(viewModel.brainCompletedStages.count)/\(max(viewModel.brainStageCount, viewModel.brainCompletedStages.count))")
                                .font(LayRunaTheme.Typography.mono(15))
                        }
                    }
                    if viewModel.isCafeSessionComplete {
                        Label("cafe.complete".localized, systemImage: "checkmark.seal.fill")
                            .foregroundColor(LayRunaTheme.Purple.success)
                    }
                }

                Section("brain.cafe.recap_words_used".localized(with: ["count": "\(viewModel.usedWordsThisSessionList.count)"])) {
                    if viewModel.usedWordsThisSessionList.isEmpty {
                        Text("brain.cafe.recap_none".localized)
                            .foregroundColor(.secondary)
                    }
                    ForEach(viewModel.usedWordsThisSessionList) { word in
                        recapWordRow(word, used: true)
                    }
                }

                if !viewModel.missedWordsThisSession.isEmpty {
                    Section("brain.cafe.recap_words_missed".localized(with: ["count": "\(viewModel.missedWordsThisSession.count)"])) {
                        ForEach(viewModel.missedWordsThisSession) { word in
                            recapWordRow(word, used: false)
                        }
                    }
                }

                Section("brain.cafe.recap_corrections".localized) {
                    if viewModel.brainCorrectionsLog.isEmpty {
                        Text("brain.cafe.recap_no_corrections".localized)
                            .foregroundColor(.secondary)
                    }
                    ForEach(Array(viewModel.brainCorrectionsLog.enumerated()), id: \.offset) { _, c in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                if let wrong = c.wrong, !wrong.isEmpty {
                                    Text(wrong).strikethrough().foregroundColor(.secondary)
                                    Image(systemName: "arrow.right").font(.caption2).foregroundColor(.secondary)
                                }
                                if let right = c.right, !right.isEmpty {
                                    Text(right).fontWeight(.semibold).foregroundColor(LayRunaTheme.Purple.success)
                                }
                            }
                            if let tip = c.tip, !tip.isEmpty {
                                Text(tip).font(.footnote).foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("brain.cafe.recap_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("cafe.done".localized) { onDone() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func recapWordRow(_ word: VocabularyWord, used: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(word.targetText).font(LayRunaTheme.Typography.headline(16))
                Text(word.baseText).font(LayRunaTheme.Typography.body(13)).foregroundColor(.secondary)
            }
            Spacer()
            Image(systemName: used ? "checkmark.circle.fill" : "circle")
                .foregroundColor(used ? LayRunaTheme.Purple.success : .gray.opacity(0.4))
        }
    }
}

// MARK: - Typing Indicator

struct TypingIndicatorView: View {
    @State private var animating = false
    
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(LayRunaTheme.Purple.primary.opacity(animating ? 0.9 : 0.4))
                    .frame(width: 8, height: 8)
                    .scaleEffect(animating ? 1.0 : 0.5)
                    .animation(
                        Animation.easeInOut(duration: 0.6)
                            .repeatForever()
                            .delay(Double(index) * 0.2),
                        value: animating
                    )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(LayRunaTheme.Purple.surface)
        )
        .onAppear {
            animating = true
        }
    }
}

#Preview {
    LayRunaCafeView()
}
