// WhisperSpeechService.swift
// LayRuna - OpenAI Whisper Speech Recognition  
// COMPLETE REPLACEMENT FILE - FIXED VERSION (Feb 3, 2026)
//
// FIXES APPLIED:
// ✅ Higher quality recording (44.1kHz instead of 16kHz)
// ✅ Robust audio session management
// ✅ Microphone activation delay (200ms)
// ✅ Session cleanup after recording stops
// ✅ Improved Whisper prompts for better accuracy

import Foundation
import AVFoundation
import Combine

// MARK: - Tutor Feedback (Result from pronunciation evaluation)

struct TutorFeedback {
    let recognizedText: String
    let score: Double
    let comment: String
    let wordMatchScore: Double
    let pronunciationScore: Double
    
    init(recognizedText: String, score: Double, comment: String) {
        self.recognizedText = recognizedText
        self.score = score
        self.comment = comment
        self.wordMatchScore = score
        self.pronunciationScore = score
    }
    
    init(recognizedText: String, score: Double, comment: String, wordMatchScore: Double, pronunciationScore: Double) {
        self.recognizedText = recognizedText
        self.score = score
        self.comment = comment
        self.wordMatchScore = wordMatchScore
        self.pronunciationScore = pronunciationScore
    }
}

// MARK: - Whisper Speech Service

final class WhisperSpeechService: NSObject, ObservableObject {
    static let shared = WhisperSpeechService()
    
    @Published var isRecording = false
    @Published var isProcessing = false
    @Published var audioLevel: Float = 0
    
    private var audioRecorder: AVAudioRecorder?
    private var audioFileURL: URL?
    private var levelTimer: Timer?
    
    private var apiKey: String {
        LayRunaConfig.openAIKey    }
    
    // MARK: - Recording with Improved Audio Session Management
    
    /// 🔧 FIX: More robust audio session configuration and microphone activation
    func startRecording() throws {
        let audioSession = AVAudioSession.sharedInstance()
        
        // 🔧 Step 1: Deactivate any existing session first
        do {
            try audioSession.setActive(false, options: .notifyOthersOnDeactivation)
            Thread.sleep(forTimeInterval: 0.1)  // Give system time to clean up
        } catch {
            print("⚠️ Could not deactivate existing session: \(error)")
            // Continue anyway - not critical
        }
        
        // 🔧 Step 2: Configure for recording
        try audioSession.setCategory(
            .playAndRecord,
            mode: .default,  // Changed from .measurement to .default for better compatibility
            options: [.defaultToSpeaker, .allowBluetoothA2DP]  // ✅ FIXED: removed deprecated .allowBluetooth
        )
        
        // 🔧 Step 3: Activate session
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        
        // 🔧 Step 4: Brief delay to ensure microphone is ready
        Thread.sleep(forTimeInterval: 0.2)
        
        // Create temp file for recording
        let tempDir = FileManager.default.temporaryDirectory
        audioFileURL = tempDir.appendingPathComponent("whisper_\(UUID().uuidString).m4a")
        
        guard let url = audioFileURL else {
            throw NSError(domain: "WhisperSpeechService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create audio file"])
        }
        
