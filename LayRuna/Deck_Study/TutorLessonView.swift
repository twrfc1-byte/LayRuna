// TutorLessonView.swift
// LayRuna — entry point for a Classroom lesson. Presents the spoken "call plus whiteboard" lesson
// (Deck_Study/ClassroomCall/ClassroomCallView). Kept so ClassroomHubView and LayerStudyView keep
// presenting lessons the same way.

import SwiftUI

struct TutorLessonView: View {
    @ObservedObject var viewModel: TutorLessonViewModel

    let onContinue: () -> Void
    /// Primary path after lesson: open Decks / flashcards for this layer.
    let onPracticeVocabulary: (() -> Void)?
    let onPracticeCafe: (() -> Void)?
    /// When set, shows a clearly-labeled skip pill in the top bar (e.g. the auto-presented
    /// pre-layer recap, which the user may want to bypass and go straight to flashcards).
    let skipButtonTitle: String?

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

    var body: some View {
        ClassroomCallView(
            lesson: viewModel,
            onContinue: onContinue,
            onPracticeVocabulary: onPracticeVocabulary,
            onPracticeCafe: onPracticeCafe,
            skipButtonTitle: skipButtonTitle
        )
    }
}
