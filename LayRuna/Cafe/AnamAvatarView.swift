// AnamAvatarView.swift
// LayRuna — WKWebView wrapper for Anam (built-in conversation AI + `talk()` from Swift).

import Foundation
import SwiftUI
import WebKit

/// Plain `WKWebView` inside `UIViewRepresentable` often lays out at **0×0** in SwiftUI ZStacks, so nothing appears
/// even when JS runs. This container pins the web view to the bounds SwiftUI assigns.
final class AnamAvatarWebContainer: UIView {
    let webView: WKWebView

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        addSubview(webView)
        webView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

struct AnamAvatarView: UIViewRepresentable {
    /// Café/lesson context for the edge function (persona prompt + languages). Defaults if omitted.
    var sessionContext: AnamSessionContext = .empty

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, WKUIDelegate {
        var startSessionTask: Task<Void, Never>?
        var sessionContext: AnamSessionContext = .empty

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            let raw = message.body
            let body: [String: Any]? = raw as? [String: Any] ?? (raw as? NSDictionary as? [String: Any])
            guard let body, let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                print("✅ Anam: session ready (stream attached; tap strip if video still black)")
                AnamPassthroughBridge.shared.markJsSessionReady(true)
            case "gesturePlay":
                print("✅ Anam: video started after user gesture")
            case "speechEnd":
                break
            case "error":
                let detail = body["detail"] as? String ?? ""
                print("Anam web error: \(detail)")
                // Without this, talk() queues forever and the Café is silent.
                if detail.contains("step_streamToVideoElement") || detail.contains("step_createClient") || detail.contains("step_import_sdk") {
                    AnamPassthroughBridge.shared.markStreamingFailed()
                }
            case "debugVideo":
                let detail = body["detail"] as? String ?? ""
                print("Anam video metrics: \(detail)")
            case "tapHint":
                let hint = body["detail"] as? String ?? "Tap the avatar area once."
                print("👆 Anam: \(hint)")
            default:
                break
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            print("Anam WKWebView navigation failed: \(error.localizedDescription)")
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            print("Anam WKWebView provisional navigation failed: \(error.localizedDescription)")
        }

        /// Allow WebRTC / media capture for Anam’s video + mic (built-in session).
        @available(iOS 15.0, *)
        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            decisionHandler(.grant)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            AnamPassthroughBridge.shared.beginNewAnamSessionAttempt()
            startSessionTask?.cancel()
            startSessionTask = Task { @MainActor in
                let token: String
                do {
                    token = try await AnamSessionTokenService.fetchSessionToken(context: sessionContext)
                } catch {
                    print("❌ Anam: session token fetch failed: \(error)")
                    await Self.postBridgeError(webView: webView, detail: String(describing: error))
                    return
                }
                guard let tokenData = try? JSONEncoder().encode(token),
                      let tokenLiteral = String(data: tokenData, encoding: .utf8) else {
                    print("❌ Anam: could not encode session token for JS")
                    return
                }
                // WKWebView cannot serialize a Promise as the JS result — use `void` so the completion value is `undefined`.
                let script = "void (async function(){ await window.startAnamSession(\(tokenLiteral)); })();"
                do {
                    try await webView.evaluateJavaScript(script)
                } catch {
                    // Should be rare after `void` fix; log without treating as Anam SDK failure.
                    print("❌ Anam: evaluateJavaScript failed: \(error)")
                }
            }
        }

        /// Post error to the same bridge used by AnamPlayer.html (JSON-safe detail string).
        private static func postBridgeError(webView: WKWebView, detail: String) async {
            guard let enc = try? JSONEncoder().encode(detail),
                  let jsonString = String(data: enc, encoding: .utf8) else { return }
            let js = """
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.anamEvents) {
              window.webkit.messageHandlers.anamEvents.postMessage({ type: 'error', detail: \(jsonString) });
            }
            """
            try? await webView.evaluateJavaScript(js)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> AnamAvatarWebContainer {
        context.coordinator.sessionContext = sessionContext
        let config = WKWebViewConfiguration()
        // Avoid persisting CDN / WebKit cache for this embed — reduces “old AnamPlayer behavior” after HTML updates.
        config.websiteDataStore = .nonPersistent()
        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: "anamEvents")
        config.userContentController = userContentController
        config.allowsInlineMediaPlayback = true
        // Empty = no user gesture required for inline video / WebRTC MediaStream autoplay (must set before WKWebView init).
        config.mediaTypesRequiringUserActionForPlayback = []
        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = true
        config.defaultWebpagePreferences = pagePrefs
        if #available(iOS 15.4, *) {
            config.preferences.isElementFullscreenEnabled = false
        }

        let webView = WKWebView(frame: .zero, configuration: config)
        #if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true // Safari → Develop → simulator/device → inspect console & network
        }
        #endif
        // Transparent page (AnamPlayer.html) so café background can show behind the avatar.
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        AnamPassthroughBridge.shared.webView = webView

        // We use loadHTMLString (not loadFileURL): secure origin for WebRTC + avoids file:// quirks.
        // System log "Could not create a sandbox extension for … LayRuna.app" often appears anyway; if JS runs (Anam metrics), the page loaded.
        // Keep in sync with `LAYRUNA_ANAM_HTML_REVISION` inside AnamPlayer.html (proves the built app embedded the latest file).
        let expectedAnamHtmlRevision = "20260223-v5"
        if let path = Bundle.main.path(forResource: "AnamPlayer", ofType: "html"),
           let html = try? String(contentsOfFile: path, encoding: .utf8),
           let baseURL = URL(string: "https://cdn.jsdelivr.net/") {
            if html.contains(expectedAnamHtmlRevision) {
                print("✅ Anam: AnamPlayer.html bundle revision \(expectedAnamHtmlRevision) OK (\(path))")
            } else {
                print("⚠️ Anam: AnamPlayer.html in app bundle is missing revision \(expectedAnamHtmlRevision) — Clean Build Folder, delete the app from the device, then Build & Run (stale resource copy).")
            }
            webView.loadHTMLString(html, baseURL: baseURL)
        } else {
            print("❌ Anam: AnamPlayer.html missing from app bundle — add Resources/AnamPlayer.html to the LayRuna target.")
        }

        let container = AnamAvatarWebContainer(webView: webView)
        #if DEBUG
        container.layer.borderColor = UIColor.systemOrange.withAlphaComponent(0.6).cgColor
        container.layer.borderWidth = 1
        #endif
        return container
    }

    func updateUIView(_ uiView: AnamAvatarWebContainer, context: Context) {
        context.coordinator.sessionContext = sessionContext
        uiView.setNeedsLayout()
        uiView.webView.setNeedsLayout()
    }

    static func dismantleUIView(_ uiView: AnamAvatarWebContainer, coordinator: Coordinator) {
        coordinator.startSessionTask?.cancel()
        AnamPassthroughBridge.shared.markJsSessionReady(false)
        uiView.webView.configuration.userContentController.removeScriptMessageHandler(forName: "anamEvents")
        if AnamPassthroughBridge.shared.webView === uiView.webView {
            AnamPassthroughBridge.shared.webView = nil
        }
    }
}