        // 🔧 M4A format with higher quality settings
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,  // Increased from 16kHz to 44.1kHz for better quality
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.max.rawValue,  // Changed to max quality
            AVEncoderBitRateKey: 128000  // Added explicit bit rate
        ]
        
        audioRecorder = try AVAudioRecorder(url: url, settings: settings)
        audioRecorder?.isMeteringEnabled = true
        
        // 🔧 FIX: Validate recorder started successfully
        guard audioRecorder?.record() == true else {
            throw NSError(domain: "WhisperSpeechService", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to start recording"])
        }
        
        isRecording = true
        
        // Start level monitoring
        levelTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.audioRecorder?.updateMeters()
            let level = self?.audioRecorder?.averagePower(forChannel: 0) ?? -160
            let normalizedLevel = max(0, min(1, (level + 50) / 50))
            DispatchQueue.main.async {
                self?.audioLevel = normalizedLevel
            }
        }
        
        print("🎤 Whisper: Recording started successfully")
    }
    
    /// 🔧 FIX: Clean up audio session after recording
    func stopRecording() {
        levelTimer?.invalidate()
        levelTimer = nil
        audioRecorder?.stop()
        isRecording = false
        audioLevel = 0
        
        // Clean up audio session after recording
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setActive(false, options: .notifyOthersOnDeactivation)
                print("🎤 Whisper: Recording stopped and session deactivated")
            } catch {
                print("⚠️ Failed to deactivate audio session: \(error)")
            }
        }
        
        print("🎤 Whisper: Recording stopped")
    }
    
    // MARK: - Transcription with Improved Prompts
    
    /// Transcribe audio with optional vocabulary hint for better accuracy
    func transcribe(language: String = "es", expectedWord: String? = nil) async throws -> String {
        guard let audioURL = audioFileURL else {
            throw NSError(domain: "WhisperSpeechService", code: 2, userInfo: [NSLocalizedDescriptionKey: "No audio recorded"])
        }
        
        guard !apiKey.isEmpty else {
            throw NSError(domain: "WhisperSpeechService", code: 3, userInfo: [NSLocalizedDescriptionKey: "OpenAI API key not configured"])
        }
        
        await MainActor.run { isProcessing = true }
        defer { Task { @MainActor in isProcessing = false } }
        
        // Read audio file
        let audioData = try Data(contentsOf: audioURL)
        
        // Build multipart form request
        let boundary = UUID().uuidString
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/audio/transcriptions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        
        var body = Data()
        
        // Add file
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/m4a\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n".data(using: .utf8)!)
        
        // Add model
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"model\"\r\n\r\n".data(using: .utf8)!)
        body.append("whisper-1\r\n".data(using: .utf8)!)
        
        // Add language hint
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"language\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(language)\r\n".data(using: .utf8)!)
        
        // 🔧 FIX: Add improved prompt with better context
        let prompt = buildPrompt(expectedWord: expectedWord, language: language)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"prompt\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(prompt)\r\n".data(using: .utf8)!)
        
        // Close boundary
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        
        request.httpBody = body
        
        print("🌐 Whisper: Sending transcription request...")
        if let expected = expectedWord {
            print("🌐 Whisper: Expected word hint: '\(expected)'")
        }
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "WhisperSpeechService", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        
        guard httpResponse.statusCode == 200 else {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            print("❌ Whisper error (\(httpResponse.statusCode)): \(errorBody)")
            throw NSError(domain: "WhisperSpeechService", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "Whisper API error: \(errorBody)"])
        }
        
        // Parse response
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = json["text"] as? String else {
            throw NSError(domain: "WhisperSpeechService", code: 5, userInfo: [NSLocalizedDescriptionKey: "Failed to parse response"])
        }
        
        // Cleanup temp file
        try? FileManager.default.removeItem(at: audioURL)
        
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        print("✅ Whisper: Transcribed - \"\(trimmedText)\"")
        return trimmedText
    }
    
    /// 🔧 FIX: Build stronger prompt with better context for Whisper
    private func buildPrompt(expectedWord: String?, language: String) -> String {
        if let expected = expectedWord, !expected.isEmpty {
            // For multiple words (sentences), format as a comma-separated list
            let words = expected.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            
            if words.count > 1 {
                // Sentence case - provide full context
                return """
                This is language learning practice. The speaker is practicing these vocabulary words: \(words.joined(separator: ", ")). 
                They will speak some or all of these words in \(language). 
                Listen carefully for these specific words.
                """
            } else {
                // Single word case
                return """
                This is language learning practice. The speaker will say: \(expected). 
                Listen carefully for this specific word or phrase in \(language).
                """
            }
        } else {
            // No hint provided
            return "This is \(language) language learning practice."
        }
    }
    
    // MARK: - Combined Record + Transcribe
    
    func recordAndTranscribe(duration: TimeInterval = 5.0, language: String = "es", expectedWord: String? = nil) async throws -> String {
        try startRecording()
        
        try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
        
        stopRecording()
        
        // Small delay to ensure file is written
        try await Task.sleep(nanoseconds: 100_000_000)
        
        return try await transcribe(language: language, expectedWord: expectedWord)
    }
}

// MARK: - Whisper-Based Pronunciation Service

/// Pronunciation evaluation using Whisper for transcription
final class WhisperPronunciationService: ObservableObject {
    static let shared = WhisperPronunciationService()
    
    private let whisper = WhisperSpeechService.shared
    
    @Published var isRecording: Bool = false
    @Published var isProcessing: Bool = false
    @Published var audioLevel: Float = 0
    
    init() {
        // Forward whisper state using assign
        whisper.$isRecording
            .receive(on: DispatchQueue.main)
            .assign(to: &$isRecording)
        whisper.$isProcessing
            .receive(on: DispatchQueue.main)
            .assign(to: &$isProcessing)
        whisper.$audioLevel
            .receive(on: DispatchQueue.main)
            .assign(to: &$audioLevel)
    }
    
    func startRecording() throws {
        try whisper.startRecording()
    }
    
    func stopRecording() {
        whisper.stopRecording()
    }
    
    /// Evaluate pronunciation against expected text
    func evaluate(expected: String) async throws -> TutorFeedback {
        let recognizedText = try await whisper.transcribe(language: "es", expectedWord: expected)
        
        // Calculate score
        let (score, wordMatch, pronunciation) = calculateScore(expected: expected, recognized: recognizedText)
        let comment = generateComment(score: score)
        
        return TutorFeedback(
            recognizedText: recognizedText.isEmpty ? "(no speech detected)" : recognizedText,
            score: score,
            comment: comment,
            wordMatchScore: wordMatch,
            pronunciationScore: pronunciation
        )
    }
    
    // MARK: - Scoring
    
