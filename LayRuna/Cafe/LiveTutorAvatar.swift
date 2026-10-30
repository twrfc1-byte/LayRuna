//
//  LiveTutorAvatar.swift
//  LayRuna
//
//  Premium live tutor (Anam). Same design as the web app: the tutor brain and ElevenLabs voice
//  stay LayRuna's; the tutor's MP3 is converted to 16 kHz PCM and streamed into Anam's live face
//  (audio passthrough). Anam's SDK is bundled (Resources/anam-sdk.js) and runs in a WKWebView
//  with no microphone, so it never competes with the app's speech recognition for the mic.
//
//  Why the first attempt failed: app code deactivated / reconfigured AVAudioSession between every
//  clip and recording, which stops WebKit's WebRTC audio and video. While a live session is held,
//  `LiveAudioSession.isHeld` makes those call sites keep one active .playAndRecord session instead.
//

import AVFoundation
import Combine
import Supabase
import SwiftUI
import WebKit

// MARK: - Audio session hold

/// Thread-safe flag read from any queue by code that touches AVAudioSession.
final class LiveAudioSession: @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var held = false

    /// True while the live tutor is connecting or on screen: never deactivate the session then.
    nonisolated static var isHeld: Bool {
        lock.lock(); defer { lock.unlock() }
        return held
    }

    nonisolated static func setHeld(_ value: Bool) {
        lock.lock(); held = value; lock.unlock()
    }

    /// One session that serves playback (WebRTC) and recording (speech recognition) at once.
    /// `.mixWithOthers` is essential: the web view's media audio runs as its own session, and two
    /// non-mixable sessions interrupt each other — that silenced the Café microphone while the
    /// live tutor was on screen.
    nonisolated static let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]

    nonisolated static func ensurePlayAndRecord() {
        let session = AVAudioSession.sharedInstance()
        do {
            if session.category != .playAndRecord || session.mode != .default || !session.categoryOptions.contains(.mixWithOthers) {
                try session.setCategory(.playAndRecord, mode: .default, options: options)
            }
            try session.setActive(true)
        } catch {
            print("⚠️ Live tutor: audio session setup failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Controller

@MainActor
final class LiveTutorController: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = LiveTutorController()

    /// `unavailable`: the live tutor couldn't start — keep the new tutor's picture (never the old 3D one)
    /// and play her voice on the phone.
    enum State: Equatable { case off, connecting, live, unavailable }

    @Published private(set) var state: State = .off
    @Published private(set) var isSpeaking = false
    /// Still picture of the same live avatar, shown while the video connects (no "old tutor" flash).
    @Published private(set) var previewImage: URL?

    /// True when the live tutor (or its waiting / picture screen) covers the 3D tutor.
    var coversTutor: Bool { state != .off }
    /// Server audio comes back as Anam PCM only while the live face is (or is about to be) speaking.
    var wantsPCM: Bool { state == .connecting || state == .live }

    @Published private(set) var webView: WKWebView?
    /// Page waiting to load until the web view is actually on screen (WebKit won't draw WebRTC
    /// video for a page that started while off screen — the "frozen tutor" bug).
    private var pendingHTML: String?
    private var inputReady = false
    private var startTask: Task<Void, Never>?
    private var speechWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var finishedSpeech: Set<Int> = []
    private var nextSpeechId = 0
    private var personalityId: String?
    private var watchdog: Task<Void, Never>?
    private var pendingStop: Task<Void, Never>?
    private var busyRetries = 0

    /// The tutor's ElevenLabs audio goes to the live face only when it's actually showing.
    var canSpeak: Bool { state == .live && inputReady }

    // MARK: Lifecycle

    /// Starts a live session for this tutor (Premium only). No-op if one is already running —
    /// including one that's still in its short goodbye after a screen closed (see `stop()`).
    func start(personalityId: String) {
        guard UserSession.shared.subscriptionManager.subscriptionTier == .premium else { return }
        if state == .connecting || state == .live, self.personalityId == personalityId {
            if pendingStop != nil { print("ℹ️ Live tutor: screen reopened — keeping the session") }
            pendingStop?.cancel(); pendingStop = nil
            return
        }
        teardown()
        self.personalityId = personalityId
        previewImage = UserDefaults.standard.string(forKey: Self.imageKey(personalityId)).flatMap(URL.init(string:))
        state = .connecting
        LiveAudioSession.setHeld(true)
        LiveAudioSession.ensurePlayAndRecord()
        busyRetries = 0
        connect(personalityId: personalityId)
    }

    private func connect(personalityId: String) {
        startTask = Task { [weak self] in
            guard let self else { return }
            do {
                let (token, image) = try await Self.fetchSessionToken(personalityId: personalityId)
                guard !Task.isCancelled, self.state == .connecting else { return }
                if let image {
                    UserDefaults.standard.set(image, forKey: Self.imageKey(personalityId))
                    self.previewImage = URL(string: image)
                }
                try self.loadPlayer(token: token)
                // Give up quietly (her picture stays) if the stream never starts.
                self.watchdog?.cancel()
                self.watchdog = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    guard let self, !Task.isCancelled, self.state == .connecting else { return }
                    print("⚠️ Live tutor: no video after 30 s — showing her picture, voice on the phone")
                    self.giveUp()
                }
            } catch {
                print("ℹ️ Live tutor unavailable: \(error.localizedDescription)")
                // Not Premium / not configured → portrait only; a real failure → keep her picture.
                if case LiveTutorError.server(let status, _) = error, status == 403 || status == 404 || status == 503 { self.teardown() } else { self.giveUp() }
            }
        }
    }

    /// Anam is still closing the previous session (one live session at a time on the plan):
    /// keep the waiting screen up and try again shortly instead of falling back to the picture.
    private func retryWhileBusy() -> Bool {
        guard busyRetries < 4, let personalityId else { return false }
        busyRetries += 1
        print("⏳ Live tutor: previous session still closing — retry \(busyRetries) in 3 s")
        closePage()
        state = .connecting
        startTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, !Task.isCancelled, self.state == .connecting, self.personalityId == personalityId else { return }
            self.connect(personalityId: personalityId)
        }
        return true
    }

    /// The live tutor failed mid-lesson: close the connection but keep showing the new tutor's
    /// picture; her voice plays from the phone until the screen closes.
    func giveUp() {
        let image = previewImage
        teardown()
        previewImage = image
        state = .unavailable
    }

    /// A screen with the tutor closed. The session ends after a short grace period, so a screen
    /// that's immediately shown again (SwiftUI rebuilding a cover, lesson → recap) keeps the same
    /// live tutor instead of opening a second session — which Anam refuses while the first closes.
    func stop() {
        guard state != .off else { return }
        finishSpeaking()
        webView?.evaluateJavaScript("window.layrunaInterrupt && window.layrunaInterrupt()", completionHandler: nil)
        pendingStop?.cancel()
        pendingStop = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, !Task.isCancelled else { return }
            self.pendingStop = nil
            self.teardown()
        }
    }

    /// Ends the session now (Anam bills while it's open) and releases the audio session.
    func teardown() {
        pendingStop?.cancel(); pendingStop = nil
        startTask?.cancel(); startTask = nil
        watchdog?.cancel(); watchdog = nil
        finishSpeaking()
        closePage()
        personalityId = nil
        previewImage = nil
        state = .off
        LiveAudioSession.setHeld(false)
    }

    /// Closes the Anam connection and the page, keeping the controller's tutor/state.
    private func closePage() {
        if let webView {
            webView.evaluateJavaScript("window.layrunaStop && window.layrunaStop()", completionHandler: nil)
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "live")
            webView.navigationDelegate = nil
            // Let the stop message go out before the page is torn down.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { webView.loadHTMLString("", baseURL: nil) }
        }
        webView = nil
        pendingHTML = nil
        inputReady = false
    }

    // MARK: Speaking

    /// Plays ElevenLabs MP3 through the live face. Returns false if it couldn't (caller plays it locally).
    /// Resolves when the tutor has actually finished saying it, so lessons stay in step with her.
    func speak(mp3 data: Data) async -> Bool {
        // A line that arrives while she's still connecting waits briefly, so it's said by the live tutor.
        if state == .connecting { await waitUntilLive(seconds: 8) }
        guard canSpeak else {
            if state != .off { print("ℹ️ Live tutor: line played on phone speaker (state=\(state), audioReady=\(inputReady))") }
            return false
        }
        let pcm: Data
        do {
            pcm = try await Task.detached(priority: .userInitiated) { try LiveTutorPCM.pcm16kMono(fromMP3: data) }.value
        } catch {
            print("⚠️ Live tutor: audio conversion failed: \(error.localizedDescription)")
            return false
        }
        return await speak(pcm16k: pcm)
    }

    /// Plays 16 kHz mono s16le PCM (exactly what the web app sends — straight from the server).
    func speak(pcm16k pcm: Data) async -> Bool {
        if state == .connecting { await waitUntilLive(seconds: 8) }
        guard canSpeak, let webView, !pcm.isEmpty else {
            if state != .off { print("ℹ️ Live tutor: line played on phone speaker (state=\(state), audioReady=\(inputReady))") }
            return false
        }

        finishSpeaking()
        nextSpeechId += 1
        let id = nextSpeechId
        let durMs = Int(Double(pcm.count) / 32.0)   // 32 000 bytes per second
        let js = "window.layrunaPlay('\(pcm.base64EncodedString())', \(id), \(durMs))"
        let accepted = (try? await webView.evaluateJavaScript(js)) as? Bool ?? false
        guard accepted else { print("⚠️ Live tutor: page refused the line — played on phone speaker"); return false }
        print("🗣️ Live tutor: speaking \(durMs) ms")

        isSpeaking = true
        // Safety net in case "speechEnd" never arrives (page reload, network drop).
        let safety = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(durMs + 9_000) * 1_000_000)
            self?.speechEnded(id)
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            if finishedSpeech.remove(id) != nil { c.resume() } else { speechWaiters[id] = c }
        }
        safety.cancel()
        if id == nextSpeechId { isSpeaking = false }
        return true
    }

    /// Cuts the tutor off mid-sentence (e.g. the learner starts talking or the screen changes).
    func interrupt() {
        guard state != .off else { return }
        webView?.evaluateJavaScript("window.layrunaInterrupt && window.layrunaInterrupt()", completionHandler: nil)
        finishSpeaking()
    }

    private func speechEnded(_ id: Int) {
        if let c = speechWaiters.removeValue(forKey: id) { c.resume() } else if id == nextSpeechId { finishedSpeech.insert(id) }
    }

    private func finishSpeaking() {
        let waiters = speechWaiters
        speechWaiters.removeAll()
        finishedSpeech.removeAll()
        waiters.values.forEach { $0.resume() }
        isSpeaking = false
    }

    private func waitUntilLive(seconds: Double) async {
        let deadline = Date().addingTimeInterval(seconds)
        while state == .connecting, Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private static func imageKey(_ personalityId: String) -> String { "live_tutor_image_\(personalityId)" }

    // MARK: Web view

    private func loadPlayer(token: String) throws {
        guard let htmlURL = Bundle.main.url(forResource: "AnamLive", withExtension: "html"),
              let sdkURL = Bundle.main.url(forResource: "anam-sdk", withExtension: "js") else {
            throw LiveTutorError.missingResources
        }
        let template = try String(contentsOf: htmlURL, encoding: .utf8)
        let sdk = try String(contentsOf: sdkURL, encoding: .utf8)
        let tokenData = try JSONEncoder().encode(token)
        let tokenLiteral = String(data: tokenData, encoding: .utf8) ?? "\"\""
        let html = template
            .replacingOccurrences(of: "/*ANAM_SDK*/", with: sdk)
            .replacingOccurrences(of: "__TOKEN__", with: tokenLiteral)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []   // autoplay video + audio without a tap
        config.userContentController.add(self, name: "live")
        if #available(iOS 15.4, *) { config.preferences.isElementFullscreenEnabled = false }

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = self
        #if DEBUG
        if #available(iOS 16.4, *) { web.isInspectable = true }   // Safari → Develop → inspect
        #endif
        webView = web
        pendingHTML = html
        loadIfOnScreen()
    }

    /// Called by `LiveTutorLayer` once the web view is inside a window.
    func loadIfOnScreen() {
        guard let web = webView, web.window != nil, let html = pendingHTML else { return }
        pendingHTML = nil
        print("ℹ️ Live tutor: connecting (web view on screen)")
        // An https base URL gives the page a secure origin, which WebRTC requires.
        web.loadHTMLString(html, baseURL: URL(string: "https://app.layruna.local/"))
    }

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        let detail = body["detail"] as? String ?? ""
        Task { @MainActor in self.handle(type: type, detail: detail) }
    }

    private func handle(type: String, detail: String) {
        guard webView != nil else { return }
        switch type {
        case "ready":
            inputReady = true
        case "live":
            watchdog?.cancel(); watchdog = nil
            if state == .connecting { print("✅ Live tutor: video playing") }
            state = .live
            LiveAudioSession.ensurePlayAndRecord()
        case "frames":
            print("ℹ️ Live tutor video: \(detail)")
        case "speechEnd":
            if let id = Int(detail) { speechEnded(id) }
        case "needsTap":
            print("👆 Live tutor: tap the tutor to start video (\(detail))")
        case "closed":
            print("ℹ️ Live tutor: session closed")
            giveUp()
        case "error":
            print("⚠️ Live tutor error: \(detail)")
            if detail.localizedCaseInsensitiveContains("concurrency"), retryWhileBusy() { return }
            giveUp()
        default:
            break
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.giveUp() }
    }

    // MARK: Session token

    private static func fetchSessionToken(personalityId: String) async throws -> (String, String?) {
        let access = try await LayRunaSupabaseService.shared.client.auth.session.accessToken
        let url = LayRunaConfig.supabaseURL.appendingPathComponent("functions/v1/anam-session-token")
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        request.setValue(LayRunaConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["mode": "session", "tutorId": personalityId])
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard (200..<300).contains(status), let token = obj?["sessionToken"] as? String, !token.isEmpty else {
            throw LiveTutorError.server(status, obj?["code"] as? String ?? obj?["error"] as? String ?? "")
        }
        return (token, obj?["image"] as? String)
    }
}

