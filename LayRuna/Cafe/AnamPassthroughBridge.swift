// AnamPassthroughBridge.swift
// LayRuna — MainActor bridge to Anam JS SDK in WKWebView (talk / interrupt; legacy passthrough hooks optional).

import Foundation
import WebKit

@MainActor
final class AnamPassthroughBridge {
    static let shared = AnamPassthroughBridge()

    weak var webView: WKWebView?

    /// `true` after `AnamPlayer.html` posts `ready` (JS has created `window.anamTalk`).
    private(set) var isJsSessionReady = false

    /// `streamToVideoElement` (or earlier step) failed — Café should use ElevenLabs instead of waiting forever.
    private(set) var didFailToStartStreaming = false

    /// Lines spoken before the WebView session is ready — flushed in order when `markJsSessionReady(true)` runs.
    private var pendingTalkLines: [String] = []

    private init() {}

    /// Reset when a new WKWebView load begins (before fetching session token).
    func beginNewAnamSessionAttempt() {
        isJsSessionReady = false
        didFailToStartStreaming = false
        pendingTalkLines.removeAll()
    }

    /// Call when Anam JS reports a fatal setup error (e.g. `streamToVideoElement` failed).
    func markStreamingFailed() {
        didFailToStartStreaming = true
        isJsSessionReady = false
        if !pendingTalkLines.isEmpty {
            print("⚠️ Anam: cleared \(pendingTalkLines.count) queued line(s) after stream failure (use ElevenLabs fallback)")
            pendingTalkLines.removeAll()
        }
    }

    /// Wait until Anam posts `ready`, streaming fails, or timeout — avoids silent Café when video never starts.
    func waitUntilReadyOrTimeout(seconds: TimeInterval) async {
        let waitSeconds = max(5, seconds)
        let deadline = Date().addingTimeInterval(waitSeconds)
        while Date() < deadline {
            if isJsSessionReady || didFailToStartStreaming { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        // Final check: `ready` can land between last sleep and deadline (avoids missing by one tick).
        if isJsSessionReady || didFailToStartStreaming { return }
    }

    /// Call from `AnamAvatarView` when the JS bridge receives `type: ready` or when tearing down.
    func markJsSessionReady(_ ready: Bool) {
        isJsSessionReady = ready
        if ready {
            let lines = pendingTalkLines
            pendingTalkLines.removeAll()
            if !lines.isEmpty {
                print("✅ Anam: session ready — playing \(lines.count) queued line(s)")
            }
            Task {
                for line in lines {
                    await performTalk(line)
                }
            }
        } else {
            pendingTalkLines.removeAll()
            // Keep didFailToStartStreaming so callers still know to use TTS fallback until next page load.
        }
    }

    /// Produces a JSON string literal (quoted, escaped) safe to splice into `evaluateJavaScript`.
    private func jsonJavaScriptString(_ string: String) -> String {
        guard let data = try? JSONEncoder().encode(string),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }

    /// Built-in Anam voice: `client.talk(text)`. Queues until JS session is ready (fixes race with welcome message).
    func talk(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        guard webView != nil else {
            print("❌ Anam: talk skipped — WKWebView not set (is AnamAvatarView on screen?)")
            return
        }

        if !isJsSessionReady {
            pendingTalkLines.append(trimmed)
            print("⏳ Anam: voice queued (session not ready yet) — \(pendingTalkLines.count) pending, preview: \(trimmed.prefix(48))...")
            return
        }

        await performTalk(trimmed)
    }

    private func performTalk(_ text: String) async {
        guard let webView else {
            print("❌ Anam: performTalk — webView deallocated")
            return
        }
        let literal = jsonJavaScriptString(text)
        let script = "void (async function(){ if (window.anamTalk) { await window.anamTalk(\(literal)); } else { console.error('anamTalk missing'); } })();"
        do {
            try await webView.evaluateJavaScript(script)
            print("🔊 Anam: talk dispatched (\(text.count) chars)")
        } catch {
            print("❌ Anam: evaluateJavaScript (talk) failed: \(error.localizedDescription)")
        }
    }

    /// Optional: forward user text into Anam’s session (use when not duplicating OpenAI replies).
    func sendUserMessage(_ text: String) async {
        guard let webView else { return }
        guard isJsSessionReady else { return }
        let literal = jsonJavaScriptString(text)
        let script = "void (function(){ if (window.anamSendUserMessage) { window.anamSendUserMessage(\(literal)); } })();"
        try? await webView.evaluateJavaScript(script)
    }

    func sendAudioChunkBase64(_ base64: String) async {
        guard let webView else { return }
        let arg = jsonJavaScriptString(base64)
        let script = "window.sendAudioChunk && window.sendAudioChunk(\(arg))"
        do {
            try await webView.evaluateJavaScript(script)
        } catch {
            // Non-fatal: web view may not be ready yet
        }
    }

    func endSpeech() async {
        guard let webView else { return }
        do {
            try await webView.evaluateJavaScript("window.endSpeech && window.endSpeech()")
        } catch {
            // ignore
        }
    }

    func interrupt() async {
        guard let webView else { return }
        do {
            try await webView.evaluateJavaScript("window.anamInterrupt && window.anamInterrupt()")
        } catch {
            // ignore
        }
    }
}
