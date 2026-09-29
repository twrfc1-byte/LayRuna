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
                
                Section("memory.section_basics".localized) {
                    row("memory.name".localized, memory.studentName)
                    row("memory.occupation".localized, memory.occupation)
                    row("memory.location".localized, memory.location)
                    row("memory.family".localized, memory.familyInfo)
                }
                
                Section("memory.interests".localized) {
                    if memory.interests.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    } else {
                        ForEach(memory.interests, id: \.self) { Text($0) }
                    }
                }
                
                Section("memory.learning_goals".localized) {
                    if memory.learningGoals.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    } else {
                        ForEach(memory.learningGoals, id: \.self) { Text($0) }
                    }
                }
                
                Section("memory.weak_strong".localized) {
                    if !memory.weakAreas.isEmpty {
                        LabeledContent("memory.weak".localized, value: memory.weakAreas.joined(separator: ", "))
                    }
                    if !memory.strongAreas.isEmpty {
                        LabeledContent("memory.strong".localized, value: memory.strongAreas.joined(separator: ", "))
                    }
                    if memory.weakAreas.isEmpty && memory.strongAreas.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    }
                }
                
                Section("memory.session".localized) {
                    LabeledContent("memory.sessions".localized, value: "\(memory.sessionCount)")
                    if let date = memory.lastSessionDate {
                        LabeledContent("memory.last_session".localized, value: date.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let summary = memory.lastSessionSummary, !summary.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("memory.last_summary".localized).font(.caption).foregroundColor(.secondary)
                            Text(summary).font(.body)
                        }
                    }
                }
                
                Section("memory.personal_notes".localized) {
                    if memory.personalNotes.isEmpty {
                        Text("—").foregroundColor(.secondary)
                    } else {
                        ForEach(Array(memory.personalNotes.keys.sorted()), id: \.self) { key in
                            LabeledContent(key, value: memory.personalNotes[key] ?? "")
                        }
                    }
                }
                
                Section("memory.topics_highlights".localized) {
                    if !memory.preferredTopics.isEmpty {
                        Text(memory.preferredTopics.joined(separator: ", "))
                    }
                    if !memory.conversationHighlights.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("report.highlights".localized).font(.caption).foregroundColor(.secondary)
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