enum LiveTutorError: LocalizedError {
    case missingResources
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingResources: return "AnamLive.html / anam-sdk.js missing from the app bundle"
        case .server(let status, let code): return "anam-session-token \(status) \(code)"
        }
    }
}

// MARK: - MP3 → PCM

enum LiveTutorPCM {
    /// ElevenLabs MP3 → little-endian 16-bit PCM, 16 kHz mono (Anam audio passthrough format).
    nonisolated static func pcm16kMono(fromMP3 data: Data) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString).mp3")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try AVAudioFile(forReading: url)
        let inFormat = file.processingFormat
        guard let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: inFormat, to: outFormat),
              file.length > 0,
              let inBuffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw LiveTutorError.missingResources
        }
        try file.read(into: inBuffer)

        let capacity = AVAudioFrameCount(ceil(Double(inBuffer.frameLength) * outFormat.sampleRate / inFormat.sampleRate)) + 4096
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { throw LiveTutorError.missingResources }

        var provided = false
        var convertError: NSError?
        var out = Data()
        while true {
            outBuffer.frameLength = 0
            _ = converter.convert(to: outBuffer, error: &convertError) { _, status in
                if provided { status.pointee = .endOfStream; return nil }
                provided = true
                status.pointee = .haveData
                return inBuffer
            }
            if let convertError { throw convertError }
            let frames = Int(outBuffer.frameLength)
            guard frames > 0, let ch = outBuffer.int16ChannelData else { break }
            out.append(UnsafeBufferPointer(start: ch[0], count: frames))
        }
        return out
    }
}

