//
//  PlacementAssessmentView.swift
//  LayRuna
//
//  CEFR static placement assessment UI. Navy (#044d68) and gold (#87702c) from LayRunaDesignSystem.
//

import SwiftUI

// MARK: - CEFR Level Colors

extension CEFRLevel {
    var accentColor: Color {
        switch self {
        case .a1: return Color(hex: "#2d8a4e")
        case .a2: return Color(hex: "#185fa5")
        case .b1: return Color(hex: "#533ab7")
        case .b2: return Color(hex: "#87702c")
        case .c1: return Color(hex: "#044d68")
        }
    }
    var backgroundTintColor: Color {
        switch self {
        case .a1: return Color(hex: "#e1f5ee")
        case .a2: return Color(hex: "#e6f1fb")
        case .b1: return Color(hex: "#eeedfe")
        case .b2: return Color(hex: "#f5efd6")
        case .c1: return Color(hex: "#e0edf4")
        }
    }
}

// MARK: - Placement Assessment View

struct PlacementAssessmentView: View {
    @StateObject private var viewModel = PlacementAssessmentViewModel()
    @EnvironmentObject var userSession: UserSession
    @EnvironmentObject var placementService: PlacementService
    let onComplete: (PlacementResult) -> Void

    /// Target language code (e.g. "es") for resolving phrase/passage in that language. Uses UserDefaults; default "es".
    private var targetLanguageCode: String {
        let raw = UserDefaults.standard.string(forKey: "targetLanguageDbCode") ?? UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es"
        return String(raw.prefix(2))
    }

    var body: some View {
        ZStack {
            LayRunaDesignSystem.backgroundCream
                .ignoresSafeArea()

            switch viewModel.phase {
            case .notStarted:
                welcomePhase
            case .inProgress, .answered:
                questionPhase
            case .complete:
                resultsPhase
            }
        }
    }

    // MARK: - Welcome

