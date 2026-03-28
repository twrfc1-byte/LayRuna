//
//  TutorMemoryViewerView.swift
//  LayRuna
//
//  Read-only view of what the tutor has learned about the current user.
//  Use to debug or understand how the tutor adapts; also see TUTOR_MEMORY.md for Supabase queries.
//

import SwiftUI

struct TutorMemoryViewerView: View {
    @ObservedObject private var service = TutorMemoryService.shared
    @Environment(\.dismiss) private var dismiss
    
    private var memory: TutorMemory { service.memory }
    
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("settings.tutor_memory_explanation".localized)
                        .font(.caption)
                        .foregroundColor(.secondary)
                } header: { Text("settings.tutor_memory".localized) }
                
                Section("Tutor Memory View – Basic") {
                    row("Name", memory.studentName)
                    row("Occupation", memory.occupation)
                    row("Location", memory.location)
                    row("Family", memory.familyInfo)
                }
                
                Section("Interests") {
                    if memory.interests.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    } else {
                        ForEach(memory.interests, id: \.self) { Text($0) }
                    }
                }
                
                Section("Learning Goals") {
                    if memory.learningGoals.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    } else {
                        ForEach(memory.learningGoals, id: \.self) { Text($0) }
                    }
                }
                
                Section("Weak / Strong Areas") {
                    if !memory.weakAreas.isEmpty {
                        LabeledContent("Weak", value: memory.weakAreas.joined(separator: ", "))
                    }
                    if !memory.strongAreas.isEmpty {
                        LabeledContent("Strong", value: memory.strongAreas.joined(separator: ", "))
                    }
                    if memory.weakAreas.isEmpty && memory.strongAreas.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    }
                }
                
                Section("Session") {
                    LabeledContent("Sessions", value: "\(memory.sessionCount)")
                    if let date = memory.lastSessionDate {
                        LabeledContent("Last session", value: date.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let summary = memory.lastSessionSummary, !summary.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Last summary").font(.caption).foregroundColor(.secondary)
                            Text(summary).font(.body)
                        }
                    }
                }
                
                Section("Personal Notes (mood, hints)") {
                    if memory.personalNotes.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    } else {
                        ForEach(Array(memory.personalNotes.keys.sorted()), id: \.self) { key in
                            LabeledContent(key, value: memory.personalNotes[key] ?? "")
                        }
                    }
                }
                
                Section("Topics & Highlights") {
                    if !memory.preferredTopics.isEmpty {
                        Text(memory.preferredTopics.joined(separator: ", "))
                    }
                    if !memory.conversationHighlights.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Highlights").font(.caption).foregroundColor(.secondary)
                            ForEach(memory.conversationHighlights.prefix(5), id: \.self) { Text($0) }
                        }
                    }
                    if memory.preferredTopics.isEmpty && memory.conversationHighlights.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(Text("settings.view_tutor_memory".localized))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("alerts.done".localized) { dismiss() }
                }
            }
        }
    }
    
    private func row(_ label: String, _ value: String?) -> some View {
        LabeledContent(label, value: value ?? "—")
    }
}

#Preview {
    TutorMemoryViewerView()
}
