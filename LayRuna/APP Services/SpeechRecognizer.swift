// SpeechRecognizer.swift
// LayRuna
// FIXED: Better audio session handling, format validation, error logging

import Foundation
import Combine
import Speech
import AVFoundation

final class SpeechRecognizer: NSObject, ObservableObject {

    @Published var isRecording: Bool = false
    @Published var lastTranscript: String = ""
    @Published var lastError: String?
    
    // DEBUG: Track recognition attempts
    @Published var recognitionAttempts: Int = 0
    @Published var successfulRecognitions: Int = 0

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "es-ES"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    // Silence detection timer
    private var silenceTimer: Timer?
    private let silenceTimeout: TimeInterval = 2.0

    // Toggle from views
    func toggle(targetPhrase: String) {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    // MARK: - Start

    private func startRecording() {
        // Reset state
        lastError = nil
        lastTranscript = ""
        recognitionAttempts += 1
        
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard let self else { return }
            
            Task { @MainActor in
                switch status {
                case .authorized:
                    print("✅ Speech auth granted")
                    self.beginSession()
                case .denied:
                    print("❌ Speech auth denied")
                    self.lastError = "Speech recognition denied. Please enable in Settings."
                case .restricted:
                    print("❌ Speech auth restricted")
                    self.lastError = "Speech recognition restricted on this device."
                case .notDetermined:
                    print("⚠️ Speech auth not determined")
                    self.lastError = "Speech recognition permission required."
                @unknown default:
                    print("❌ Unknown speech auth status: \(status.rawValue)")
                    self.lastError = "Unknown authorization status."
                }
            }
        }
    }

    private func beginSession() {
        // CRITICAL: Configure audio session BEFORE accessing audio engine
        do {
            let audioSession = AVAudioSession.sharedInstance()
            
            // First deactivate to reset any stuck state
            try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
            Thread.sleep(forTimeInterval: 0.05)
            
            // Configure for recording
            try audioSession.setCategory(
                .playAndRecord,
                mode: .measurement,  // Best for speech recognition
                options: [.duckOthers, .allowBluetoothA2DP, .defaultToSpeaker]
            )
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            
            print("🎤 Audio session configured for recording")
        } catch {
            print("❌ Failed to configure audio session: \(error)")
            lastError = "Audio configuration failed: \(error.localizedDescription)"
            return
        }
        
        // Check recognizer availability
        guard let speechRecognizer = recognizer else {
            print("❌ No speech recognizer available")
            lastError = "Speech recognizer unavailable for Spanish (es-ES)"
            return
        }
        
        guard speechRecognizer.isAvailable else {
            print("❌ Speech recognizer not available")
            lastError = "Speech recognizer temporarily unavailable"
            return
        }
        
        isRecording = true
        lastTranscript = ""

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = false  // Allow cloud for better accuracy
        self.request = request

        let inputNode = audioEngine.inputNode
        
        // CRITICAL: Get the format AFTER audio session is configured
        let format = inputNode.outputFormat(forBus: 0)
        
        // Validate format - this is often the cause of silent failures
        guard format.sampleRate > 0 else {
            print("❌ Invalid audio format - sample rate is 0")
            print("   Format: \(format)")
            lastError = "Invalid audio format. Please try again."
            isRecording = false
            return
        }
        
        print("🎤 Audio format: \(format.sampleRate)Hz, \(format.channelCount) channels")

        // Remove any existing tap before adding new one
        inputNode.removeTap(onBus: 0)
        
        inputNode.installTap(onBus: 0,
                             bufferSize: 1024,
                             format: format) { [weak self] buffer, _ in
            self?.request?.append(buffer)
            
            // Reset silence timer on audio input
            DispatchQueue.main.async {
                self?.resetSilenceTimer()
            }
        }

        audioEngine.prepare()
        
        do {
            try audioEngine.start()
            print("✅ Audio engine started")
        } catch {
            print("❌ Failed to start audio engine: \(error)")
            lastError = "Microphone access failed: \(error.localizedDescription)"
            isRecording = false
            return
        }
        
        // Start silence timer
        resetSilenceTimer()

        task = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            
            DispatchQueue.main.async {
                if let error = error {
                    // Check if it's just "no speech detected" (not a real error)
                    let nsError = error as NSError
                    if nsError.domain == "kAFAssistantErrorDomain" && nsError.code == 1110 {
                        print("⚠️ No speech detected")
                        self.lastError = "No speech detected. Please speak clearly."
                    } else {
                        print("❌ Recognition error: \(error)")
                        self.lastError = "Recognition error: \(error.localizedDescription)"
                    }
                }

                if let result = result {
                    let transcript = result.bestTranscription.formattedString
                    self.lastTranscript = transcript
                    print("🎙️ Transcript: \(transcript)")
                    
                    // Reset silence timer when we get results
                    self.resetSilenceTimer()
                    
                    if result.isFinal {
                        print("✅ Final transcript: \(transcript)")
                        self.successfulRecognitions += 1
                        self.stopRecording()
                    }
                }
            }
        }
    }
    
    // MARK: - Silence Detection
    
    private func resetSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: silenceTimeout, repeats: false) { [weak self] _ in
            guard let self, self.isRecording else { return }
            
            print("⏱️ Silence timeout - stopping recording")
            if self.lastTranscript.isEmpty {
                self.lastError = "No speech detected. Please try again."
            }
            self.stopRecording()
        }
    }

    // MARK: - Stop

    func stopRecording() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)

        request?.endAudio()
        task?.cancel()

        request = nil
        task = nil
        isRecording = false
        
        print("🎤 Recording stopped. Transcript: '\(lastTranscript)'")
        
        // Reset audio session for playback
        resetAudioSessionForPlayback()
    }
    
    /// Reset audio session after recording to allow TTS playback
    private func resetAudioSessionForPlayback() {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setActive(false, options: .notifyOthersOnDeactivation)
                Thread.sleep(forTimeInterval: 0.05)
                
                try session.setCategory(
                    .playAndRecord,
                    mode: .spokenAudio,
                    options: [.defaultToSpeaker, .allowBluetoothA2DP]
                )
                try session.setActive(true)
                print("🔊 Audio session reset for playback")
            } catch {
                print("⚠️ Failed to reset audio session: \(error)")
            }
        }
    }
    
    // MARK: - Debug
    
    func getDebugInfo() -> String {
        return """
        SpeechRecognizer Debug:
        - Recognizer available: \(recognizer?.isAvailable ?? false)
        - Is recording: \(isRecording)
        - Last transcript: '\(lastTranscript)'
        - Last error: \(lastError ?? "none")
        - Attempts: \(recognitionAttempts)
        - Successes: \(successfulRecognitions)
        """
    }
}
