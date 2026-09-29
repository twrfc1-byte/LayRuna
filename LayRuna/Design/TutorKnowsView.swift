// TutorKnowsView.swift
// LayRuna — "What Sofia knows about me": the learner_profiles insights + interests the tutor brain
// uses to adapt lessons and the Café. Reads/writes the row directly (RLS owner policies).

import SwiftUI

struct TutorKnowsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var profile: [String: BrainJSON] = [:]
    @State private var insights: [BrainInsight] = []
    @State private var interests: [String] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var editingInsight: BrainInsight?
    @State private var editText = ""
    @State private var showResetConfirm = false

    private var tutorName: String { TutorBrainService.activeTutorName }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("brain.knows.intro".localized(with: ["name": tutorName]))
                        .font(LayRunaTheme.Typography.body(14))
                        .foregroundColor(.secondary)
                }

                if isLoading {
                    Section {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                } else if let errorText {
                    Section {
                        Text(errorText)
                            .foregroundColor(LayRunaTheme.Purple.error)
                        Button("brain.knows.retry".localized) { Task { await load() } }
                    }
                } else if insights.isEmpty && interests.isEmpty {
                    Section {
                        Text("brain.knows.empty".localized(with: ["name": tutorName]))
                            .foregroundColor(.secondary)
                    }
                } else {
                    ForEach(groupedKinds, id: \.self) { kind in
                        Section(kindTitle(kind)) {
                            ForEach(insights.filter { groupKey($0.kind) == kind }) { insight in
                                insightRow(insight)
                            }
                        }
                    }

                    if !interests.isEmpty {
                        Section("brain.knows.interests".localized) {
                            ForEach(interests, id: \.self) { interest in
                                Text(interest)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            removeInterest(interest)
                                        } label: {
                                            Label("brain.knows.delete".localized, systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                }

                if !isLoading && errorText == nil && !(insights.isEmpty && interests.isEmpty) {
                    Section {
                        Button(role: .destructive) {
                            showResetConfirm = true
                        } label: {
                            Label("brain.knows.reset".localized(with: ["name": tutorName]), systemImage: "arrow.counterclockwise")
                        }
                    } footer: {
                        Text("brain.knows.reset_footer".localized(with: ["name": tutorName]))
                    }
                }
            }
            .navigationTitle("brain.knows.title".localized(with: ["name": tutorName]))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done".localized) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task { await load() }
            .alert(
                "brain.knows.edit_title".localized,
                isPresented: Binding(
                    get: { editingInsight != nil },
                    set: { if !$0 { editingInsight = nil } }
                )
            ) {
                TextField("brain.knows.edit_placeholder".localized, text: $editText, axis: .vertical)
                Button("brain.knows.save".localized) { saveEdit() }
                Button("common.cancel".localized, role: .cancel) { editingInsight = nil }
            }
            .confirmationDialog(
                "brain.knows.reset_confirm_title".localized(with: ["name": tutorName]),
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("brain.knows.reset".localized(with: ["name": tutorName]), role: .destructive) {
                    Task { await reset() }
                }
                Button("common.cancel".localized, role: .cancel) {}
            } message: {
                Text("brain.knows.reset_confirm_body".localized(with: ["name": tutorName]))
            }
        }
    }

    // MARK: - Rows

    private func insightRow(_ insight: BrainInsight) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(insight.text)
                .font(LayRunaTheme.Typography.body(15))
                .fixedSize(horizontal: false, vertical: true)
            if insight.edited {
                Text("brain.knows.edited".localized)
                    .font(LayRunaTheme.Typography.caption(11))
                    .foregroundColor(.secondary)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                removeInsight(insight)
            } label: {
                Label("brain.knows.delete".localized, systemImage: "trash")
            }
            Button {
                editText = insight.text
                editingInsight = insight
            } label: {
                Label("brain.knows.edit".localized, systemImage: "pencil")
            }
            .tint(LayRunaTheme.Purple.primary)
        }
    }

    // MARK: - Grouping

    private func groupKey(_ kind: String) -> String {
        BrainInsight.kindsInOrder.contains(kind) ? kind : "other"
    }

    private var groupedKinds: [String] {
        let present = Set(insights.map { groupKey($0.kind) })
        return (BrainInsight.kindsInOrder + ["other"]).filter { present.contains($0) }
    }

    private func kindTitle(_ kind: String) -> String {
        switch kind {
        case "style": return "brain.knows.kind.style".localized
        case "strength": return "brain.knows.kind.strength".localized
        case "struggle": return "brain.knows.kind.struggle".localized
        case "interest": return "brain.knows.kind.interest".localized
        case "pace": return "brain.knows.kind.pace".localized
        default: return "brain.knows.kind.other".localized
        }
    }

    // MARK: - Data

    private func load() async {
        isLoading = true
        errorText = nil
        do {
            let p = try await TutorBrainService.shared.loadLearnerProfile()
            profile = p
            insights = TutorBrainService.insights(from: p)
            interests = TutorBrainService.interests(from: p)
        } catch {
            print("⚠️ learner_profiles load failed: \(error)")
            errorText = "brain.knows.load_error".localized
        }
        isLoading = false
    }

    private func persist() {
        let updated = TutorBrainService.applying(insights: insights, interests: interests, to: profile)
        profile = updated
        Task {
            do {
                try await TutorBrainService.shared.saveLearnerProfile(updated)
            } catch {
                print("⚠️ learner_profiles save failed: \(error)")
                errorText = "brain.knows.save_error".localized
            }
        }
    }

    private func removeInsight(_ insight: BrainInsight) {
        insights.removeAll { $0.id == insight.id }
        persist()
    }

    private func removeInterest(_ interest: String) {
        interests.removeAll { $0 == interest }
        persist()
    }

    private func saveEdit() {
        guard let target = editingInsight else { return }
        let text = editText.trimmingCharacters(in: .whitespacesAndNewlines)
        editingInsight = nil
        guard !text.isEmpty, let idx = insights.firstIndex(where: { $0.id == target.id }) else { return }
        guard insights[idx].text != text else { return }
        insights[idx].text = text
        insights[idx].edited = true
        persist()
    }

    private func reset() async {
        do {
            try await TutorBrainService.shared.resetLearnerProfile()
            profile = [:]
            insights = []
            interests = []
        } catch {
            print("⚠️ learner_profiles reset failed: \(error)")
            errorText = "brain.knows.save_error".localized
        }
    }
}
