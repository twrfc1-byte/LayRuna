//
//  LayRunaSceneKitAvatar.swift
//  LayRuna
//
//  Native SceneKit 3D avatar renderer using GLTFKit2
//  Ready Player Me–style tutors (bundled GLB). Transparent background for café.
//  Visual polish: 4× MSAA (iOS max), jitter, 60 Hz lip sync, SCNAction idle breathing, subtle DOF, PBR materials.

import SwiftUI
import SceneKit
import GLTFKit2
import QuartzCore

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

// MARK: - SceneKit Avatar View

struct LayRunaSceneKitAvatarView: UIViewRepresentable {
    let avatarId: String
    @Binding var isSpeaking: Bool
    @Binding var mood: TutorAvatarMood
    var audioLevel: CGFloat = 0
    
    func makeUIView(context: Context) -> SCNView {
        let sceneView = SCNView()
        
        // ========== TRANSPARENT BACKGROUND ==========
        sceneView.backgroundColor = .clear
        sceneView.isOpaque = false
        sceneView.allowsCameraControl = false
        sceneView.autoenablesDefaultLighting = false
        // iOS SCNView supports up to 4× MSAA (8× is macOS-only in SceneKit).
        sceneView.antialiasingMode = .multisampling4X
        sceneView.isJitteringEnabled = true
        sceneView.contentScaleFactor = min(UIScreen.main.scale, 3.0)
        sceneView.preferredFramesPerSecond = 60
        
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        sceneView.scene = scene
        
        // ========== CAMERA (portrait framing + subtle depth of field) ==========
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 38
        cameraNode.camera?.zNear = 0.01
        cameraNode.camera?.zFar = 100
        cameraNode.position = SCNVector3(x: 0, y: 1.60, z: 1.0)
        let focusTarget = SCNVector3(x: 0, y: 1.55, z: 0)
        cameraNode.look(at: focusTarget)
        // Soft DOF: background café art slightly softer than the face (tune fStop lower = stronger blur)
        cameraNode.camera?.wantsDepthOfField = true
        cameraNode.camera?.sensorHeight = 22
        cameraNode.camera?.fStop = 5.6
        cameraNode.camera?.focusDistance = 1.02
        scene.rootNode.addChildNode(cameraNode)
        
        // Lighting: match café window direction (warm upper-left key), plus soft fill and subtle rim.
        
        // Key — warm window-like light from upper-left/front (matches café background)
        let sunLight = SCNNode()
        sunLight.light = SCNLight()
        sunLight.light?.type = .directional
        sunLight.light?.intensity = 760
        sunLight.light?.castsShadow = false
        sunLight.light?.color = UIColor(red: 1.0, green: 0.95, blue: 0.88, alpha: 1.0)
        sunLight.position = SCNVector3(x: -0.82, y: 2.12, z: 0.95)
        sunLight.look(at: focusTarget)
        scene.rootNode.addChildNode(sunLight)
        
        // Fill — frontal soft lift so shadows stay natural, not flat
        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.intensity = 300
        fillLight.light?.color = UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1.0)
        fillLight.position = SCNVector3(x: 0.25, y: 1.62, z: 1.15)
        fillLight.look(at: focusTarget)
        scene.rootNode.addChildNode(fillLight)
        
        // Bounce — warm floor/wall reflection
        let bounceLight = SCNNode()
        bounceLight.light = SCNLight()
        bounceLight.light?.type = .directional
        bounceLight.light?.intensity = 200
        bounceLight.light?.color = UIColor(red: 0.99, green: 0.93, blue: 0.86, alpha: 1.0)
        bounceLight.position = SCNVector3(x: 0.65, y: 1.35, z: 0.72)
        bounceLight.look(at: focusTarget)
        scene.rootNode.addChildNode(bounceLight)
        
