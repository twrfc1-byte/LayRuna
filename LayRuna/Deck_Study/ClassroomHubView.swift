import SwiftUI

private struct ClassroomLessonRoute: Identifiable {
    let id = UUID()
    let layer: Layer
}

/// Classroom lesson for one layer (also presented from Decks / Home when the deck is still locked
/// behind its lesson — lock order Lesson → Deck → Café).
struct ClassroomLessonSheet: View {
    let layer: Layer
    let onContinue: () -> Void
    let onPracticeVocabulary: () -> Void
    let onPracticeCafe: (() -> Void)?
    @StateObject private var viewModel: TutorLessonViewModel

    init(
        layer: Layer,
        onContinue: @escaping () -> Void,
        onPracticeVocabulary: @escaping () -> Void,
        onPracticeCafe: (() -> Void)? = nil
    ) {
        self.layer = layer
        self.onContinue = onContinue
        self.onPracticeVocabulary = onPracticeVocabulary
        self.onPracticeCafe = onPracticeCafe
        _viewModel = StateObject(wrappedValue: TutorLessonViewModel(postLayerCompleted: layer))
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

struct ClassroomHubView: View {
    @AppStorage("placementLevelCode") private var placementLevelCode = "L0"
    @ObservedObject private var progressService = ProgressService.shared
    @ObservedObject private var sessions = LearningSessionStore.shared
    @State private var lessonRoute: ClassroomLessonRoute?
    @State private var cafeRoute: ClassroomLessonRoute?
    @State private var expandedGroupId: String? = "beginner"

    private var hasAnyUnlockedLessons: Bool {
        LayerMethodCurriculum.allLayersSorted.contains { LayerUnlockHelper.isLayerUnlocked($0, placementLevelCode: placementLevelCode) }
    }

    var body: some View {
        ZStack {
            AmbientBackgroundView(theme: .purple)

            if !hasAnyUnlockedLessons {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: LayRunaTheme.Spacing.lg) {
                        headerSection

                        ForEach(LayerMethodCurriculum.groups) { group in
                            ClassroomGroupSection(
                                group: group,
                                isExpanded: expandedGroupId == group.id,
                                placementLevelCode: placementLevelCode,
                                onToggle: {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                        expandedGroupId = expandedGroupId == group.id ? nil : group.id
                                    }
                                },
                                summaries: sessions.summaries,
                                onOpenLesson: { layer in
                                    lessonRoute = ClassroomLessonRoute(layer: layer)
                                },
                                onOpenCafe: { layer in
                                    cafeRoute = ClassroomLessonRoute(layer: layer)
                                }
                            )
                        }

                        Spacer()
                            .frame(height: 100)
                    }
                    .padding(.horizontal, LayRunaTheme.Spacing.md)
                    .padding(.top, LayRunaTheme.Spacing.lg)
                }
            }
        }
        // Rebuild the list when progress changes — but not the covers, or an open lesson is
        // dismissed and restarted the moment it saves progress.
        .id(progressService.progressHydrationToken)
        // Open lessons / café scenes ("Continue"): one query per appearance.
        .onAppear { Task { await sessions.refreshSummaries() } }
        .fullScreenCover(item: $lessonRoute) { route in
            ClassroomLessonSheet(
                layer: route.layer,
                onContinue: { lessonRoute = nil },
                onPracticeVocabulary: {
                    lessonRoute = nil
                    let code = route.layer.code
                    NotificationCenter.default.post(name: .switchToDecksTab, object: nil)
                    NotificationCenter.default.post(
                        name: .openCurriculumLayerInDecks,
                        object: nil,
                        userInfo: ["layerCode": code]
                    )
                },
                // Café opens once the deck reaches 90% (Lesson → Deck → Café).
                onPracticeCafe: LayerUnlockHelper.isCafeOpen(layerCode: route.layer.code) ? {
                    lessonRoute = nil
                    cafeRoute = route
                } : nil
            )
        }
        .fullScreenCover(item: $cafeRoute) { route in
            NavigationStack {
                LayRunaCafeView(layer: route.layer, onClose: { cafeRoute = nil })
            }
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text("classroom.header_title".localized)
                .font(LayRunaTheme.Typography.display(28))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)

