import SwiftUI

import Foundation

/// A simple "outfit" that points to an image asset.
struct AvatarOutfit: Identifiable, Equatable {
    let id: String
    let name: String
    let description: String
    /// Name of the image in the asset catalog.
    let imageName: String
}

struct AvatarOutfitLibrary {

    // CHANGE these image names to whatever you actually use in Assets.xcassets.
    static let outfits: [AvatarOutfit] = [
        AvatarOutfit(
            id: "realistic-female-1",
            name: "Friendly Tutor",
            description: "Realistic friendly tutor, soft background.",
            imageName: "tutor_realistic_female_1"
        ),
        AvatarOutfit(
            id: "realistic-male-1",
            name: "Pro Coach",
            description: "Realistic, confident coach.",
            imageName: "tutor_realistic_male_1"
        ),
        AvatarOutfit(
            id: "cartoon-mentor-1",
            name: "Cartoon Mentor",
            description: "Pixar-style mentor with warm colors.",
            imageName: "tutor_cartoon_mentor_1"
        ),
        AvatarOutfit(
            id: "robot-mentor-1",
            name: "AI Robot",
            description: "Cute AI robot tutor.",
            imageName: "tutor_robot_mentor_1"
        )
    ]

    static let defaultOutfit: AvatarOutfit = outfits.first ?? AvatarOutfit(
        id: "fallback",
        name: "LayRuna Tutor",
        description: "Default tutor avatar.",
        imageName: "tutor_realistic_female_1"
    )

    static func outfit(for id: String) -> AvatarOutfit {
        outfits.first { $0.id == id } ?? defaultOutfit
    }
}