    /// Calculate separate scores for word match and pronunciation
    /// - Word Match (80% weight): Did they say the correct word?
    /// - Pronunciation (20% weight): How well did they pronounce it?
    private func calculateScore(expected: String, recognized: String) -> (total: Double, wordMatch: Double, pronunciation: Double) {
        if recognized.isEmpty {
            print("⚠️ No speech recognized")
            return (0.3, 0.0, 0.3)
        }
        
        print("🎤 Expected: '\(expected)'")
        print("🎤 Whisper recognized: '\(recognized)'")
        
        let expectedNorm = normalize(expected)
        let recognizedNorm = normalize(recognized)
        
        var wordMatch: Double = 0.0
        var pronunciation: Double = 0.0
        
        // Exact match - perfect!
        if expectedNorm == recognizedNorm {
            print("🎤 ✅ Perfect match!")
            wordMatch = 1.0
            pronunciation = 1.0
        }
        // Check if one contains the other
        else if recognizedNorm.contains(expectedNorm) {
            print("🎤 ✅ Recognized contains expected - correct word with extras")
            wordMatch = 1.0
            pronunciation = 0.90
        }
        // Partial match
        else if expectedNorm.contains(recognizedNorm) && recognizedNorm.count >= 3 {
            let ratio = Double(recognizedNorm.count) / Double(expectedNorm.count)
            print("🎤 ⚠️ Partial match: \(Int(ratio * 100))%")
            wordMatch = ratio >= 0.7 ? 0.8 : ratio
            pronunciation = 0.70 + (ratio * 0.25)
        }
        else {
            // Calculate character-level similarity
            let charSimilarity = 1.0 - (Double(levenshtein(expectedNorm, recognizedNorm)) / Double(max(expectedNorm.count, recognizedNorm.count, 1)))
            
            let expectedWords = expectedNorm.components(separatedBy: " ").filter { !$0.isEmpty }
            let recognizedWords = recognizedNorm.components(separatedBy: " ").filter { !$0.isEmpty }
            
            if expectedWords.count == 1 {
                if charSimilarity >= 0.85 {
                    print("🎤 ✅ High char similarity: \(Int(charSimilarity * 100))%")
                    wordMatch = 1.0
                    pronunciation = charSimilarity
                } else if charSimilarity >= 0.6 {
                    print("🎤 ⚠️ Moderate char similarity: \(Int(charSimilarity * 100))%")
                    wordMatch = charSimilarity >= 0.75 ? 0.8 : 0.5
                    pronunciation = charSimilarity
                } else {
                    print("🎤 ❌ Low similarity: \(Int(charSimilarity * 100))%")
                    wordMatch = charSimilarity * 0.3
                    pronunciation = charSimilarity * 0.5
                }
            } else {
                // Multi-word phrases
                let matchingWords = Set(expectedWords).intersection(Set(recognizedWords))
                let wordMatchRatio = Double(matchingWords.count) / Double(max(1, expectedWords.count))
                
                print("🎤 Word match: \(matchingWords.count)/\(expectedWords.count)")
                
                wordMatch = wordMatchRatio
                pronunciation = charSimilarity
            }
        }
        
        // Final score: 80% word + 20% pronunciation
        let finalScore = (wordMatch * 0.8) + (pronunciation * 0.2)
        
        print("🎤 Word: \(Int(wordMatch * 100))%, Pronunciation: \(Int(pronunciation * 100))%, Final: \(Int(finalScore * 100))%")
        return (finalScore, wordMatch, pronunciation)
    }
    
    private func normalize(_ text: String) -> String {
        var result = text.lowercased()
        result = result.components(separatedBy: CharacterSet.punctuationCharacters).joined()
        result = result.folding(options: .diacriticInsensitive, locale: .current)
        result = result.components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
        return result.trimmingCharacters(in: .whitespaces)
    }
    
    private func levenshtein(_ s1: String, _ s2: String) -> Int {
        let s1Array = Array(s1)
        let s2Array = Array(s2)
        let m = s1Array.count
        let n = s2Array.count
        
        if m == 0 { return n }
        if n == 0 { return m }
        
        var dp = [[Int]](repeating: [Int](repeating: 0, count: n + 1), count: m + 1)
        
        for i in 0...m { dp[i][0] = i }
        for j in 0...n { dp[0][j] = j }
        
        for i in 1...m {
            for j in 1...n {
                if s1Array[i - 1] == s2Array[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1]
                } else {
                    dp[i][j] = min(dp[i - 1][j - 1], min(dp[i - 1][j], dp[i][j - 1])) + 1
                }
            }
        }
        
        return dp[m][n]
    }
    
    private func generateComment(score: Double) -> String {
        if score >= 0.85 {
            return ["¡Perfecto!", "¡Excelente!", "¡Muy bien!", "¡Fantástico!"].randomElement()!
        } else if score >= 0.70 {
            return ["¡Bien!", "¡Bueno!", "¡Correcto!", "Good job!"].randomElement()!
        } else if score >= 0.55 {
            return "Good effort! Let's try again."
        } else {
            return "Keep practicing! You're getting there."
        }
    }
}
