//
//  TutorPresenceView.swift
//  LayRuna — end-game core (docs/END_GAME_SPEC.md §1 #5)
//
//  How the tutor appears on screen. One identity per tutor:
//  • Free / Pro: the new tutor's portrait with a subtle speaking animation driven by her voice level.
//  • Premium: the live video tutor (Anam) over the same portrait; while it connects the portrait
//    shows "{Tutor} will be with you shortly"; if it can't start, the portrait stays and her voice
//    continues. The retired 3D tutors are never shown.
//
//  Portraits are asset images named `tutor_portrait_<personalityId>` (e.g. tutor_portrait_friendly).
//  Until a tutor's portrait exists, a branded card with her name is shown.
//

import SwiftUI

struct TutorPresenceView: View {
    @ObservedObject private var audio = AudioEngine.shared
    @ObservedObject private var live = LiveTutorController.shared
    /// The tutor's personality id (friendly, direct, playful, calm, business).
    var personalityId: String = UserSession.shared.activeTutor.id
    /// Start the live tutor when this view appears (Premium only; no-op otherwise).
    var startsLiveTutor = true

    private var tutorName: String {
        LayRunaTutorAvatarLibrary.avatar(forPersonality: personalityId)?.name ?? "Sofia"
    }

    var body: some View {
        ZStack {
            portrait
            if live.state != .off {
                LiveTutorOverlay(controller: live)
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(tutorName))
        .onAppear { if startsLiveTutor { live.start(personalityId: personalityId) } }
        .onDisappear { if startsLiveTutor { live.stop() } }
    }

    @ViewBuilder
    private var portrait: some View {
        let speaking = audio.isPlaying || live.isSpeaking
        let level = CGFloat(audio.outputLevel)
        if UIImage(named: "tutor_portrait_\(personalityId)") != nil {
            Color.clear.overlay(
                Image("tutor_portrait_\(personalityId)")
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    // A gentle "breathing" lift while she speaks, following her voice level.
                    .scaleEffect(speaking ? 1.012 + level * 0.012 : 1.0, anchor: .center)
                    .brightness(speaking ? Double(level) * 0.03 : 0)
                    .animation(.easeOut(duration: 0.12), value: level)
                    .animation(.easeInOut(duration: 0.4), value: speaking)
            )
            .overlay(alignment: .bottomLeading) { speakingIndicator(active: speaking, level: level) }
        } else {
            ZStack {
                LinearGradient(colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primary.opacity(0.8)],
                               startPoint: .top, endPoint: .bottom)
                Text(tutorName)
                    .font(LayRunaTheme.Typography.headline(22))
                    .foregroundColor(.white)
            }
            .overlay(alignment: .bottomLeading) { speakingIndicator(active: speaking, level: level) }
        }
    }

    /// Three small bars that move with her voice, so learners can see she's talking.
    private func speakingIndicator(active: Bool, level: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .fill(Color.white)
                    .frame(width: 4, height: active ? 6 + level * CGFloat([14, 20, 11][i]) : 4)
            }
        }
        .frame(height: 26, alignment: .bottom)
        .padding(8)
        .background(.black.opacity(active ? 0.28 : 0), in: Capsule())
        .padding(10)
        .opacity(active ? 1 : 0)
        .animation(.easeOut(duration: 0.12), value: level)
    }
}
