//
//  WhiteboardView.swift
//  LayRuna — the whiteboard under the tutor in the Classroom call (spec §1 #9, §2 "Classroom lesson").
//
//  Stage chips, the phrases she's teaching (target in bold, meaning, note) as she says them, "also
//  useful" extras, the culture card, a re-explanation after a miss, the current check (options are
//  tappable), per-word pronunciation, and the recap at the end. Tap any phrase to hear it again.
//

import SwiftUI

struct WhiteboardView: View {
    @ObservedObject var vm: ClassroomCallViewModel
    @ObservedObject var engine: ConversationEngine

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
                    content
                    Color.clear.frame(height: 1).id(Self.endID)
                }
                .padding(LayRunaTheme.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: scrollToken) { _, _ in
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(Self.endID, anchor: .bottom) }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl, style: .continuous)
                .fill(LayRunaTheme.Purple.surface)
                .shadow(color: LayRunaTheme.Purple.primary.opacity(0.08), radius: 12, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl, style: .continuous)
                .stroke(LayRunaTheme.Purple.primary.opacity(0.1), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("classroom.call.whiteboard".localized)
    }

    private static let endID = "whiteboard-end"

    /// Changes whenever something new is written on the board, so it scrolls into view.
    private var scrollToken: String {
        "\(vm.stageIndex)|\(vm.phrases.count)|\(vm.extras.count)|\(vm.culture != nil)|\(vm.reteach?.text ?? "")|\(vm.check?.number ?? 0)|\(String(describing: vm.check?.verdict))|\(vm.check?.check.prompt ?? "")"
    }

    @ViewBuilder
    private var content: some View {
        switch vm.screen {
        case .loading:
            loading
        case .blocked(let reason):
            blocked(reason)
        case .lesson:
            if !vm.stages.isEmpty { stageChips }
            lessonBoard
        case .finished:
            if !vm.stages.isEmpty { stageChips }
            recapBoard
        }
    }

    // MARK: Loading / blocked

    private var loading: some View {
        VStack(spacing: LayRunaTheme.Spacing.md) {
            ProgressView().tint(LayRunaTheme.Purple.primary)
            Text("classroom.call.preparing".localized(with: ["tutor": vm.tutorName]))
                .font(LayRunaTheme.Typography.headline(17))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .multilineTextAlignment(.center)
            Text("tutor.lesson.loading_hint".localized)
                .font(LayRunaTheme.Typography.body(15))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LayRunaTheme.Spacing.xl)
        .accessibilityElement(children: .combine)
    }

    private func blocked(_ reason: ClassroomCallViewModel.BlockReason) -> some View {
        let (icon, title, body): (String, String, String) = {
            switch reason {
            case .dailyLimit: return ("moon.zzz.fill", "classroom.call.limit_title".localized, "classroom.call.limit_body".localized)
            case .needsPlan: return ("lock.fill", "classroom.call.pro_title".localized, "classroom.call.pro_body".localized)
            case .unavailable: return ("exclamationmark.bubble.fill", "classroom.call.error_title".localized, "classroom.call.error_body".localized)
            }
        }()
        return VStack(spacing: LayRunaTheme.Spacing.md) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.title(30))
                .foregroundColor(LayRunaTheme.Purple.primary)
                .accessibilityHidden(true)
            Text(title)
                .font(LayRunaTheme.Typography.headline(19))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .multilineTextAlignment(.center)
            Text(body)
                .font(LayRunaTheme.Typography.body(15))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LayRunaTheme.Spacing.xl)
        .accessibilityElement(children: .combine)
    }

    // MARK: Stage chips

    private var stageChips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: LayRunaTheme.Spacing.sm) {
                    ForEach(Array(vm.stages.enumerated()), id: \.element.id) { i, stage in
                        stageChip(stage, index: i).id(stage.id)
                    }
                }
                .padding(.vertical, 2)
            }
            .onChange(of: vm.stageIndex) { _, new in
                guard let id = vm.stages[safeIndex: new]?.id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func stageChip(_ stage: ClassroomCallViewModel.StageChip, index: Int) -> some View {
        let current = index == vm.stageIndex && !vm.doneStageIndices.contains(index)
        let done = (index < vm.stageIndex || vm.doneStageIndices.contains(index)) && !current
        return HStack(spacing: 6) {
            Image(systemName: done ? "checkmark.circle.fill" : (current ? "circle.inset.filled" : "circle"))
                .font(LayRunaTheme.Typography.caption(13))
            Text(stage.title)
                .font(LayRunaTheme.Typography.caption(13))
                .fontWeight(current ? .bold : .medium)
                .lineLimit(1)
        }
        .foregroundColor(current ? .white : (done ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.textSecondary))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule().fill(current ? LayRunaTheme.Purple.primary
                           : (done ? LayRunaTheme.Purple.success.opacity(0.12) : LayRunaTheme.Purple.surfaceLight))
        )
        .overlay(Capsule().stroke(LayRunaTheme.Purple.textMuted.opacity(current ? 0 : 0.2), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stage.title)
        .accessibilityValue(done ? "classroom.call.stage_done".localized : (current ? "classroom.call.stage_now".localized : ""))
    }

    // MARK: Lesson board

    @ViewBuilder
    private var lessonBoard: some View {
        if vm.phrases.isEmpty, vm.check == nil, vm.reteach == nil, vm.stageIndex == 0, !vm.title.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("classroom.call.today".localized)
                    .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textMuted)
                Text(vm.title)
                    .font(LayRunaTheme.Typography.headline(18))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }

        if !vm.coveredPhrases.isEmpty {
            // Resumed lesson: what the stages already done taught.
            sectionLabel("resume.done_so_far".localized, color: LayRunaTheme.Purple.success)
            ForEach(Array(vm.coveredPhrases.enumerated()), id: \.offset) { _, p in
                phraseRow(target: p.target, base: p.base, note: nil, compact: true)
            }
        }

        if !vm.phrases.isEmpty {
            sectionLabel("brain.lesson.key_phrases".localized, color: LayRunaTheme.Purple.primary)
            ForEach(Array(vm.phrases.enumerated()), id: \.offset) { _, p in
                phraseRow(target: p.target, base: p.base, note: p.note)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }

        if !vm.extras.isEmpty {
            sectionLabel("brain.lesson.extras".localized, color: LayRunaTheme.Purple.warning)
            ForEach(Array(vm.extras.enumerated()), id: \.offset) { _, p in
                phraseRow(target: p.target, base: p.base, note: nil, compact: true)
            }
        }

        if let culture = vm.culture {
            cultureCard(culture).transition(.opacity)
        }

        if let r = vm.reteach {
            reteachCard(r).transition(.opacity)
        }

        if let c = vm.check {
            checkCard(c).transition(.move(edge: .bottom).combined(with: .opacity))
        }

        if let working = vm.working {
            HStack(spacing: LayRunaTheme.Spacing.sm) {
                ProgressView().tint(LayRunaTheme.Purple.primary)
                Text(working)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func sectionLabel(_ text: String, color: Color) -> some View {
        Text(text.uppercased())
            .font(LayRunaTheme.Typography.caption(12))
            .fontWeight(.bold)
            .tracking(0.6)
            .foregroundColor(color)
            .accessibilityAddTraits(.isHeader)
    }

    private func phraseRow(target: String, base: String, note: String?, compact: Bool = false, score: Double? = nil) -> some View {
        Button {
            vm.replay(target)
        } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(target)
                        .font(LayRunaTheme.Typography.body(compact ? 15 : 17))
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if !base.isEmpty {
                        Text(base)
                            .font(LayRunaTheme.Typography.body(15))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let note, !note.isEmpty {
                        Text(note)
                            .font(LayRunaTheme.Typography.caption(13))
                            .foregroundColor(LayRunaTheme.Purple.textMuted)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if let score { scoreBadge(score) }
                Image(systemName: "speaker.wave.2.circle.fill")
                    .font(LayRunaTheme.Typography.title(26))
                    .foregroundColor(LayRunaTheme.Purple.primary.opacity(vm.canReplay ? 1 : 0.35))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md, style: .continuous)
                    .fill(LayRunaTheme.Purple.background)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([target, base, note ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(score.map { "classroom.call.score_a11y".localized(with: ["score": "\(Int($0.rounded()))"]) } ?? "")
        .accessibilityHint("brain.lesson.tap_to_hear".localized)
        .accessibilityAddTraits(.isButton)
    }

    private func cultureCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "globe.europe.africa.fill")
                .foregroundColor(LayRunaTheme.Purple.warning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("brain.lesson.culture_note".localized)
                    .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.warning)
                Text(text)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg, style: .continuous)
                .fill(LayRunaTheme.Purple.warning.opacity(0.12))
        )
        .accessibilityElement(children: .combine)
    }

    private func reteachCard(_ r: ClassroomCallViewModel.Reteach) -> some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Label("brain.lesson.another_way".localized, systemImage: "lightbulb.fill")
                .font(LayRunaTheme.Typography.caption(13))
                .fontWeight(.semibold)
                .foregroundColor(LayRunaTheme.Purple.primary)
            Text(Self.attributed(r.text))
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            if let ex = r.example, !ex.target.isEmpty {
                phraseRow(target: ex.target, base: ex.base, note: nil, compact: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg, style: .continuous)
                .fill(LayRunaTheme.Purple.primary.opacity(0.07))
        )
    }

    // MARK: Check

    private func checkCard(_ s: ClassroomCallViewModel.CheckState) -> some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text("brain.lesson.check_progress".localized(with: ["current": "\(s.number)", "total": "\(s.total)"]))
                .font(LayRunaTheme.Typography.caption(12))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textMuted)
            Text(Self.attributed(s.check.prompt))
                .font(LayRunaTheme.Typography.headline(18))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if s.check.isChoose, let options = s.check.options {
                if s.verdict == nil {
                    Text("classroom.call.say_or_tap".localized)
                        .font(LayRunaTheme.Typography.caption(13))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
                ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                    optionButton(option, index: i, state: s)
                }
            } else {
                if s.verdict == nil {
                    Label("classroom.call.say_it".localized, systemImage: "mic.fill")
                        .font(LayRunaTheme.Typography.caption(13))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
                if let answer = s.learnerAnswer {
                    Text("classroom.call.you_said".localized(with: ["answer": answer]))
                        .font(LayRunaTheme.Typography.body(16))
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let p = s.pronunciation { pronunciationView(p) }

            if let verdict = s.verdict { verdictView(verdict, state: s) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg, style: .continuous)
                .stroke(LayRunaTheme.Purple.primary.opacity(0.25), lineWidth: 1.5)
        )
    }

    private func optionButton(_ option: String, index: Int, state s: ClassroomCallViewModel.CheckState) -> some View {
        let selected = s.selectedOption == index
        let isCorrect = s.check.correctIndex == index
        let answered = s.verdict != nil
        let fill: Color = {
            guard answered else { return LayRunaTheme.Purple.background }
            if isCorrect && (selected || s.verdict == .revealed) { return LayRunaTheme.Purple.success.opacity(0.16) }
            if selected { return LayRunaTheme.Purple.error.opacity(0.12) }
            return LayRunaTheme.Purple.background
        }()
        let stroke: Color = {
            guard answered else { return LayRunaTheme.Purple.primary.opacity(0.2) }
            if isCorrect && (selected || s.verdict == .revealed) { return LayRunaTheme.Purple.success }
            if selected { return LayRunaTheme.Purple.error }
            return LayRunaTheme.Purple.textMuted.opacity(0.2)
        }()
        return Button {
            vm.tapOption(index)
        } label: {
            HStack {
                Text(option)
                    .font(LayRunaTheme.Typography.body(16))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if answered, selected || (isCorrect && s.verdict == .revealed) {
                    Image(systemName: isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundColor(isCorrect ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.error)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md, style: .continuous).stroke(stroke, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(!vm.acceptingAnswer || vm.working != nil)
        .accessibilityLabel(option)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func verdictView(_ v: ClassroomCallViewModel.CheckState.Verdict, state s: ClassroomCallViewModel.CheckState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            switch v {
            case .correct:
                Label("classroom.call.correct".localized, systemImage: "checkmark.circle.fill")
                    .foregroundColor(LayRunaTheme.Purple.success)
            case .wrong, .revealed:
                Label("classroom.call.not_quite".localized, systemImage: "arrow.uturn.backward.circle.fill")
                    .foregroundColor(LayRunaTheme.Purple.warning)
            }
            if let fb = s.feedback, !fb.isEmpty {
                Text(fb)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if v == .revealed, let answer = s.correctAnswer, !answer.isEmpty {
                Text("brain.lesson.correct_answer".localized(with: ["answer": answer]))
                    .font(LayRunaTheme.Typography.body(16))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(LayRunaTheme.Typography.headline(16))
        .accessibilityElement(children: .combine)
    }

    /// Per-word pronunciation: words under 60 are highlighted.
    private func pronunciationView(_ p: PronunciationScore) -> some View {
        let weak = p.words.filter { !$0.word.isEmpty && $0.accuracy < 60 }.map(\.word)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "waveform")
                    .accessibilityHidden(true)
                Text("classroom.call.pronunciation".localized(with: ["score": "\(Int(p.overall.rounded()))"]))
            }
            .font(LayRunaTheme.Typography.caption(13))
            .fontWeight(.bold)
            .foregroundColor(p.overall < 70 ? LayRunaTheme.Purple.warning : LayRunaTheme.Purple.success)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("classroom.call.score_a11y".localized(with: ["score": "\(Int(p.overall.rounded()))"]))

            WordFlow(spacing: 6) {
                ForEach(Array(p.words.enumerated()), id: \.offset) { _, w in
                    let low = w.accuracy < 60
                    Text(w.word)
                        .font(LayRunaTheme.Typography.body(15))
                        .fontWeight(low ? .bold : .regular)
                        .foregroundColor(low ? LayRunaTheme.Purple.error : LayRunaTheme.Purple.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(low ? LayRunaTheme.Purple.error.opacity(0.1) : LayRunaTheme.Purple.success.opacity(0.1))
                        )
                        .accessibilityLabel("\(w.word), \(Int(w.accuracy.rounded()))")
                }
            }
            if !weak.isEmpty {
                Text("voice.weak_words".localized(with: ["words": weak.joined(separator: ", ")]))
                    .font(LayRunaTheme.Typography.caption(13))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md, style: .continuous).fill(LayRunaTheme.Purple.background))
    }

    // MARK: Recap

    @ViewBuilder
    private var recapBoard: some View {
        Text("brain.lesson.recap_heading".localized)
            .font(LayRunaTheme.Typography.headline(19))
            .foregroundColor(LayRunaTheme.Purple.textPrimary)
            .accessibilityAddTraits(.isHeader)
        Text("classroom.call.recap_subtitle".localized)
            .font(LayRunaTheme.Typography.body(15))
            .foregroundColor(LayRunaTheme.Purple.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        ForEach(vm.recap) { item in
            phraseRow(target: item.target, base: item.base, note: nil, score: item.score)
        }
    }

    private func scoreBadge(_ score: Double) -> some View {
        let s = Int(score.rounded())
        return Text("\(s)")
            .font(LayRunaTheme.Typography.mono(13))
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(score < 60 ? LayRunaTheme.Purple.error : (score < 80 ? LayRunaTheme.Purple.warning : LayRunaTheme.Purple.success)))
            .accessibilityHidden(true)
    }

    // MARK: Text

    /// Renders `**target phrases**` in bold, the rest plain.
    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString()
        for (i, part) in text.components(separatedBy: "**").enumerated() {
            var piece = AttributedString(part)
            if i % 2 == 1 {
                piece.inlinePresentationIntent = .stronglyEmphasized
                piece.foregroundColor = LayRunaTheme.Purple.primary
            }
            result.append(piece)
        }
        return result
    }
}

/// Wraps word chips onto as many lines as needed.
private struct WordFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowH = max(rowH, s.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

private extension Array {
    subscript(safeIndex i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
