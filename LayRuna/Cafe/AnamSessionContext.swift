// AnamSessionContext.swift
// Context sent to the `anam-session-token` edge function so Anam can build a valid persona + session.

import Foundation

/// Payload for Supabase `anam-session-token` (mirrors product spec: tutor, languages, layer, vocab, session).
struct AnamSessionContext: Codable, Equatable {
    var tutorId: String
    var targetLanguage: String
    var baseLanguage: String
    var userName: String
    var layerCode: String
    var layerWords: [String]
    /// `"cafe"` or `"lesson"`
    var sessionType: String
    /// Optional; defaults on server to `LayRunaConfig.sofiaAnamAvatarId` if omitted.
    var avatarId: String?

    static let empty = AnamSessionContext(
        tutorId: "sofia",
        targetLanguage: "es-ES",
        baseLanguage: "en-US",
        userName: "Learner",
        layerCode: "1a",
        layerWords: [],
        sessionType: "cafe",
        avatarId: nil
    )
}
