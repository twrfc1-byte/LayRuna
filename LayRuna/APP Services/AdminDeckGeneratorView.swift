import SwiftUI

struct AdminDeckGeneratorView: View {
    @StateObject private var vm = AdminDeckGeneratorViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {

                Text("admin.generate_ai_deck".localized)
                    .font(.largeTitle.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)

                // Topic
                VStack(alignment: .leading, spacing: 8) {
                    Text("admin.topic".localized)
                        .font(.headline)
                    TextField("admin.topic_placeholder".localized, text: $vm.topic)
                        .textFieldStyle(.roundedBorder)
                }

                // Languages
                VStack(alignment: .leading, spacing: 12) {
                    Text("admin.languages".localized)
                        .font(.headline)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("admin.base_language".localized)
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            Picker("admin.base_language".localized, selection: $vm.baseLang) {
                                ForEach(vm.languageOptions, id: \.self) { lang in
                                    Text(lang).tag(lang)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("admin.target_language".localized)
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            Picker("admin.target_language".localized, selection: $vm.targetLang) {
                                ForEach(vm.languageOptions, id: \.self) { lang in
                                    Text(lang).tag(lang)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                    }
                }

                // Card count
                VStack(alignment: .leading, spacing: 8) {
                    Text("admin.number_of_cards".localized)
                        .font(.headline)

                    Stepper(
                        "admin.cards_count".localized.replacingOccurrences(of: "{count}", with: "\(vm.cardCount)"),
                        value: $vm.cardCount,
                        in: 5...100,
                        step: 5
                    )
                }

                // Quick topic chips
                VStack(alignment: .leading, spacing: 8) {
                    Text("admin.quick_topics".localized)
                        .font(.headline)

                    let presets = [
                        "admin.topic_coffee".localized,
                        "admin.topic_introducing".localized,
                        "admin.topic_restaurant".localized,
                        "admin.topic_smalltalk".localized
                    ]

                    TopicChipsView(topics: presets) { topic in
                        vm.topic = topic
                    }
                }

                // Generate button
                Button {
                    vm.generateDeck()
                } label: {
                    HStack {
                        if vm.isLoading {
                            ProgressView()
                        }
                        Text(vm.isLoading ? "admin.generating".localized : "admin.generate_deck".localized)
                            .bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        vm.isLoading || vm.topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? Color(.systemGray4)
                        : Color.accentColor
                    )
                    .foregroundColor(.white)
                    .cornerRadius(16)
                }
                .disabled(vm.isLoading || vm.topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                // Messages
                if let success = vm.successMessage {
                    Text(success)
                        .font(.footnote)
                        .foregroundColor(.green)
                }

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundColor(.red)
                }

                Spacer(minLength: 40)
            }
            .padding(.horizontal)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

// Simple chip grid for quick topics
struct TopicChipsView: View {
    let topics: [String]
    let onTap: (String) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 140), spacing: 8)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(topics, id: \.self) { topic in
                Button {
                    onTap(topic)
                } label: {
                    Text(topic)
                        .font(.footnote)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(.systemGray6))
                        .cornerRadius(12)
                }
            }
        }
    }
}