// MARK: - View

/// Hosts the live tutor's web view. Tells the controller when it's in a window so the
/// connection only starts on screen.
final class LiveTutorHostView: UIView {
    weak var controller: LiveTutorController?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { controller?.loadIfOnScreen() }
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        // The live page was moved here from a screen SwiftUI just rebuilt: WebKit may stop drawing
        // the video (her voice keeps going). Nudge the page to restart it once it's on screen.
        guard let web = subview as? WKWebView, web.url != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak web] in
            guard let web, web.window != nil else { return }
            web.evaluateJavaScript("window.layrunaKick && window.layrunaKick()", completionHandler: nil)
        }
    }
}

/// Drop-in layer above the 3D tutor. The web view stays fully visible underneath the
/// "will be with you shortly" screen (an almost-transparent web view can stop drawing video).
struct LiveTutorLayer: UIViewRepresentable {
    @ObservedObject var controller: LiveTutorController = .shared

    func makeUIView(context: Context) -> LiveTutorHostView {
        let host = LiveTutorHostView()
        host.controller = controller
        host.backgroundColor = .clear
        host.clipsToBounds = true
        return host
    }

    func updateUIView(_ host: LiveTutorHostView, context: Context) {
        guard let web = controller.webView else {
            host.subviews.forEach { $0.removeFromSuperview() }
            return
        }
        if web.superview !== host {
            host.subviews.forEach { $0.removeFromSuperview() }
            web.translatesAutoresizingMaskIntoConstraints = false
            web.alpha = 1
            host.addSubview(web)
            NSLayoutConstraint.activate([
                web.topAnchor.constraint(equalTo: host.topAnchor),
                web.bottomAnchor.constraint(equalTo: host.bottomAnchor),
                web.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                web.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            ])
        }
        DispatchQueue.main.async { controller.loadIfOnScreen() }
    }
}

