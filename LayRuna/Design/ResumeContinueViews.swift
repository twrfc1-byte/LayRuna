//
//  ResumeContinueViews.swift
//  LayRuna — the "Continue" state on screens that list layers (Home, Classroom, Decks) for an open
//  Classroom lesson or Café scene. CONTRACT.md "Resume where you left off" → "Screens that list layers".
//

import SwiftUI

struct ResumeContinuePill: View {
    let summary: LearningSessionSummary
    let action: () -> Void
    /// Home lists several layers: say which one.
    var showsLayer = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: LayRunaTheme.Spacing.sm) {
                Image(systemName: summary.kind == .cafe ? "cup.and.saucer.fill" : "graduationcap.fill")
                    .font(LayRunaTheme.Typography.body(14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    if showsLayer {
                        Text("decks.layer".localized(with: ["layer": summary.layerCode.uppercased()]) + " · "
                             + LayerMethodCurriculum.localizedLayerName(for: summary.layerCode))
                            .font(LayRunaTheme.Typography.caption(11))
                            .foregroundColor(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                    Text(Self.label(summary))
                        .font(LayRunaTheme.Typography.caption(13))
                        .fontWeight(.bold)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.right.circle.fill")
                    .font(LayRunaTheme.Typography.headline(18))
                    .accessibilityHidden(true)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Capsule().fill(LayRunaTheme.Purple.primary))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("resume.continue_hint".localized)
    }

    /// "Continue lesson · 2 of 3 scenes done" / "Continue café · Scene 2 of 3".
    static func label(_ s: LearningSessionSummary) -> String {
        switch s.kind {
        case .cafe:
            let scene = s.total.map { "resume.scene_of".localized(with: ["n": "\(s.current)", "total": "\($0)"]) }
            return [("resume.continue_cafe".localized), scene].compactMap { $0 }.joined(separator: " · ")
        case .lesson, .deck:
            if let total = s.total {
                return "resume.continue_lesson_progress".localized(with: ["done": "\(s.current)", "total": "\(total)"])
            }
            return "resume.continue_lesson".localized
        }
    }
}