    private var welcomePhase: some View {
        ScrollView {
            VStack(spacing: LayRunaDesignSystem.spacingLG) {
                LayRunaLogoMark(isAnimating: .constant(false))
                    .frame(width: 80, height: 80)
                    .padding(.top, LayRunaDesignSystem.spacingXL)

                Text("placement.welcome.title".localized)
                    .font(LayRunaDesignSystem.titleFont(22))
                    .foregroundColor(LayRunaDesignSystem.textNavy)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Text("placement.welcome.subtitle".localized)
                    .font(LayRunaDesignSystem.bodyFont(15))
                    .foregroundColor(LayRunaDesignSystem.textNavy.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                HStack(spacing: LayRunaDesignSystem.spacingSM) {
                    ForEach(CEFRLevel.allCases, id: \.rawValue) { level in
                        Text(level.rawValue)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(level.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(level.backgroundTintColor)
                            .cornerRadius(20)
                    }
                }
                .padding(.vertical, 8)

                Button(action: { viewModel.startAssessment() }) {
                    Text("placement.welcome.cta".localized)
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(LayRunaDesignSystem.brandOlive)
                        .cornerRadius(12)
                }
                .padding(.horizontal, LayRunaDesignSystem.spacingXL)
                .padding(.top, 8)

                Text("placement.welcome.disclaimer".localized)
                    .font(LayRunaDesignSystem.captionFont(12))
                    .foregroundColor(LayRunaDesignSystem.textNavy.opacity(0.7))
                    .padding(.horizontal)
                    .padding(.bottom, LayRunaDesignSystem.spacingXL)
            }
        }
    }

    // MARK: - Question

    private var questionPhase: some View {
        VStack(spacing: 0) {
            progressBar
            if let q = viewModel.currentQuestion {
                questionContent(q)
            }
            if viewModel.phase == .answered, let q = viewModel.currentQuestion {
                PlacementFeedbackView(
                    isCorrect: viewModel.selectedOptionIndex == q.correctIndex,
                    explanationText: q.explanationKey.localized
                )
                .padding()
                nextButton
            }
            Spacer(minLength: 0)
        }
    }

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(LayRunaDesignSystem.textNavy.opacity(0.15))
                    .frame(height: 6)
                Rectangle()
                    .fill(LayRunaDesignSystem.brandBlue)
                    .frame(width: geo.size.width * viewModel.progressFraction, height: 6)
            }
        }
        .frame(height: 6)
        .padding(.horizontal)
        .padding(.top, 8)
        .animation(.easeInOut(duration: 0.25), value: viewModel.progressFraction)
    }

    /// Resolves passage text by target language (e.g. placement.q12.passage_es). Falls back to passageKey if key missing.
    private func resolvedPassage(for q: PlacementQuestion) -> String {
        guard let passageKey = q.passageKey else { return "" }
        let targetKey = "placement.q\(q.id).passage_\(targetLanguageCode)"
        let resolved = targetKey.localized
        if resolved != targetKey { return resolved }
        return passageKey.localized
    }

    /// Resolves question text, substituting {phrase} from target-language key (e.g. placement.q1.phrase_es) when present.
    private func resolvedQuestionText(for q: PlacementQuestion) -> String {
        let phraseKey = "placement.q\(q.id).phrase_\(targetLanguageCode)"
        let phrase = phraseKey.localized
        let template = q.questionKey.localized
        if phrase != phraseKey && template.contains("{phrase}") {
            return template.replacingOccurrences(of: "{phrase}", with: phrase)
        }
        return template
    }

    private func questionContent(_ q: PlacementQuestion) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LayRunaDesignSystem.spacingMD) {
                Text("placement.question_progress".localized(with: ["current": "\(viewModel.currentIndex + 1)", "total": "20", "level": q.level.rawValue]))
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(q.level.accentColor)

                Text(skillLabel(q.skill))
                    .font(.caption)
                    .foregroundColor(q.level.backgroundTintColor.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(q.level.accentColor.opacity(0.2))
                    .cornerRadius(8)

                if let passageKey = q.passageKey {
                    Text(resolvedPassage(for: q))
                        .font(.body)
                        .foregroundColor(LayRunaDesignSystem.textNavy.opacity(0.9))
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LayRunaDesignSystem.backgroundLavender)
                        .cornerRadius(12)
                }

                Text(resolvedQuestionText(for: q))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(LayRunaDesignSystem.textNavy)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 12) {
                    ForEach(Array(q.optionKeys.enumerated()), id: \.offset) { idx, key in
                        PlacementOptionButton(
                            label: key.localized,
                            index: idx,
                            selectedIndex: viewModel.selectedOptionIndex,
                            correctIndex: q.correctIndex,
                            phase: viewModel.phase,
                            action: { viewModel.selectOption(idx) }
                        )
                    }
                }
            }
            .padding()
        }
    }

    private func skillLabel(_ skill: PlacementSkill) -> String {
        switch skill {
        case .vocabulary: return "placement.skill.vocabulary".localized
        case .grammar: return "placement.skill.grammar".localized
        case .reading: return "placement.skill.reading".localized
        case .discourse: return "placement.skill.discourse".localized
        case .idioms: return "placement.skill.idioms".localized
        }
    }

    private var nextButton: some View {
        Button(action: { viewModel.advance() }) {
            Text(viewModel.isLastQuestion ? "placement.btn.finish".localized : "placement.btn.next".localized)
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding()
                .background(LayRunaDesignSystem.brandBlue)
                .cornerRadius(12)
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
    }

    // MARK: - Results

    private var resultsPhase: some View {
        Group {
            if let result = viewModel.result {
                resultsContent(result)
            }
        }
        .onAppear {
            let userId = userSession.userId.uuidString
            Task {
                await viewModel.saveResult(userId: userId, placementService: placementService)
            }
        }
    }

    private func resultsContent(_ result: PlacementResult) -> some View {
        ScrollView {
            VStack(spacing: LayRunaDesignSystem.spacingLG) {
                Text(result.cefrLevel.rawValue)
                    .font(.system(size: 44, weight: .bold, design: .serif))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(LayRunaDesignSystem.brandBlue)
                    .cornerRadius(16)

                Text(result.cefrLevel.displayName)
                    .font(LayRunaDesignSystem.titleFont(20))
                    .foregroundColor(LayRunaDesignSystem.textNavy)

                Text("placement.result.score".localized(with: [
                    "correct": String(result.totalCorrect),
                    "total": String(result.totalQuestions),
                    "pct": String(Int(result.overallPercentage))
                ]))
                .font(LayRunaDesignSystem.bodyFont(15))
                .foregroundColor(LayRunaDesignSystem.textNavy.opacity(0.85))

                Text("placement.result.breakdown.title".localized)
                    .font(.headline)
                    .foregroundColor(LayRunaDesignSystem.textNavy)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ForEach(CEFRLevel.allCases, id: \.rawValue) { level in
                    if let score = result.scoreByLevel[level] {
                        PlacementLevelBreakdownRow(level: level, score: score)
                    }
                }

                Text("placement.result.path.title".localized)
                    .font(.headline)
                    .foregroundColor(LayRunaDesignSystem.textNavy)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(result.cefrLevel.learningPathDescription)
                    .font(.body)
                    .foregroundColor(LayRunaDesignSystem.textNavy.opacity(0.9))
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(LayRunaDesignSystem.brandOlive, lineWidth: 2)
                    )

                Button(action: { onComplete(result) }) {
                    Text("placement.result.cta.start".localized)
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(LayRunaDesignSystem.brandOlive)
                        .cornerRadius(12)
                }
                .padding(.top, 8)

                Button(action: { viewModel.startAssessment() }) {
                    Text("placement.result.cta.retake".localized)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(LayRunaDesignSystem.brandBlue)
                }
                .padding(.bottom, LayRunaDesignSystem.spacingXL)
            }
            .padding()
        }
        .animation(.easeOut(duration: 0.6), value: viewModel.phase)
    }
}

