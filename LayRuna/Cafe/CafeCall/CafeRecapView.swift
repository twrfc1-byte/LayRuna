//
//  CafeRecapView.swift
//  LayRuna — end-of-Café recap (END_GAME_SPEC §2 "Café" 5): time, stages, key phrases said vs
//  missed, bonus words, corrections and pronunciation highlights.
//

import SwiftUI

struct CafeRecapView: View {
    @ObservedObject var vm: CafeCallViewModel
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
                    header
                    stats
                    keyPhrasesSection
                    if !vm.bonusWords.isEmpty { bonusSection }
                    correctionsSection
                    if !vm.pronunciationHighlights.isEmpty { pronunciationSection }
                }
                .padding(LayRunaTheme.Spacing.md)
            }
            Button(action: onDone) {
                Text("common.done".localized)
                    .font(LayRunaTheme.Typography.headline(17))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(LayRunaTheme.Purple.primary, in: Capsule())
            }
            .padding(.horizontal, LayRunaTheme.Spacing.md)
            .padding(.vertical, LayRunaTheme.Spacing.sm)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: vm.isComplete ? "checkmark.seal.fill" : "cup.and.saucer.fill")
                .font(.system(size: 36))
                .foregroundColor(vm.isComplete ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.primary)
                .accessibilityHidden(true)
            Text(vm.isComplete ? "cafe.call.recap_complete".localized : "brain.cafe.recap_title".localized)
                .font(LayRunaTheme.Typography.title(24))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if !vm.scenarioTitle.isEmpty {
                Text(vm.scenarioTitle)
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
            if !vm.isComplete {
                Text("cafe.call.recap_not_complete".localized)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stats: some View {
        HStack(spacing: LayRunaTheme.Spacing.sm) {
            statTile(icon: "clock", label: "brain.cafe.recap_time".localized, value: vm.elapsedFormatted)
            statTile(icon: "flag.checkered", label: "brain.cafe.recap_stages".localized, value: "\(vm.stagesDoneCount)/\(vm.stageCount)")
            statTile(icon: "key.fill", label: "cafe.call.recap_key_phrases".localized, value: "\(vm.keyPhrasesSaid.count)/\(vm.keyPhrases.count)")
        }
    }

    private func statTile(icon: String, label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundColor(LayRunaTheme.Purple.primary).accessibilityHidden(true)
            Text(value)
                .font(LayRunaTheme.Typography.mono(17))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            Text(label)
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 84)
        .padding(.vertical, 8)
        .background(LayRunaTheme.Purple.surface, in: RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md))
        .accessibilityElement(children: .combine)
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(LayRunaTheme.Typography.headline(17))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LayRunaTheme.Purple.surface, in: RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md))
    }

    private func phraseRow(_ target: String, _ base: String?, said: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: said ? "checkmark.circle.fill" : "circle")
                .foregroundColor(said ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.textMuted)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(target).font(LayRunaTheme.Typography.body(16)).foregroundColor(LayRunaTheme.Purple.textPrimary)
                if let base, !base.isEmpty {
                    Text(base).font(LayRunaTheme.Typography.caption(13)).foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(said ? "cafe.call.key_said".localized : "cafe.call.key_not_yet".localized)
    }

    private var keyPhrasesSection: some View {
        section("cafe.call.recap_key_phrases".localized) {
            if vm.keyPhrases.isEmpty {
                Text("brain.cafe.recap_none".localized)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            }
            if !vm.keyPhrasesSaid.isEmpty {
                Text("cafe.call.recap_said".localized(with: ["count": "\(vm.keyPhrasesSaid.count)"]))
                    .font(LayRunaTheme.Typography.caption(13)).foregroundColor(LayRunaTheme.Purple.success)
                ForEach(vm.keyPhrasesSaid, id: \.cardId) { phraseRow($0.target, $0.base, said: true) }
            }
            if !vm.keyPhrasesMissing.isEmpty {
                Text("cafe.call.recap_missed".localized(with: ["count": "\(vm.keyPhrasesMissing.count)"]))
                    .font(LayRunaTheme.Typography.caption(13)).foregroundColor(LayRunaTheme.Purple.warning)
                    .padding(.top, 4)
                ForEach(vm.keyPhrasesMissing, id: \.cardId) { phraseRow($0.target, $0.base, said: false) }
            }
        }
    }

    private var bonusSection: some View {
        section("cafe.call.recap_bonus".localized(with: ["count": "\(vm.bonusWords.count)"])) {
            FlowChips(items: vm.bonusWords.map(\.back))
        }
    }

    private var correctionsSection: some View {
        section("brain.cafe.recap_corrections".localized) {
            if vm.correctionsLog.isEmpty {
                Text("brain.cafe.recap_no_corrections".localized)
                    .font(LayRunaTheme.Typography.body(15))
                    .foregroundColor(LayRunaTheme.Purple.textSecondary)
            } else {
                ForEach(Array(vm.correctionsLog.enumerated()), id: \.offset) { _, c in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if let w = c.wrong, !w.isEmpty { Text(w).strikethrough().foregroundColor(LayRunaTheme.Purple.textSecondary) }
                            if let r = c.right, !r.isEmpty { Text(r).bold().foregroundColor(LayRunaTheme.Purple.success) }
                        }
                        .font(LayRunaTheme.Typography.body(15))
                        if let t = c.tip, !t.isEmpty {
                            Text(t).font(LayRunaTheme.Typography.caption(13)).foregroundColor(LayRunaTheme.Purple.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var pronunciationSection: some View {
        section("cafe.call.recap_pronunciation".localized) {
            ForEach(vm.pronunciationHighlights) { h in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(h.phrase).font(LayRunaTheme.Typography.body(16)).foregroundColor(LayRunaTheme.Purple.textPrimary)
                        Spacer()
                        Text("\(Int(h.score.overall.rounded()))")
                            .font(LayRunaTheme.Typography.mono(15))
                            .foregroundColor(h.score.overall >= 60 ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.warning)
                    }
                    let weak = h.score.weakWords.map(\.word)
                    if !weak.isEmpty {
                        Text("voice.weak_words".localized(with: ["words": weak.joined(separator: ", ")]))
                            .font(LayRunaTheme.Typography.caption(13))
                            .foregroundColor(LayRunaTheme.Purple.warning)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("cafe.call.pronunciation_a11y".localized(with: ["phrase": h.phrase, "score": "\(Int(h.score.overall.rounded()))"]))
            }
        }
    }
}

/// Simple wrapping chips.
private struct FlowChips: View {
    let items: [String]
    var body: some View {
        WrapLayout(spacing: 6) {
            ForEach(items, id: \.self) { w in
                Text(w)
                    .font(LayRunaTheme.Typography.caption(13))
                    .foregroundColor(LayRunaTheme.Purple.primary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(LayRunaTheme.Purple.backgroundDeep, in: Capsule())
            }
        }
    }
}

private struct WrapLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            let w = min(sz.width, maxW)
            if x > 0, x + w > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += w + spacing; rowH = max(rowH, sz.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            let w = min(sz.width, bounds.width)
            if x > bounds.minX, x + w > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: w, height: sz.height))
            x += w + spacing; rowH = max(rowH, sz.height)
        }
    }
}