/// Live tutor over the 3D tutor: a "<tutor> will be with you shortly" screen while the video
/// connects (never the 3D tutor), then the live video fades in.
struct LiveTutorOverlay: View {
    @ObservedObject var controller: LiveTutorController = .shared

    private var tutorName: String {
        LayRunaTutorAvatarLibrary.avatar(forPersonality: UserSession.shared.activeTutor.id)?.name ?? "Sofia"
    }

    var body: some View {
        ZStack {
            LiveTutorLayer(controller: controller)
            if controller.state == .connecting {
                waitingScreen.transition(.opacity)
            } else if controller.state == .unavailable {
                pictureScreen.transition(.opacity)
            }
        }
        .allowsHitTesting(controller.state != .off)
        .animation(.easeInOut(duration: 0.4), value: controller.state)
    }

    /// Live tutor unavailable: her picture (or a branded card), never the old 3D tutor.
    private var pictureScreen: some View {
        ZStack {
            LinearGradient(colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primary.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom)
            if let url = controller.previewImage {
                Color.clear.overlay(
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: { Color.clear }
                )
                .clipped()
            } else {
                Text(tutorName)
                    .font(LayRunaTheme.Typography.headline(22))
                    .foregroundColor(.white)
            }
        }
    }

    private var waitingScreen: some View {
        ZStack {
            LinearGradient(colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primary.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom)
            if let url = controller.previewImage {
                // Softened picture of the same live tutor behind the message.
                Color.clear.overlay(
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: .fill).blur(radius: 6).opacity(0.55)
                    } placeholder: { Color.clear }
                )
                .clipped()
            }
            Color.black.opacity(0.25)
            VStack(spacing: 12) {
                ProgressView().tint(.white).scaleEffect(1.2)
                Text("live_tutor.waiting".localized.replacingOccurrences(of: "{name}", with: tutorName))
                    .font(LayRunaTheme.Typography.headline(17))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