        // Rim — subtle warm gold from behind-right for separation
        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 95
        rimLight.light?.color = UIColor(red: 1.0, green: 0.86, blue: 0.62, alpha: 1.0)
        rimLight.position = SCNVector3(x: 0.95, y: 1.86, z: -0.55)
        rimLight.look(at: focusTarget)
        scene.rootNode.addChildNode(rimLight)
        
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 92
        ambient.light?.color = UIColor(red: 0.86, green: 0.84, blue: 0.82, alpha: 1.0)
        scene.rootNode.addChildNode(ambient)
        
        // Load avatar
        context.coordinator.loadAvatar(into: scene, avatarId: avatarId)
        context.coordinator.sceneView = sceneView
        context.coordinator.startIdleAnimations()
        
        return sceneView
    }
    
    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.updateSpeakingState(isSpeaking: isSpeaking, audioLevel: audioLevel)
        context.coordinator.updateExpression(mood: mood)
    }
    
    func makeCoordinator() -> Coordinator { Coordinator() }
    
    // MARK: - Coordinator
    
    class Coordinator {
        var sceneView: SCNView?
        var avatarNode: SCNNode?
        var morpherNodes: [(node: SCNNode, morpher: SCNMorpher)] = []
        var blendShapeIndices: [String: Int] = [:]
        
        var lipSyncDisplayLink: CADisplayLink?
        var blinkTimer: Timer?
        
        private static let idleBreathActionKey = "layruna_idleBreath"
        private var didApplyFramingOffset = false
        private var currentMouthOpen: CGFloat = 0
        private var targetMouthOpen: CGFloat = 0
        private var isSpeaking: Bool = false
        
        // IMPROVED: Natural lip sync state
        private var currentViseme: String = "neutral"
        private var visemeHoldTime: Int = 0
        private var visemeTransitionProgress: CGFloat = 0
        private var previousVisemeWeights: [String: CGFloat] = [:]
        private var targetVisemeWeights: [String: CGFloat] = [:]
        private var speechIntensity: CGFloat = 0
        private var lastAudioLevels: [CGFloat] = []  // Rolling average for smoother response
        
        // Viseme definitions with natural weights - SUBTLE version
        private let visemeGroups: [[String: CGFloat]] = [
            // Neutral / rest
            ["jawOpen": 0, "mouthOpen": 0],
            // AA sound (open) - reduced
            ["jawOpen": 0.35, "mouthOpen": 0.25, "viseme_aa": 0.4],
            // EE sound (wide) - reduced
            ["jawOpen": 0.15, "viseme_E": 0.35, "mouthSmileLeft": 0.1, "mouthSmileRight": 0.1],
            // OH sound (round) - reduced
            ["jawOpen": 0.28, "viseme_O": 0.4, "mouthPucker": 0.15],
            // OO sound (pursed) - reduced
            ["jawOpen": 0.12, "viseme_U": 0.3, "mouthPucker": 0.25],
            // MM/PP sound (closed)
            ["jawOpen": 0.03, "mouthClose": 0.2, "mouthPressLeft": 0.12, "mouthPressRight": 0.12],
            // FF/VV sound - reduced
            ["jawOpen": 0.1, "mouthOpen": 0.08, "viseme_FF": 0.3],
            // TH sound - reduced
            ["jawOpen": 0.12, "mouthOpen": 0.1, "viseme_TH": 0.25],
            // Light open (transitional) - reduced
            ["jawOpen": 0.18, "mouthOpen": 0.12],
        ]
        
        func loadAvatar(into scene: SCNScene, avatarId: String) {
            guard let avatar = LayRunaTutorAvatarLibrary.avatar(for: avatarId),
                  let modelURL = avatar.modelURL else {
                print("❌ Could not find avatar model for: \(avatarId)")
                loadFallbackAvatar(into: scene)
                return
            }
            
            print("📦 Loading half-body avatar: \(modelURL.path)")
            
            GLTFAsset.load(with: modelURL, options: [:]) { [weak self] (progress, status, asset, error, _) in
                guard let self = self else { return }
                
                if let error = error {
                    print("❌ GLTFKit2 error: \(error)")
                    DispatchQueue.main.async { self.loadFallbackAvatar(into: scene) }
                    return
                }
                
                guard status == .complete, let asset = asset else { return }
                
                DispatchQueue.main.async {
                    let scnScene = SCNScene(gltfAsset: asset)
                    
                    for childNode in scnScene.rootNode.childNodes {
                        scene.rootNode.addChildNode(childNode)
                        if self.avatarNode == nil {
                            self.avatarNode = childNode
                        }
                    }
                    self.applyPortraitFramingOffsetIfNeeded()
                    
                    // DEBUG: Print bounding box
                    let (minBound, maxBound) = scene.rootNode.boundingBox
                    print("📦 Full-body avatar bounding box:")
                    print("   Min: x=\(minBound.x), y=\(minBound.y), z=\(minBound.z)")
                    print("   Max: x=\(maxBound.x), y=\(maxBound.y), z=\(maxBound.z)")
                    print("   Height: \(maxBound.y - minBound.y)")
                    
                    self.findMorphTargets(in: scene.rootNode)
                    self.enhanceMaterials(in: scene.rootNode)
                    self.startIdleBreathingIfPossible()
                    
                    print("✅ Full-body avatar loaded: \(avatarId)")
                    print("   Found \(self.blendShapeIndices.count) blend shapes")
                }
            }
        }
        
        /// Consistent PBR response for RPM GLBs (anisotropy isn’t on SCNMaterial in this target SDK).
        private func enhanceMaterials(in node: SCNNode) {
            if let geometry = node.geometry {
                for material in geometry.materials {
                    material.lightingModel = .physicallyBased
                }
            }
            for child in node.childNodes {
                enhanceMaterials(in: child)
            }
        }
        
        /// Drops the avatar slightly in frame so cutoffs don't expose the arms awkwardly.
        private func applyPortraitFramingOffsetIfNeeded() {
            guard let node = avatarNode else { return }
            if didApplyFramingOffset { return }
            node.position.y -= 0.085
            didApplyFramingOffset = true
        }

        /// Smooth idle: easeInOut breathing on Y (no janky Timer stepping).
        private func startIdleBreathingIfPossible() {
            guard let node = avatarNode else { return }
            node.removeAction(forKey: Self.idleBreathActionKey)
            let rise = SCNAction.moveBy(x: 0, y: 0.004, z: 0, duration: 3.4)
            rise.timingMode = .easeInEaseOut
            let fall = SCNAction.moveBy(x: 0, y: -0.004, z: 0, duration: 3.4)
            fall.timingMode = .easeInEaseOut
            let loop = SCNAction.repeatForever(SCNAction.sequence([rise, fall]))
            node.runAction(loop, forKey: Self.idleBreathActionKey)
        }
        
        private func loadFallbackAvatar(into scene: SCNScene) {
            print("⚠️ Loading fallback sphere avatar")
            
            let sphere = SCNSphere(radius: 0.3)
            sphere.firstMaterial?.diffuse.contents = UIColor.systemPurple
            
            let sphereNode = SCNNode(geometry: sphere)
            sphereNode.position = SCNVector3(0, 1.5, 0)
            scene.rootNode.addChildNode(sphereNode)
            
            avatarNode = sphereNode
            startIdleBreathingIfPossible()
        }
        
        private func findMorphTargets(in node: SCNNode) {
            if let morpher = node.morpher {
                morpherNodes.append((node: node, morpher: morpher))
                for i in 0..<morpher.targets.count {
                    if let name = morpher.targets[i].name {
                        blendShapeIndices[name] = i
                    }
                }
            }
            for child in node.childNodes {
                findMorphTargets(in: child)
            }
        }
        
        // MARK: - Animations
        
        func startIdleAnimations() {
            // 60 Hz lip-sync interpolation (smoother than 30 Hz Timer)
            let link = CADisplayLink(target: DisplayLinkProxy { [weak self] in
                self?.interpolateLipSync()
            }, selector: #selector(DisplayLinkProxy.tick))
            if #available(iOS 15.0, *) {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            }
            link.add(to: .main, forMode: .common)
            lipSyncDisplayLink = link
            
            scheduleNextBlink()
        }
        
        private func scheduleNextBlink() {
            let interval = Double.random(in: 2.5...5.0)
            blinkTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
                self?.performBlink()
            }
        }
        
        private func performBlink() {
            let blinkShapes = ["eyeBlinkLeft", "eyeBlinkRight"]
            
            guard blinkShapes.contains(where: { blendShapeIndices[$0] != nil }) else {
                scheduleNextBlink()
                return
            }
            
            // Close eyes smoothly
            animateBlendShapes(blinkShapes, to: 1.0, duration: 0.07)
            
            // Open after brief pause
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.animateBlendShapes(blinkShapes, to: 0.0, duration: 0.09)
                self?.scheduleNextBlink()
            }
        }
        
        // MARK: - Natural Lip Sync
        
        func updateSpeakingState(isSpeaking: Bool, audioLevel: CGFloat) {
            let wasSpeak = self.isSpeaking
            self.isSpeaking = isSpeaking
            
            // Rolling average of audio levels for smoother response
            lastAudioLevels.append(audioLevel)
            if lastAudioLevels.count > 4 {
                lastAudioLevels.removeFirst()
            }
            let smoothedAudio = lastAudioLevels.reduce(0, +) / CGFloat(lastAudioLevels.count)
            
            if isSpeaking {
                // Map audio level to speech intensity with natural curve
                speechIntensity = pow(smoothedAudio, 0.7) * 0.9  // Reduced from 1.2
                speechIntensity = min(max(speechIntensity, 0.08), 0.85)  // Lower max
                
                // Set target mouth open based on intensity - MORE SUBTLE
                targetMouthOpen = speechIntensity * 0.5  // Reduced from 0.75
            } else {
                speechIntensity = 0
                targetMouthOpen = 0
                
                // Reset when stopping
                if wasSpeak {
                    resetMouthToNeutral()
                }
            }
        }
        
        private func interpolateLipSync() {
            // Faster response when speaking, slower close
            let smoothing: CGFloat = isSpeaking ? 0.35 : 0.12
            currentMouthOpen += (targetMouthOpen - currentMouthOpen) * smoothing
            
            if isSpeaking {
                applyNaturalLipSync()
            } else {
                // Smoothly return to neutral
                applyMouthShape(openAmount: currentMouthOpen)
            }
        }
        
        private func applyNaturalLipSync() {
            // Decrement hold time
            visemeHoldTime -= 1
            
            // Time to pick a new viseme?
            if visemeHoldTime <= 0 {
                selectNextViseme()
            }
            
            // Advance transition
            visemeTransitionProgress += 0.15  // ~6 frames to full transition
            visemeTransitionProgress = min(visemeTransitionProgress, 1.0)
            
            // Apply blended viseme weights
            applyBlendedVisemes()
            
            // Add micro-movements for realism
            applyMicroMovements()
        }
        
        private func selectNextViseme() {
            // Save current weights as previous
            previousVisemeWeights = targetVisemeWeights
            
            // Select viseme based on speech intensity
            let visemeIndex: Int
            if speechIntensity > 0.7 {
                // High intensity: open vowels (AA, OH)
                visemeIndex = [1, 3, 1, 8].randomElement()!
            } else if speechIntensity > 0.4 {
                // Medium intensity: varied sounds
                visemeIndex = [1, 2, 3, 4, 8, 8].randomElement()!
            } else if speechIntensity > 0.15 {
                // Low intensity: subtle movements
                visemeIndex = [2, 4, 5, 8, 8].randomElement()!
            } else {
                // Very low: near closed or light open
                visemeIndex = [5, 8, 0].randomElement()!
            }
            
            // Get target viseme weights
            targetVisemeWeights = visemeGroups[visemeIndex]
            
            // Scale weights by speech intensity
            for (key, value) in targetVisemeWeights {
                targetVisemeWeights[key] = value * (0.5 + speechIntensity * 0.5)
            }
            
            // Reset transition
            visemeTransitionProgress = 0
            
            // Random hold time (faster changes at higher intensity)
            let baseHold = speechIntensity > 0.5 ? 3 : 5
            visemeHoldTime = baseHold + Int.random(in: 0...3)
        }
        
        private func applyBlendedVisemes() {
            // Smooth easing curve for transition
            let t = easeInOutCubic(visemeTransitionProgress)
            
            // Collect all unique blend shape names
            var allShapes = Set(previousVisemeWeights.keys)
            allShapes.formUnion(targetVisemeWeights.keys)
            
            // Apply interpolated weights
            for shapeName in allShapes {
                let prevWeight = previousVisemeWeights[shapeName] ?? 0
                let targetWeight = targetVisemeWeights[shapeName] ?? 0
                let blendedWeight = prevWeight + (targetWeight - prevWeight) * t
                
                if let idx = blendShapeIndices[shapeName] {
                    setBlendShapeWeight(idx, weight: blendedWeight)
                }
            }
        }
        
        private func applyMicroMovements() {
            // Subtle random movements for organic feel
            let microIntensity = speechIntensity * 0.15
            
            // Slight asymmetric lip movement
            if let idx = blendShapeIndices["mouthLeft"] {
                let micro = CGFloat.random(in: -0.5...0.5) * microIntensity
                setBlendShapeWeight(idx, weight: max(0, micro))
            }
            if let idx = blendShapeIndices["mouthRight"] {
                let micro = CGFloat.random(in: -0.5...0.5) * microIntensity
                setBlendShapeWeight(idx, weight: max(0, micro))
            }
            
            // Very subtle cheek movement during speech
            if speechIntensity > 0.5 {
                let cheekPuff = CGFloat.random(in: 0...0.1) * speechIntensity
                if let idx = blendShapeIndices["cheekPuff"] {
                    setBlendShapeWeight(idx, weight: cheekPuff)
                }
            }
        }
        
        private func easeInOutCubic(_ t: CGFloat) -> CGFloat {
            if t < 0.5 {
                return 4 * t * t * t
            } else {
                return 1 - pow(-2 * t + 2, 3) / 2
            }
        }
        
        private func resetMouthToNeutral() {
            // Clear all mouth-related blend shapes smoothly
            let mouthShapes = [
                "jawOpen", "mouthOpen", "mouthClose",
                "viseme_aa", "viseme_E", "viseme_O", "viseme_U", "viseme_FF", "viseme_TH",
                "mouthPucker", "mouthSmileLeft", "mouthSmileRight",
                "mouthPressLeft", "mouthPressRight", "mouthLeft", "mouthRight",
                "cheekPuff"
            ]
            
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.15
            
            for shapeName in mouthShapes {
                if let idx = blendShapeIndices[shapeName] {
                    for (_, morpher) in morpherNodes {
                        morpher.setWeight(0, forTargetAt: idx)
                    }
                }
            }
            
            SCNTransaction.commit()
            
            previousVisemeWeights = [:]
            targetVisemeWeights = [:]
        }
        
        private func applyMouthShape(openAmount: CGFloat) {
            // Simple fallback for non-speaking state
            if let idx = blendShapeIndices["jawOpen"] {
                setBlendShapeWeight(idx, weight: openAmount * 0.5)
            }
            if let idx = blendShapeIndices["mouthOpen"] {
                setBlendShapeWeight(idx, weight: openAmount * 0.3)
            }
        }
        
        private func setBlendShapeWeight(_ index: Int, weight: CGFloat) {
            for (_, morpher) in morpherNodes {
                morpher.setWeight(weight, forTargetAt: index)
            }
        }
        
        // MARK: - Expressions
        
        func updateExpression(mood: TutorAvatarMood) {
            // Don't override mouth during speaking
            let mouthShapes = ["mouthSmileLeft", "mouthSmileRight", "mouthFrownLeft", "mouthFrownRight"]
            
            switch mood {
            case .happy:
                animateBlendShapes(["mouthSmileLeft", "mouthSmileRight"], to: 0.5, duration: 0.3)
                animateBlendShapes(["cheekSquintLeft", "cheekSquintRight"], to: 0.25, duration: 0.3)
                animateBlendShapes(["browInnerUp"], to: 0.1, duration: 0.3)
                
            case .encouraging:
                animateBlendShapes(["mouthSmileLeft", "mouthSmileRight"], to: 0.35, duration: 0.3)
                animateBlendShapes(["browInnerUp"], to: 0.2, duration: 0.3)
                animateBlendShapes(["browOuterUpLeft", "browOuterUpRight"], to: 0.15, duration: 0.3)
                
            case .thinking:
                animateBlendShapes(["browInnerUp"], to: 0.3, duration: 0.3)
                animateBlendShapes(["eyeLookUpLeft", "eyeLookUpRight"], to: 0.15, duration: 0.3)
                animateBlendShapes(["mouthPucker"], to: 0.1, duration: 0.3)
                
            case .listening:
                animateBlendShapes(["browOuterUpLeft", "browOuterUpRight"], to: 0.12, duration: 0.3)
                animateBlendShapes(["mouthSmileLeft", "mouthSmileRight"], to: 0.15, duration: 0.3)
                
            case .concerned:
                animateBlendShapes(["browInnerUp"], to: 0.35, duration: 0.3)
                animateBlendShapes(["mouthFrownLeft", "mouthFrownRight"], to: 0.2, duration: 0.3)
                
            case .neutral:
                resetExpressions()
            }
        }
        
        private func animateBlendShapes(_ names: [String], to weight: CGFloat, duration: TimeInterval) {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = duration
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            
            for name in names {
                if let idx = blendShapeIndices[name] {
                    for (_, morpher) in morpherNodes {
                        morpher.setWeight(weight, forTargetAt: idx)
                    }
                }
            }
            
            SCNTransaction.commit()
        }
        
        private func resetExpressions() {
            let shapes = [
                "mouthSmileLeft", "mouthSmileRight",
                "mouthFrownLeft", "mouthFrownRight",
                "browInnerUp", "browOuterUpLeft", "browOuterUpRight",
                "cheekSquintLeft", "cheekSquintRight",
                "eyeLookUpLeft", "eyeLookUpRight",
                "mouthPucker"
            ]
            animateBlendShapes(shapes, to: 0.0, duration: 0.25)
        }
        
        deinit {
            lipSyncDisplayLink?.invalidate()
            blinkTimer?.invalidate()
            avatarNode?.removeAction(forKey: Self.idleBreathActionKey)
        }
    }
}

// MARK: - Display link proxy (CADisplayLink needs a NSObject target)

private final class DisplayLinkProxy: NSObject {
    private let handler: () -> Void
    
    init(_ handler: @escaping () -> Void) {
        self.handler = handler
        super.init()
    }
    
    @objc func tick() {
        handler()
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        // Test with a colorful background to verify transparency
        LinearGradient(colors: [.purple, .blue], startPoint: .top, endPoint: .bottom)
        
        LayRunaSceneKitAvatarView(
            avatarId: "sofia",
            isSpeaking: .constant(true),
            mood: .constant(.happy),
            audioLevel: 0.5
        )
        .frame(height: 350)
    }
}
