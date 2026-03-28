//
//  MinimalPairDrillView.swift
//  LayRuna
//
//  Simple drill flow: play correct word, user repeats, compare with Whisper.
//

import SwiftUI

struct MinimalPairDrillView: View {
    @ObservedObject private var service = MinimalPairService.shared
    @Environment(\.dismiss) private var dismiss
    
    @State private var selectedDrill: MinimalPairDrill?
    @State private var isPlaying = false
    @State private var isRecording = false
    @State private var lastTranscription = ""
    @State private var lastScore: Double?
    
    private var targetLang: String {
        String(UserSession.shared.targetLanguageShortCode.prefix(2))
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if service.drills.isEmpty {
                    emptyView
                } else {
                    drillListView
                }
            }
            .navigationTitle("drills.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close".localized) { dismiss() }
                }
            }
            .sheet(item: $selectedDrill) { drill in
                drillDetailSheet(drill: drill)
            }
        }
    }
    
    private var emptyView: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.circle")
                .font(LayRunaTheme.Typography.display(32))
                .foregroundColor(.purple.opacity(0.6))
            Text("drills.empty".localized)
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var drillListView: some View {
        List {
            ForEach(service.drills) { drill in
                Button {
                    selectedDrill = drill
                    lastTranscription = ""
                    lastScore = nil
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(drill.expected)
                                .font(.headline)
                                .foregroundColor(.primary)
                            Text("drills.you_said".localized(with: ["said": drill.said]))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .onDelete { indexSet in
                for i in indexSet {
                    service.removeDrill(service.drills[i])
                }
            }
        }
    }
    
    private func drillDetailSheet(drill: MinimalPairDrill) -> some View {
        VStack(spacing: 24) {
            Text("drills.expected".localized)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(drill.expected)
                .font(.title2.bold())
            
            HStack(spacing: 16) {
                Button {
                    playExpected(drill.expected)
                } label: {
                    Label("drills.listen".localized, systemImage: "speaker.wave.2.fill")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.purple.opacity(0.2))
                        .cornerRadius(12)
                }
                .disabled(isPlaying)
                
                Button {
                    Task { await recordAndCompare(expected: drill.expected) }
                } label: {
                    Label(isRecording ? "drills.recording".localized : "drills.record".localized, systemImage: "mic.fill")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(isRecording ? Color.gray.opacity(0.3) : Color.orange.opacity(0.3))
                        .cornerRadius(12)
                }
                .disabled(isRecording)
            }
            .padding(.horizontal)
            
            if !lastTranscription.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("drills.heard".localized)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(lastTranscription)
                        .font(.body)
                    if let score = lastScore {
                        Text("drills.score".localized(with: ["percent": "\(Int(score * 100))"]))
                            .font(.headline)
                            .foregroundColor(score >= 0.7 ? .green : .orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)
                .padding(.horizontal)
            }
            
            Spacer()
        }
        .padding(.top, 24)
        .presentationDetents([.medium, .large])
        .onDisappear {
            WhisperSpeechService.shared.stopRecording()
            TutorVoiceService.shared.stop()
        }
    }
    
    private func playExpected(_ text: String) {
        isPlaying = true
        Task {
            await TutorVoiceService.shared.speak(text, language: targetLang)
            await MainActor.run { isPlaying = false }
        }
    }
    
    private func recordAndCompare(expected: String) async {
        await MainActor.run { isRecording = true; lastTranscription = ""; lastScore = nil }
        do {
            try WhisperSpeechService.shared.startRecording()
            try await Task.sleep(nanoseconds: 3_000_000_000)
            WhisperSpeechService.shared.stopRecording()
            try await Task.sleep(nanoseconds: 800_000_000)
            let transcribed = try await WhisperSpeechService.shared.transcribe(language: targetLang, expectedWord: expected)
            let cleanExpected = expected.lowercased().trimmingCharacters(in: .punctuationCharacters).trimmingCharacters(in: .whitespaces)
            let cleanSaid = transcribed.lowercased().trimmingCharacters(in: .punctuationCharacters).trimmingCharacters(in: .whitespaces)
            let score = stringSimilarity(cleanSaid, cleanExpected)
            await MainActor.run {
                lastTranscription = transcribed.isEmpty ? "—" : transcribed
                lastScore = score
                isRecording = false
            }
        } catch {
            await MainActor.run {
                lastTranscription = "drills.error".localized
                lastScore = nil
                isRecording = false
            }
        }
    }
}

private func stringSimilarity(_ a: String, _ b: String) -> Double {
    if a.isEmpty && b.isEmpty { return 1.0 }
    if a.isEmpty || b.isEmpty { return 0.0 }
    let a = Array(a)
    let b = Array(b)
    var d = (0...a.count).map { [$0] }
    for j in 1...b.count { d[0].append(j) }
    for i in 1...a.count {
        for j in 1...b.count {
            let cost = a[i - 1] == b[j - 1] ? 0 : 1
            d[i].append(min(d[i-1][j] + 1, d[i][j-1] + 1, d[i-1][j-1] + cost))
        }
    }
    let dist = d[a.count][b.count]
    let maxLen = max(a.count, b.count)
    return 1.0 - (Double(dist) / Double(maxLen))
}
