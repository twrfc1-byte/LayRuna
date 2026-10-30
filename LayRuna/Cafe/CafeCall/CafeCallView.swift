//
//  CafeCallView.swift
//  LayRuna — the new Café screen: call plus live captions (END_GAME_SPEC §1 #8, §2 "Café").
//
//  Tutor large on screen (portrait, or live video for Premium — never the old 3D tutor), a stage
//  progress strip and key-phrase chips, live captions for both sides (tap hers to translate), small
//  dismissible support cards, and the transcript one tap away. Learner turns are hands-free by
//  default, with tap-to-talk and typing always available.
//

import SwiftUI

struct CafeCallView: View {
    @StateObject private var vm: CafeCallViewModel
    @ObservedObject private var live = LiveTutorController.shared
    var onClose: () -> Void

    @State private var typed = ""
    @State private var showTranscript = false
    @State private var translated: Set<UUID> = []
    @FocusState private var typingFocused: Bool

    init(layer: Layer?, onClose: @escaping () -> Void) {
        // Reuse the call in progress if a presenter rebuild re-created this view.
        _vm = StateObject(wrappedValue: CafeCallSessions.shared.model(for: layer))
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            switch vm.stage {
            case .recap:
                CafeRecapView(vm: vm, onDone: onClose)
            case .blocked(let message):
                blockedView(message)
            case .loading, .call:
                CafeCallScreen(vm: vm, engine: vm.engine, live: live, typed: $typed,
                               showTranscript: $showTranscript, translated: $translated,
                               typingFocused: $typingFocused, onClose: close)
            }
        }
        .background(AmbientBackgroundView(theme: .purple))
        .onAppear {
            CafeCallSessions.shared.cancelPendingClose(vm)
            vm.start()
            LiveTutorController.shared.start(personalityId: vm.tutorId)
        }
        .onDisappear {
            // A SwiftUI rebuild reappears within the grace period and the call carries on.
            CafeCallSessions.shared.closeSoon(vm)
            LiveTutorController.shared.stop()
        }
    }

    private func close() {
        typingFocused = false
        let showingRecap = vm.endCall()
        LiveTutorController.shared.stop()
        if !showingRecap { onClose() }
    }

    private func blockedView(_ message: String) -> some View {
        VStack(spacing: LayRunaTheme.Spacing.lg) {
            Spacer()
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 44))
                .foregroundColor(LayRunaTheme.Purple.primary)
                .accessibilityHidden(true)
            Text(message)
                .font(LayRunaTheme.Typography.body(17))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, LayRunaTheme.Spacing.xl)
            Spacer()
            Button {
                vm.stopCall()
                LiveTutorController.shared.stop()
                onClose()
            } label: {
                Text("common.close".localized)
                    .font(LayRunaTheme.Typography.headline(17))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(LayRunaTheme.Purple.primary, in: Capsule())
            }
            .padding(.horizontal, LayRunaTheme.Spacing.xl)
            .padding(.bottom, LayRunaTheme.Spacing.lg)
        }
    }
}

// MARK: - The call screen