            Text("classroom.header_subtitle".localized)
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(spacing: LayRunaTheme.Spacing.lg) {
            Spacer().frame(height: LayRunaTheme.Spacing.xl)
            Image(systemName: "book.closed.fill")
                .font(.system(size: 48, weight: .medium))
                .foregroundStyle(
                    LinearGradient(
                        colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .symbolRenderingMode(.hierarchical)
            Text("classroom.empty_title".localized)
                .font(LayRunaTheme.Typography.title(22))
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
                .multilineTextAlignment(.center)
            Text("classroom.empty_body".localized)
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, LayRunaTheme.Spacing.xl)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, LayRunaTheme.Spacing.md)
    }
}

// MARK: - Classroom group (matches LayerGroupSection layout)

private struct ClassroomGroupSection: View {
    let group: LayerGroup
    let isExpanded: Bool
    let placementLevelCode: String
    let onToggle: () -> Void
    var summaries: [String: LearningSessionSummary] = [:]
    let onOpenLesson: (Layer) -> Void
    var onOpenCafe: (Layer) -> Void = { _ in }

    private var unlockedCount: Int {
        group.layers.filter { LayerUnlockHelper.isLayerUnlocked($0, placementLevelCode: placementLevelCode) }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggle) {
                HStack {
                    Image(systemName: group.icon)
                        .font(LayRunaTheme.Typography.title(24))
                        .foregroundColor(Color(hex: group.color))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name)
                            .font(LayRunaTheme.Typography.headline(16))
                            .fontWeight(.bold)
                            .foregroundColor(LayRunaTheme.Purple.textPrimary)

                        Text("classroom.lessons_unlocked".localized(with: ["unlocked": "\(unlockedCount)", "total": "\(group.layers.count)"]))
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }

                    Spacer()

                    if isGroupFullyComplete {
                        Image(systemName: "checkmark.circle.fill")
                            .font(LayRunaTheme.Typography.title(28))
                            .foregroundColor(LayRunaTheme.Purple.success)
                    } else {
                        LayerGroupProgressRing(progress: groupProgress, size: 36)
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(LayRunaTheme.Typography.body(14))
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                }
                .padding(LayRunaTheme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .fill(LayRunaTheme.Purple.surface)
                )
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: LayRunaTheme.Spacing.sm) {
                    ForEach(group.layers) { layer in
                        let unlocked = LayerUnlockHelper.isLayerUnlocked(layer, placementLevelCode: placementLevelCode)
                        VStack(spacing: 6) {
                            ClassroomLayerRowView(
                                layer: layer,
                                isUnlocked: unlocked,
                                progress: layerProgress(for: layer),
                                lockReason: lockReason(for: layer),
                                onOpenLesson: { onOpenLesson(layer) }
                            )
                            if unlocked, let lesson = summaries[LearningSessionStore.summaryKey(.lesson, layer.code)] {
                                ResumeContinuePill(summary: lesson) { onOpenLesson(layer) }
                            }
                            if unlocked, LayerUnlockHelper.isCafeOpen(layerCode: layer.code),
                               let cafe = summaries[LearningSessionStore.summaryKey(.cafe, layer.code)] {
                                ResumeContinuePill(summary: cafe) { onOpenCafe(layer) }
                            }
                        }
                    }
                }
                .padding(.top, LayRunaTheme.Spacing.sm)
            }
        }
    }

    private var groupProgress: Double {
        let layers = group.layers
        guard !layers.isEmpty else { return 0 }
        var totalProgress: Double = 0
        for layer in layers {
            totalProgress += layerProgress(for: layer)
        }
        return totalProgress / Double(layers.count)
    }

    private var isGroupFullyComplete: Bool {
        let layers = group.layers
        guard !layers.isEmpty else { return false }
        for layer in layers {
            let progress = layerProgress(for: layer)
            let lessonDone = LocalProgressStore.lessonCompleted(layer.code)
            let cafeComplete = CafeLockHelper.isCafeCompleted(for: layer.code)
            if progress < 0.9 || !lessonDone || !cafeComplete {
                return false
            }
        }
        return true
    }

    private func layerProgress(for layer: Layer) -> Double {
        let pExact = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
        let pLower = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code.lowercased())")
        return max(pExact, pLower)
    }

    private func lockReason(for layer: Layer) -> String? {
        LayerUnlockHelper.lockReason(for: layer, placementLevelCode: placementLevelCode)
    }
}

