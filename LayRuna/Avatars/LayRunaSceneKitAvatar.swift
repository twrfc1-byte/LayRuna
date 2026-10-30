//
//  LayRunaSceneKitAvatar.swift
//  LayRuna
//
//  The five tutors' names and ids. (The retired 3D tutor renderer that lived here was removed in
//  phase 3; tutors appear as portraits / live video — see Core/TutorPresenceView.swift.)

import Foundation

// MARK: - Tutor Avatar Model

struct LayRunaTutorAvatar: Identifiable, Codable {
    let id: String
    let name: String
    let accent: String
    let personality: String
    let modelFileName: String
    let voiceId: String
    let previewImage: String
    
    var displayName: String { name }
    
    var modelURL: URL? {
        Bundle.main.url(forResource: modelFileName, withExtension: "glb")
    }
}

// MARK: - Tutor Avatar Library

struct LayRunaTutorAvatarLibrary {
    static let avatars: [LayRunaTutorAvatar] = [
        LayRunaTutorAvatar(
            id: "sofia", name: "Sofia", accent: "Spain",
            personality: "Friendly Coach", modelFileName: "sofia_tutor",
            voiceId: "EXAVITQu4vr4xnSDxMaL", previewImage: "tutor_sofia"
        ),
        LayRunaTutorAvatar(
            id: "george", name: "George", accent: "Spain",
            personality: "Direct Instructor", modelFileName: "george_tutor",
            voiceId: "onwK4e9ZLuTAKqWW03F9", previewImage: "tutor_george"
        ),
        LayRunaTutorAvatar(
            id: "kayla", name: "Kayla", accent: "Mexico",
            personality: "Playful Partner", modelFileName: "kayla_tutor",
            voiceId: "jBpfuIE2acCO8z3wKNLl", previewImage: "tutor_kayla"
        ),
        LayRunaTutorAvatar(
            id: "claudia", name: "Claudia", accent: "Mexico",
            personality: "Calm Guide", modelFileName: "claudia_tutor",
            voiceId: "pFZP5JQG7iQjIQuC4Bku", previewImage: "tutor_claudia"
        ),
        LayRunaTutorAvatar(
            id: "fred", name: "Fred", accent: "Argentina",
            personality: "Business Professional", modelFileName: "fred_tutor",
            voiceId: "nPczCjzI2devNBz1zQrb", previewImage: "tutor_fred"
        )
    ]
    
    static func avatar(for id: String) -> LayRunaTutorAvatar? {
        avatars.first { $0.id == id }
    }
    
    /// Map personality ID to avatar
    static func avatar(forPersonality personalityId: String) -> LayRunaTutorAvatar? {
        switch personalityId {
        case "friendly": return avatar(for: "sofia")
        case "direct": return avatar(for: "george")
        case "playful": return avatar(for: "kayla")
        case "calm": return avatar(for: "claudia")
        case "business": return avatar(for: "fred")
        default: return avatars.first
        }
    }
    
    static var defaultAvatar: LayRunaTutorAvatar { avatars.first! }
}
