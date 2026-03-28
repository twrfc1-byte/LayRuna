// AnamSessionTokenService.swift
// LayRuna — Fetches Anam session token from Supabase edge function (server-side key).

import Foundation

enum AnamSessionTokenService {
    enum TokenError: Error {
        case httpStatus(Int)
        case emptyBody
        case noTokenInResponse
    }

    /// Handles common Anam / proxy shapes: top-level keys or nested under `data`.
    private static func extractSessionToken(from obj: [String: Any]?) -> String? {
        guard let obj else { return nil }
        let keys = ["sessionToken", "token", "session_token", "accessToken", "access_token"]
        for key in keys {
            if let t = obj[key] as? String, !t.isEmpty { return t }
        }
        if let nested = obj["data"] as? [String: Any] {
            return extractSessionToken(from: nested)
        }
        return nil
    }

    /// POST to `anam-session-token` edge function; returns the session token string for the Anam JS client.
    /// Sends café/lesson context so the edge function can build `personaConfig` (system prompt, language, etc.).
    static func fetchSessionToken(context: AnamSessionContext = .empty) async throws -> String {
        let url = LayRunaConfig.supabaseFunctionsURL.appendingPathComponent("anam-session-token")
        print("📡 Anam: POST \(url.host ?? "?")/anam-session-token")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(LayRunaConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(LayRunaConfig.supabaseAnonKey)", forHTTPHeaderField: "Authorization")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        request.httpBody = try encoder.encode(context)
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TokenError.httpStatus(-1)
        }
        guard (200..<300).contains(http.statusCode) else {
            let snippet = String(data: data.prefix(400), encoding: .utf8) ?? ""
            print("❌ Anam session token HTTP \(http.statusCode): \(snippet)")
            throw TokenError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else {
            throw TokenError.emptyBody
        }

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let snippet = String(data: data.prefix(400), encoding: .utf8) ?? ""
            print("❌ Anam session token: response is not JSON: \(snippet)")
            throw TokenError.noTokenInResponse
        }
        if let used = obj["_layrunaAvatarIdUsed"] as? String, !used.isEmpty {
            let prefix = String(used.prefix(8))
            print("✅ Anam edge: _layrunaAvatarIdUsed=\(prefix)… (full id in Supabase logs / edge response)")
        } else {
            print("⚠️ Anam edge: _layrunaAvatarIdUsed missing — redeploy `anam-session-token` or check response shape")
        }
        if let token = extractSessionToken(from: obj) {
            return token
        }
        let snippet = String(data: data.prefix(400), encoding: .utf8) ?? ""
        print("❌ Anam session token: no sessionToken/token in JSON: \(snippet)")
        throw TokenError.noTokenInResponse
    }
}