// MARK: - Classroom layer row (matches LayerRowView chrome; opens tutor lesson)

private struct ClassroomLayerRowView: View {
    let layer: Layer
    let isUnlocked: Bool
    let progress: Double
    let lockReason: String?
    let onOpenLesson: () -> Void

    private var isLessonCompleted: Bool { LocalProgressStore.lessonCompleted(layer.code) }

    var body: some View {
        Button(action: {
            if isUnlocked { onOpenLesson() }
        }) {
            HStack(spacing: LayRunaTheme.Spacing.md) {
                statusIcon

                VStack(alignment: .leading, spacing: 2) {
                    Text("decks.layer".localized(with: ["layer": layer.code.uppercased()]))
                        .font(LayRunaTheme.Typography.mono(10))
                        .foregroundColor(LayRunaTheme.Purple.primary)

                    Text(LayerMethodCurriculum.localizedLayerName(for: layer.code))
                        .font(LayRunaTheme.Typography.headline(14))
                        .fontWeight(.semibold)
                        .foregroundColor(isUnlocked ? LayRunaTheme.Purple.textPrimary : LayRunaTheme.Purple.textMuted)

                    if let reason = lockReason, !isUnlocked {
                        Text(reason)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Purple.warning.opacity(0.8))
                    } else if isUnlocked {
                        Text(isLessonCompleted ? "classroom.review_lesson".localized : "classroom.lesson_opens_deck".localized)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(isLessonCompleted ? LayRunaTheme.Purple.textMuted : LayRunaTheme.Purple.primary)
                    }
                }

                Spacer()

                if isUnlocked {
                    if isLessonCompleted {
                        Image(systemName: "checkmark.circle.fill")
                            .font(LayRunaTheme.Typography.title(24))
                            .foregroundColor(LayRunaTheme.Purple.success)
                    } else if progress > 0 {
                        LayerGroupProgressRing(progress: progress, size: 32)
                    } else {
                        Image(systemName: "play.circle.fill")
                            .font(LayRunaTheme.Typography.title(24))
                            .foregroundColor(LayRunaTheme.Purple.primary)
                    }
                } else {
                    Image(systemName: "lock.fill")
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(LayRunaTheme.Purple.textMuted)
                }
            }
            .padding(LayRunaTheme.Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                    .fill(isUnlocked ? LayRunaTheme.Purple.surface : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .stroke(
                                isLessonCompleted ? LayRunaTheme.Purple.success.opacity(0.4) : LayRunaTheme.Purple.textMuted.opacity(isUnlocked ? 0.25 : 0.12),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!isUnlocked)
    }

    @ViewBuilder
    private var statusIcon: some View {
        ZStack {
            Circle()
                .fill(
                    isLessonCompleted ? LayRunaTheme.Purple.success.opacity(0.2) :
                    isUnlocked ? LayRunaTheme.Purple.primary.opacity(0.2) :
                    LayRunaTheme.Purple.textMuted.opacity(0.2)
                )
                .frame(width: 40, height: 40)

            Text(layer.code.uppercased())
                .font(LayRunaTheme.Typography.mono(12))
                .fontWeight(.bold)
                .foregroundColor(
                    isLessonCompleted ? LayRunaTheme.Purple.success :
                    isUnlocked ? LayRunaTheme.Purple.primary :
                    LayRunaTheme.Purple.textMuted
                )
        }
    }
}

#Preview {
    ClassroomHubView()
}
