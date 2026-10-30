//
//  ClassroomCallView.swift
//  LayRuna — the Classroom lesson as a spoken 1-on-1 call: the tutor on top (portrait, or live
//  video for Premium), the whiteboard below, and the answer bar (hands-free mic, tap-to-talk,
//  typing). docs/END_GAME_SPEC.md §1 #3–6, #9; CONTRACT.md "Classroom: call plus whiteboard".
//

import SwiftUI

struct ClassroomCallView: View {
    @StateObject private var vm: ClassroomCallViewModel
    @FocusState private var typingFocused: Bool

    let onContinue: () -> Void
    let onPracticeVocabulary: (() -> Void)?
    let onPracticeCafe: (() -> Void)?
    let skipButtonTitle: String?

    init(
        lesson: TutorLessonViewModel,
        onContinue: @escaping () -> Void,
        onPracticeVocabulary: (() -> Void)?,
        onPracticeCafe: (() -> Void)?,
        skipButtonTitle: String?
    ) {
        // A presenter that rebuilds (progress loading, language reload) re-creates this view; reuse
        // the lesson already in progress instead of starting it again from the top.
        _vm = StateObject(wrappedValue: ClassroomCallSessions.shared.model(for: lesson))
        self.onContinue = onContinue
        self.onPracticeVocabulary = onPracticeVocabulary
        self.onPracticeCafe = onPracticeCafe
        self.skipButtonTitle = skipButtonTitle
    }

    var body: some View {
        CallBody(vm: vm, engine: vm.engine, audio: AudioEngine.shared, live: LiveTutorController.shared, typingFocused: $typingFocused,
                 onClose: { leave(onContinue) },
                 onContinue: { leave(onContinue) },
                 onPracticeVocabulary: onPracticeVocabulary.map { cb -> () -> Void in { leave(cb) } },
                 onPracticeCafe: onPracticeCafe.map { cb -> () -> Void in { leave(cb) } },
                 skipButtonTitle: skipButtonTitle)
            .onAppear {
                // No overlapping voices from the screen we came from.
                ElevenLabsService.shared.stop()
                SpeechSynthesizerService.shared.stop()
                ClassroomCallSessions.shared.cancelPendingClose(vm)
                LiveTutorController.shared.start(personalityId: UserSession.shared.activeTutor.id)
                vm.start()
            }
            .onDisappear {
                // Closed for real (leave) or just rebuilt by SwiftUI — a rebuilt screen reappears
                // within the grace period and carries on.
                ClassroomCallSessions.shared.closeSoon(vm)
                LiveTutorController.shared.stop()
            }
    }

    private func leave(_ then: () -> Void) {
        ClassroomCallSessions.shared.closeNow(vm)
        LiveTutorController.shared.stop()
        then()
    }
}

/// Keeps the lesson in progress alive across a SwiftUI rebuild of whatever presented it.
@MainActor
final class ClassroomCallSessions {
    static let shared = ClassroomCallSessions()
    private var current: (key: String, model: ClassroomCallViewModel)?
    private var pendingClose: Task<Void, Never>?

    func model(for lesson: TutorLessonViewModel) -> ClassroomCallViewModel {
        let key = "\(lesson.kind.rawValue)|\(lesson.sourceLayer.code)|\(UserSession.shared.targetLanguage.code)"
        if let c = current, c.key == key, !c.model.isClosed { return c.model }
        let m = ClassroomCallViewModel(lesson: lesson)
        current = (key, m)
        return m
    }

    func cancelPendingClose(_ model: ClassroomCallViewModel) {
        guard current?.model === model else { return }
        pendingClose?.cancel(); pendingClose = nil
    }

    func closeSoon(_ model: ClassroomCallViewModel) {
        pendingClose?.cancel()
        pendingClose = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.closeNow(model)
        }
    }

    func closeNow(_ model: ClassroomCallViewModel) {
        pendingClose?.cancel(); pendingClose = nil
        model.close()
        if current?.model === model { current = nil }
    }
}

/// The screen itself — observes the model's engine directly (the StateObject's, not a stale copy).
private struct CallBody: View {
    @ObservedObject var vm: ClassroomCallViewModel
    @ObservedObject var engine: ConversationEngine
    @ObservedObject var audio: AudioEngine
    @ObservedObject var live: LiveTutorController
    var typingFocused: FocusState<Bool>.Binding

    let onClose: () -> Void
    let onContinue: () -> Void
    let onPracticeVocabulary: (() -> Void)?
    let onPracticeCafe: (() -> Void)?
    let skipButtonTitle: String?