// MARK: - Placement Option Button

struct PlacementOptionButton: View {
    let label: String
    let index: Int
    let selectedIndex: Int?
    let correctIndex: Int
    let phase: PlacementQuizPhase
    let action: () -> Void

    private var state: ButtonState {
        guard phase == .answered else { return .default }
        if index == correctIndex { return .revealCorrect }
        if index == selectedIndex { return .selectedWrong }
        return .default
    }

    enum ButtonState {
        case `default`
        case selectedCorrect
        case selectedWrong
        case revealCorrect
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(label)
                    .font(.body)
                    .foregroundColor(foregroundColor)
                    .multilineTextAlignment(.leading)
                Spacer()
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(backgroundColor)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(borderColor, lineWidth: borderWidth)
            )
            .cornerRadius(12)
        }
        .disabled(phase == .answered)
        .buttonStyle(.plain)
    }

    private var foregroundColor: Color {
        switch state {
        case .default: return LayRunaDesignSystem.textNavy
        case .selectedCorrect, .revealCorrect: return Color(hex: "#166534")
        case .selectedWrong: return LayRunaDesignSystem.errorRose
        }
    }

    private var backgroundColor: Color {
        switch state {
        case .default: return .white
        case .selectedCorrect, .revealCorrect: return Color(hex: "#dcfce7")
        case .selectedWrong: return LayRunaDesignSystem.errorRose.opacity(0.12)
        }
    }

    private var borderColor: Color {
        switch state {
        case .default: return LayRunaDesignSystem.textNavy.opacity(0.2)
        case .selectedCorrect, .revealCorrect: return Color(hex: "#22c55e")
        case .selectedWrong: return LayRunaDesignSystem.errorRose
        }
    }

    private var borderWidth: CGFloat {
        state == .revealCorrect ? 2 : 1
    }
}

// MARK: - Placement Feedback View

struct PlacementFeedbackView: View {
    let isCorrect: Bool
    let explanationText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isCorrect ? "placement.feedback.correct".localized : "placement.feedback.incorrect".localized)
                .font(.headline)
                .foregroundColor(isCorrect ? Color(hex: "#166534") : LayRunaDesignSystem.errorRose)
            Text(explanationText)
                .font(.subheadline)
                .foregroundColor(LayRunaDesignSystem.textNavy.opacity(0.9))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LayRunaDesignSystem.backgroundLavender)
        .cornerRadius(12)
    }
}

// MARK: - Placement Level Breakdown Row

struct PlacementLevelBreakdownRow: View {
    let level: CEFRLevel
    let score: PlacementResult.LevelScore

    var body: some View {
        HStack(spacing: 12) {
            Text(level.rawValue)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(level.accentColor)
                .frame(width: 28, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(level.backgroundTintColor)
                        .frame(height: 8)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(level.accentColor)
                        .frame(width: geo.size.width * (score.total > 0 ? Double(score.correct) / Double(score.total) : 0), height: 8)
                }
            }
            .frame(height: 8)
            Text("\(score.correct)/\(score.total)")
                .font(.caption.weight(.medium))
                .foregroundColor(LayRunaDesignSystem.textNavy)
                .frame(width: 36, alignment: .trailing)
        }
    }
}
