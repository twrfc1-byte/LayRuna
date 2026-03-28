import Foundation
import AVFoundation
import Combine

/// Speech synthesis service using iOS TTS (fallback when ElevenLabs unavailable)
@MainActor
class SpeechSynthesizerService: NSObject, ObservableObject {
    
    static let shared = SpeechSynthesizerService()
    
    @Published var isSpeaking: Bool = false
    
    private let synthesizer = AVSpeechSynthesizer()
    private static let speechRateKey = "speechRate" // Settings slider 0.3...0.7
    
    /// Resumes when the current utterance finishes or is cancelled (one in-flight waiter at a time).
    private var speechCompletion: CheckedContinuation<Void, Never>?
    
    override init() {
        super.init()
        synthesizer.delegate = self
    }
    
    /// Speak text using iOS TTS
    /// - Parameters:
    ///   - text: Text to speak
    ///   - languageCode: Language code (default: Spanish)
    func speak(_ text: String, languageCode: String = "es-ES") {
        // Stop any current speech
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: languageCode)
        utterance.rate = currentUtteranceRate()
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        
        isSpeaking = true
        synthesizer.speak(utterance)
    }
    
    /// Stop speaking
    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
        if let c = speechCompletion {
            speechCompletion = nil
            c.resume()
        }
    }
    
    /// Speak and await completion (used by Tutor Lesson Mode iOS TTS fallback).
    func speakAndWait(_ text: String, languageCode: String = "es-ES") async {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            if synthesizer.isSpeaking {
                synthesizer.stopSpeaking(at: .immediate)
            }
            speechCompletion = continuation
            
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = AVSpeechSynthesisVoice(language: languageCode)
            utterance.rate = currentUtteranceRate()
            utterance.pitchMultiplier = 1.0
            utterance.volume = 1.0
            
            isSpeaking = true
            synthesizer.speak(utterance)
        }
    }

    private func currentUtteranceRate() -> Float {
        let raw = UserDefaults.standard.double(forKey: Self.speechRateKey)
        let rate = raw == 0 ? 0.5 : min(max(raw, 0.3), 0.7)
        return Float(rate)
    }
}

// MARK: - AVSpeechSynthesizerDelegate

extension SpeechSynthesizerService: AVSpeechSynthesizerDelegate {
    
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = true
        }
    }
    
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
            if let c = self.speechCompletion {
                self.speechCompletion = nil
                c.resume()
            }
        }
    }
    
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
            if let c = self.speechCompletion {
                self.speechCompletion = nil
                c.resume()
            }
        }
    }
}
