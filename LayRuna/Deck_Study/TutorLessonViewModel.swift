// TutorLessonViewModel.swift
// LayRuna — inputs + completion for a Classroom lesson (post-layer lesson or pre-layer recap).
//
// The lesson itself is the spoken "call plus whiteboard" in Deck_Study/ClassroomCall/
// (ClassroomCallViewModel drives the shared tutor brain through ConversationEngine). This type keeps
// the entry point the callers create (ClassroomHubView, LayerStudyView) plus the unlock bookkeeping.
// There is no scripted / legacy lesson any more (end-game spec #6).

import Foundation
import SwiftUI
import Combine

/// Marks that the post-layer lesson prefetch has been started (LayerStudyView keeps it to know the
/// lesson can open straight away).
struct TutorLessonPreparedPayload: Sendable {}

@MainActor
enum TutorLessonPrefetch {
    /// Called while the layer-complete celebration is visible: starts fetching the brain
    /// `lesson_plan` so the call opens without a wait.
    static func preparePostLayer(completedLayer: Layer) async -> TutorLessonPreparedPayload {
        ClassroomPlanPrefetch.start(layer: TutorLessonEligibility.layerWithVocabulary(completedLayer))
        return TutorLessonPreparedPayload()
    }
}

@MainActor
final class TutorLessonViewModel: ObservableObject {

    let kind: TutorLessonKind
    /// The layer whose vocabulary the lesson teaches (the previous layer for a pre-layer recap).
    let sourceLayer: Layer
    private let trackingLayerCode: String

    /// Post-layer lesson.
    init(postLayerCompleted completedLayer: Layer) {
        self.kind = .postLayer
        let layer = TutorLessonEligibility.layerWithVocabulary(completedLayer)
        self.sourceLayer = layer
        self.trackingLayerCode = layer.code
    }

    /// Pre-layer recap: `previousLayer` vocabulary, `entryLayer` for the seen key.
    init(preLayerRecap previousLayer: Layer, entryLayer: Layer) {
        self.kind = .preLayer
        self.sourceLayer = TutorLessonEligibility.layerWithVocabulary(previousLayer)
        self.trackingLayerCode = entryLayer.code
    }

    func markSeenImmediately() {
        TutorLessonEligibility.markLessonSeen(
            kind: kind,
            layerCode: trackingLayerCode,
            tutorId: UserSession.shared.activeTutor.id,
            baseCode: UserSession.shared.baseLanguage.code,
            targetCode: UserSession.shared.targetLanguage.code
        )
    }

    /// Marks this tutor lesson as completed for classroom unlocking.
    ///
    /// Classroom unlock is driven by `UserDefaults` keys:
    /// - `layer_progress_<layerCode>` must be >= 0.9
    /// - `lesson_completed_<layerCode>` must be true
    /// - `cafe_completed_<layerCode>` must be true (between-group unlock)
    ///
    /// The flag is also saved to `layer_progress.lesson_completed` so it survives reinstalls
    /// and new devices (and is shared with the web app).
    func markLessonCompletionForUnlocking() {
        let code = sourceLayer.code
        LocalProgressStore.setLessonCompleted(code, true)
        ProgressService.shared.touchProgressHydrationToken()
        print("✅ Tutor lesson completed → unlocking: lesson_completed_\(code)=true")
        Task { await ProgressService.shared.saveLessonCompletion(layerCode: code) }
    }
}