    private let maxContentWidth: CGFloat = 600

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, maxContentWidth) - LayRunaTheme.Spacing.md * 2
            // 3:2 like the portrait and live video, but never more than ~a third of the screen
            // (small iPhones), and smaller while typing so the whiteboard stays visible.
            let presenceHeight = min(width * 2 / 3, geo.size.height * (typingFocused.wrappedValue ? 0.2 : 0.34))
            ZStack {
                AmbientBackgroundView(theme: .purple).ignoresSafeArea()
                VStack(spacing: LayRunaTheme.Spacing.sm) {
                    topBar
                    presence(height: presenceHeight)
                    if let notice = engine.notice {
                        noticeBanner(notice)
                    }
                    WhiteboardView(vm: vm, engine: engine)
                        .frame(maxHeight: .infinity)
                    bottomArea
                }
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                .padding(.bottom, LayRunaTheme.Spacing.sm)
                .frame(maxWidth: maxContentWidth)
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: engine.notice)
        .animation(.easeInOut(duration: 0.25), value: typingFocused.wrappedValue)
        .onChange(of: engine.notice) { _, notice in
            if let notice { UIAccessibility.post(notification: .announcement, argument: notice) }
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: LayRunaTheme.Spacing.sm) {
            circleButton(icon: "xmark", label: "tutor.lesson.dismiss".localized, action: onClose)
            Text(vm.title.isEmpty ? "tutor.lesson.title".localized : vm.title)
                .font(LayRunaTheme.Typography.headline(16))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            if let skip = skipButtonTitle, vm.screen != .finished {
                Button(action: onClose) {
                    Text(skip)
                        .font(LayRunaTheme.Typography.headline(15))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .padding(.horizontal, LayRunaTheme.Spacing.md)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(LayRunaTheme.Purple.surface))
                }
                .accessibilityLabel(skip)
            }
            handsFreeToggle
        }
        .padding(.top, LayRunaTheme.Spacing.xs)
    }

    private var handsFreeToggle: some View {
        Button { vm.toggleHandsFree() } label: {
            Image(systemName: engine.handsFree ? "waveform.and.mic" : "hand.tap.fill")
                .font(LayRunaTheme.Typography.headline(17))
                .foregroundColor(engine.handsFree ? .white : LayRunaTheme.Purple.primary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(engine.handsFree ? LayRunaTheme.Purple.primary : LayRunaTheme.Purple.surface))
        }
        .accessibilityLabel("classroom.call.hands_free".localized)
        .accessibilityValue(engine.handsFree ? "common.on".localized : "common.off".localized)
        .accessibilityHint(engine.handsFree ? "classroom.call.hands_free_on".localized : "classroom.call.hands_free_off".localized)
    }

    private func circleButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.headline(17))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(LayRunaTheme.Purple.surface))
        }
        .accessibilityLabel(label)
    }

    // MARK: Tutor presence

    private func presence(height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            // This screen starts/stops the live tutor itself (onAppear / onDisappear).
            TutorPresenceView(startsLiveTutor: false)
            if let line = vm.subtitle, vm.screen != .loading {
                Text(line)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md).fill(.black.opacity(0.55)))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
                    .id(line)
                    .accessibilityLabel(line)
            }
        }
        .overlay(alignment: .topTrailing) { statusPill.padding(10) }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg, style: .continuous)
                .stroke(LayRunaTheme.Purple.textMuted.opacity(0.3), lineWidth: 1.5)
        )
        .animation(.easeInOut(duration: 0.25), value: live.state)
        .animation(.easeInOut(duration: 0.2), value: vm.subtitle)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var statusPill: some View {
        switch engine.phase {
        case .listening, .learnerSpeaking:
            pill(icon: "mic.fill", text: "classroom.call.status_listening".localized,
                 color: engine.phase == .learnerSpeaking ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.primary)
        case .thinking:
            pill(icon: "ellipsis", text: "classroom.call.status_thinking".localized, color: LayRunaTheme.Purple.primary)
        default:
            EmptyView()
        }
    }

    private func pill(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(text)
        }
        .font(LayRunaTheme.Typography.caption(12))
        .fontWeight(.bold)
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(color.opacity(0.9)))
        .accessibilityElement(children: .combine)
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            if case .reconnecting = engine.phase {
                ProgressView().tint(LayRunaTheme.Purple.warning)
            } else {
                Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
            }
            Text(text)
                .font(LayRunaTheme.Typography.body(15))
                .fontWeight(.semibold)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundColor(LayRunaTheme.Purple.warning)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(LayRunaTheme.Purple.warning.opacity(0.14)))
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }

    // MARK: Bottom area

    @ViewBuilder
    private var bottomArea: some View {
        switch vm.screen {
        case .finished:
            finishButtons
        case .blocked:
            primaryButton("common.close".localized, action: onClose)
        case .lesson where vm.check != nil:
            answerBar
        default:
            EmptyView()
        }
    }

    private var finishButtons: some View {
        VStack(spacing: LayRunaTheme.Spacing.sm) {
            if let onPracticeVocabulary {
                primaryButton("classroom.call.practise_deck".localized, action: onPracticeVocabulary)
                secondaryButton("tutor.lesson.continue".localized, action: onContinue)
            } else {
                primaryButton("tutor.lesson.continue".localized, action: onContinue)
            }
            if let onPracticeCafe {
                secondaryButton("complete.practice_cafe".localized, action: onPracticeCafe)
            }
        }
    }

    /// Typing is always available; the mic answers hands-free, or by tap-to-talk.
    private var answerBar: some View {
        let enabled = vm.acceptingAnswer && vm.working == nil
        return VStack(spacing: 6) {
            if enabled, let hint = answerHint {
                Text(hint)
                    .font(LayRunaTheme.Typography.caption(13))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            HStack(spacing: LayRunaTheme.Spacing.sm) {
                HStack(spacing: 4) {
                    TextField("classroom.call.type_placeholder".localized, text: $vm.typed)
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.send)
                        .focused(typingFocused)
                        .onSubmit { vm.submitTyped() }
                        .padding(.leading, 14)
                        .frame(minHeight: 48)
                    Button { vm.submitTyped() } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(LayRunaTheme.Typography.title(28))
                            .foregroundColor(LayRunaTheme.Purple.primary.opacity(sendable ? 1 : 0.3))
                            .frame(width: 44, height: 44)
                    }
                    .disabled(!sendable)
                    .accessibilityLabel("classroom.call.send".localized)
                }
                .background(Capsule().fill(LayRunaTheme.Purple.surface))
                .overlay(Capsule().stroke(LayRunaTheme.Purple.primary.opacity(0.18), lineWidth: 1))

                micButton
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
        .padding(.top, 2)
    }

    private var sendable: Bool {
        vm.acceptingAnswer && vm.working == nil && !vm.typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var micOpen: Bool { audio.isListening && (engine.phase == .listening || engine.phase == .learnerSpeaking) }

    private var answerHint: String? {
        if vm.micUnavailable { return engine.notice == nil ? "classroom.call.try_mic".localized : nil }
        if vm.waitingForTap { return "classroom.call.tap_hint".localized }
        if micOpen { return engine.handsFree ? "classroom.call.listening_hint".localized : "classroom.call.tap_to_finish".localized }
        if !engine.handsFree, engine.phase == .listening { return "classroom.call.tap_hint".localized }
        return nil
    }

    private var micButton: some View {
        let open = micOpen
        let level = CGFloat(min(max(audio.inputLevel * 8, 0), 1))
        let label: String = open ? "classroom.call.tap_to_finish".localized
            : (vm.micUnavailable ? "classroom.call.try_mic".localized : "classroom.call.tap_to_talk".localized)
        return Button { vm.micTapped() } label: {
            ZStack {
                if open {
                    Circle()
                        .fill(LayRunaTheme.Purple.primary.opacity(0.18))
                        .scaleEffect(1 + level * 0.35)
                        .animation(.easeOut(duration: 0.12), value: level)
                }
                Circle()
                    .fill(open ? LayRunaTheme.Purple.error : LayRunaTheme.Purple.primary)
                    .frame(width: 52, height: 52)
                Image(systemName: open ? "stop.fill" : (vm.micUnavailable ? "mic.slash.fill" : "mic.fill"))
                    .font(LayRunaTheme.Typography.headline(19))
                    .foregroundColor(.white)
            }
            .frame(width: 60, height: 60)
        }
        .accessibilityLabel(label)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(LayRunaTheme.Typography.headline(16))
                .fontWeight(.bold)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 54)
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                .background(Capsule().fill(LayRunaTheme.Purple.primary))
        }
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(LayRunaTheme.Typography.body(15))
                .fontWeight(.semibold)
                .foregroundColor(LayRunaTheme.Purple.primary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, LayRunaTheme.Spacing.md)
                .background(Capsule().stroke(LayRunaTheme.Purple.primary, lineWidth: 2))
        }
    }
}