private struct CafeCallScreen: View {
    @ObservedObject var vm: CafeCallViewModel
    @ObservedObject var engine: ConversationEngine
    @ObservedObject var live: LiveTutorController
    @ObservedObject private var audio = AudioEngine.shared
    @Binding var typed: String
    @Binding var showTranscript: Bool
    @Binding var translated: Set<UUID>
    var typingFocused: FocusState<Bool>.Binding
    let onClose: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                topBar
                if let notice = engine.notice {
                    noticeBanner(notice)
                }
                tutor(width: geo.size.width, height: geo.size.height)
                progressSection
                captions
                    .layoutPriority(1)
                supportCards
                controls
            }
        }
        .sheet(isPresented: $showTranscript) {
            CafeTranscriptSheet(captions: engine.captions, tutorName: vm.tutorName)
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: LayRunaTheme.Spacing.sm) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(LayRunaTheme.Purple.error, in: Circle())
            }
            .accessibilityLabel("cafe.call.end_call".localized)

            VStack(alignment: .leading, spacing: 2) {
                Text(vm.scenarioTitle.isEmpty ? "cafe.call.title".localized : vm.scenarioTitle)
                    .font(LayRunaTheme.Typography.headline(17))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text("\(vm.layerCode.uppercased()) · \(vm.elapsedFormatted)")
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .accessibilityLabel("cafe.call.a11y_layer_time".localized(with: ["layer": vm.layerCode.uppercased(), "time": vm.elapsedFormatted]))
            }
            Spacer(minLength: 4)
            Button { showTranscript = true } label: {
                Image(systemName: "text.bubble")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(LayRunaTheme.Purple.primary)
                    .frame(width: 44, height: 44)
                    .background(LayRunaTheme.Purple.surface, in: Circle())
            }
            .accessibilityLabel("cafe.call.transcript".localized)
        }
        .padding(.horizontal, LayRunaTheme.Spacing.md)
        .padding(.vertical, LayRunaTheme.Spacing.xs)
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            if case .reconnecting = engine.phase { ProgressView().tint(.white) }
            Text(text)
                .font(LayRunaTheme.Typography.caption(13))
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(LayRunaTheme.Purple.warning, in: RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md))
        .padding(.horizontal, LayRunaTheme.Spacing.md)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: Tutor

    private func tutor(width: CGFloat, height: CGFloat) -> some View {
        let w = width - LayRunaTheme.Spacing.md * 2
        // Live video is 3:2 — size to it so she's fully visible; the portrait can be a bit taller.
        let ideal = live.state != .off ? w / 1.5 : w * 0.78
        let cap = height * (typeSize.isAccessibilitySize ? 0.26 : (typingFocused.wrappedValue ? 0.2 : 0.36))
        return ZStack(alignment: .topTrailing) {
            TutorPresenceView(personalityId: vm.tutorId, startsLiveTutor: false)
            statusPill.padding(8)
        }
        .frame(width: w, height: max(110, min(ideal, cap)))
        .clipShape(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg))
        .padding(.horizontal, LayRunaTheme.Spacing.md)
        .animation(.easeInOut(duration: 0.25), value: typingFocused.wrappedValue)
    }

    private var statusText: String {
        if vm.stage == .loading { return "cafe.call.status_connecting".localized(with: ["name": vm.tutorName]) }
        if vm.awaitingReply { return "cafe.call.status_thinking".localized(with: ["name": vm.tutorName]) }
        switch engine.phase {
        case .tutorSpeaking: return "cafe.call.status_speaking".localized(with: ["name": vm.tutorName])
        case .listening:
            return (audio.isListening || (engine.handsFree && !vm.waitingForTap)) ? "cafe.call.status_listening".localized : "cafe.call.status_tap_to_talk".localized
        case .learnerSpeaking: return "cafe.call.status_hearing".localized
        case .thinking: return "cafe.call.status_thinking".localized(with: ["name": vm.tutorName])
        case .reconnecting: return "cafe.call.status_reconnecting".localized
        case .idle: return ""
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        let text = statusText
        if !text.isEmpty {
            Text(text)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.black.opacity(0.45), in: Capsule())
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    // MARK: Stages + key phrases

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if vm.stageCount > 0, vm.stage == .call {
                HStack(spacing: 4) {
                    ForEach(0..<vm.stageCount, id: \.self) { i in
                        Capsule()
                            .fill(vm.completedStages.contains(i) || vm.sceneOver ? LayRunaTheme.Purple.success
                                  : (i == vm.stageIndex ? LayRunaTheme.Purple.primary : LayRunaTheme.Purple.textMuted.opacity(0.25)))
                            .frame(height: 6)
                    }
                }
                .accessibilityHidden(true)
                Text("brain.cafe.stage_progress".localized(with: ["current": "\(min(vm.stageIndex + 1, vm.stageCount))", "total": "\(vm.stageCount)"])
                     + (vm.currentStageTitle.isEmpty ? "" : " · \(vm.currentStageTitle)"))
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .lineLimit(2)
            }
            if !vm.keyPhrases.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(vm.keyPhrases, id: \.cardId) { p in
                            keyChip(p, said: vm.keySaid.contains(p.cardId))
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("cafe.call.key_phrases_a11y".localized(with: ["said": "\(vm.keyPhrasesSaid.count)", "total": "\(vm.keyPhrases.count)"]))
            }
        }
        .padding(.horizontal, LayRunaTheme.Spacing.md)
        .padding(.top, 8)
    }

    private func keyChip(_ p: BrainKeyPhrase, said: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: said ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 12, weight: .bold))
            Text(p.target).font(LayRunaTheme.Typography.caption(13)).lineLimit(1)
        }
        .foregroundColor(said ? .white : LayRunaTheme.Purple.primary)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(said ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.surface, in: Capsule())
        .overlay(Capsule().stroke(LayRunaTheme.Purple.primary.opacity(said ? 0 : 0.3), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.target)\(p.base.map { ", \($0)" } ?? ""). " + (said ? "cafe.call.key_said".localized : "cafe.call.key_not_yet".localized))
    }

    // MARK: Captions

    private var captions: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(engine.captions) { c in
                        captionRow(c).id(c.id)
                    }
                    if engine.phase == .learnerSpeaking || (engine.phase == .thinking && !vm.awaitingReply) {
                        HStack { Spacer(); TypingDots().padding(10) }
                            .accessibilityHidden(true)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                .padding(.vertical, 8)
            }
            .onChange(of: engine.captions.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: translated) { _, _ in
                if let last = engine.captions.last, translated.contains(last.id) { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    @ViewBuilder
    private func captionRow(_ c: ConversationCaption) -> some View {
        let isTutor = c.speaker == .tutor
        let showTr = translated.contains(c.id)
        HStack {
            if !isTutor { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text(c.text)
                    .font(LayRunaTheme.Typography.body(isTutor ? 17 : 16))
                    .foregroundColor(isTutor ? LayRunaTheme.Purple.textPrimary : .white)
                    .fixedSize(horizontal: false, vertical: true)
                if isTutor, showTr, let tr = c.translation {
                    Text(tr)
                        .font(LayRunaTheme.Typography.body(15))
                        .italic()
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if isTutor, c.translation != nil, !showTr {
                    Label("cafe.call.tap_to_translate".localized, systemImage: "character.bubble")
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(isTutor ? LayRunaTheme.Purple.surface : LayRunaTheme.Purple.primary,
                        in: RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md))
            .contentShape(Rectangle())
            .onTapGesture {
                guard isTutor, c.translation != nil else { return }
                if showTr { translated.remove(c.id) } else { translated.insert(c.id) }
            }
            if isTutor { Spacer(minLength: 40) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((isTutor ? vm.tutorName : "cafe.call.you".localized) + ": " + c.text + (showTr ? ". " + (c.translation ?? "") : ""))
        .accessibilityHint(isTutor && c.translation != nil ? "cafe.call.translate_hint".localized : "")
        .accessibilityAddTraits(isTutor && c.translation != nil ? .isButton : [])
    }

    // MARK: Support cards

    @ViewBuilder
    private var supportCards: some View {
        VStack(spacing: 6) {
            if vm.showsCorrectionCard {
                SupportCard(icon: "pencil.and.outline", title: "brain.cafe.correction".localized,
                            onDismiss: { vm.correctionDismissed = true }) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(vm.cards.corrections.enumerated()), id: \.offset) { _, c in
                            correctionLine(c)
                        }
                    }
                }
            }
            if vm.showsCoachCard, let tip = vm.cards.coachTip {
                SupportCard(icon: "lightbulb.fill", title: "brain.cafe.quick_tip".localized,
                            onDismiss: { vm.coachTipDismissed = true }) {
                    Text(tip)
                        .font(LayRunaTheme.Typography.body(15))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if vm.showsSuggestionsCard {
                SupportCard(icon: "text.quote", title: "brain.cafe.try_saying".localized,
                            onDismiss: { vm.suggestionsDismissed = true }) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(vm.cards.suggestions, id: \.self) { s in
                            Button { vm.useSuggestion(s) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Image(systemName: "arrow.up.circle.fill").foregroundColor(LayRunaTheme.Purple.primary)
                                    Text(s)
                                        .font(LayRunaTheme.Typography.body(15))
                                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 32)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(s)
                            .accessibilityHint("cafe.call.say_suggestion_hint".localized)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, LayRunaTheme.Spacing.md)
        .animation(.easeInOut(duration: 0.2), value: vm.cards)
    }

    private func correctionLine(_ c: BrainCorrection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if let wrong = c.wrong, !wrong.isEmpty {
                    Text(wrong).strikethrough().foregroundColor(LayRunaTheme.Purple.textSecondary)
                    Image(systemName: "arrow.right").font(.caption).foregroundColor(LayRunaTheme.Purple.textMuted)
                        .accessibilityHidden(true)
                }
                if let right = c.right, !right.isEmpty {
                    Text(right).bold().foregroundColor(LayRunaTheme.Purple.success)
                }
            }
            .font(LayRunaTheme.Typography.body(15))
            if let tip = c.tip, !tip.isEmpty {
                Text(tip)
                    .font(LayRunaTheme.Typography.caption(13))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Controls

    private var micActive: Bool { engine.phase == .learnerSpeaking || (engine.phase == .listening && audio.isListening) }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Toggle(isOn: $engine.handsFree) {
                    Text("cafe.call.hands_free".localized)
                        .font(LayRunaTheme.Typography.caption(13))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
                .toggleStyle(.switch)
                .tint(LayRunaTheme.Purple.primary)
                .fixedSize()
                Spacer(minLength: 0)
                if !vm.cards.suggestions.isEmpty, !vm.showsSuggestionsCard {
                    Button { vm.suggestionsDismissed = false } label: {
                        Label("cafe.call.ideas".localized, systemImage: "lightbulb")
                            .font(LayRunaTheme.Typography.caption(13))
                            .foregroundColor(LayRunaTheme.Purple.primary)
                            .padding(.horizontal, 10).frame(minHeight: 32)
                            .background(LayRunaTheme.Purple.surface, in: Capsule())
                    }
                    .accessibilityHint("cafe.call.ideas_hint".localized)
                }
            }
            HStack(spacing: 8) {
                TextField("cafe.call.type_placeholder".localized, text: $typed)
                    .font(LayRunaTheme.Typography.body(16))
                    .focused(typingFocused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(LayRunaTheme.Purple.surface, in: RoundedRectangle(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(LayRunaTheme.Purple.primary.opacity(0.2)))
                if !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 48, height: 48)
                            .background(LayRunaTheme.Purple.primary, in: Circle())
                    }
                    .accessibilityLabel("cafe.call.send".localized)
                } else {
                    micButton
                }
            }
        }
        .padding(.horizontal, LayRunaTheme.Spacing.md)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var micButton: some View {
        let canTap = engine.phase == .listening || engine.phase == .learnerSpeaking
        let active = micActive
        return Button { vm.micTapped() } label: {
            Image(systemName: active ? "waveform" : "mic.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 56, height: 56)
                .background(active ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.primary, in: Circle())
                .symbolEffect(.variableColor.iterative, isActive: active)
        }
        .disabled(!canTap)
        .opacity(canTap ? 1 : 0.5)
        .accessibilityLabel(active ? "cafe.call.mic_stop".localized : "cafe.call.mic_talk".localized)
    }

    private func send() {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, engine.phase == .listening || engine.phase == .learnerSpeaking else { return }
        vm.submitTyped(t)
        typed = ""
    }
}

// MARK: - Support card

private struct SupportCard<Content: View>: View {
    let icon: String
    let title: String
    let onDismiss: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(LayRunaTheme.Purple.primary)
                .font(.system(size: 14, weight: .semibold))
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(LayRunaTheme.Typography.caption(12))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(LayRunaTheme.Purple.textMuted)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("cafe.call.dismiss".localized)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LayRunaTheme.Purple.surface, in: RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md))
        .overlay(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).stroke(LayRunaTheme.Purple.primary.opacity(0.15)))
        .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Transcript

private struct CafeTranscriptSheet: View {
    let captions: [ConversationCaption]
    let tutorName: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(captions) { c in
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.speaker == .tutor ? tutorName : "cafe.call.you".localized)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    Text(c.text)
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    if let tr = c.translation {
                        Text(tr)
                            .font(LayRunaTheme.Typography.body(15))
                            .italic()
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
            .overlay {
                if captions.isEmpty {
                    Text("cafe.call.transcript_empty".localized)
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
            }
            .navigationTitle("cafe.call.transcript".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done".localized) { dismiss() }
                }
            }
        }
    }
}

// MARK: - Small typing indicator

private struct TypingDots: View {
    @State private var on = false
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(LayRunaTheme.Purple.primary.opacity(0.6))
                    .frame(width: 7, height: 7)
                    .scaleEffect(on ? 1 : 0.5)
                    .animation(.easeInOut(duration: 0.5).repeatForever().delay(Double(i) * 0.15), value: on)
            }
        }
        .onAppear { on = true }
    }
}

/// Keeps the Café call in progress alive across a SwiftUI rebuild of whatever presented it.
@MainActor
final class CafeCallSessions {
    static let shared = CafeCallSessions()
    private var current: (key: String, model: CafeCallViewModel)?
    private var pendingClose: Task<Void, Never>?

    func model(for layer: Layer?) -> CafeCallViewModel {
        let key = "\(layer?.code ?? "free")|\(UserSession.shared.targetLanguage.code)"
        if let c = current, c.key == key, !c.model.isClosed { return c.model }
        let m = CafeCallViewModel(layer: layer)
        current = (key, m)
        return m
    }

    func cancelPendingClose(_ model: CafeCallViewModel) {
        guard current?.model === model else { return }
        pendingClose?.cancel(); pendingClose = nil
    }

    func closeSoon(_ model: CafeCallViewModel) {
        pendingClose?.cancel()
        pendingClose = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            model.stopCall()
            model.finalizeSession()
            LearningProfileService.shared.refresh()
            if self?.current?.model === model { self?.current = nil }
        }
    }
}
