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
}

// MARK: - Tutor Avatar Library

struct LayRunaTutorAvatarLibrary {
    static let avatars: [LayRunaTutorAvatar] = [
        LayRunaTutorAvatar(id: "sofia", name: "Sofia"),
        LayRunaTutorAvatar(id: "george", name: "George"),
        LayRunaTutorAvatar(id: "kayla", name: "Kayla"),
        LayRunaTutorAvatar(id: "claudia", name: "Claudia"),
        LayRunaTutorAvatar(id: "fred", name: "Fred")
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
}
