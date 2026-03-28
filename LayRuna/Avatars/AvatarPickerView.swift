import SwiftUI

import SwiftUI
import Foundation

struct AvatarPickerView: View {
    @Binding var selectedStyle: TutorAvatarStyle
    @Binding var avatarName: String

    @Environment(\.dismiss) private var dismiss

    @AppStorage("selectedAvatarOutfitId")
    private var selectedOutfitId: String = AvatarOutfitLibrary.defaultOutfit.id

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("avatar.tutor_name".localized)) {
                    TextField("avatar.tutor_name".localized, text: $avatarName)
                }

                Section(header: Text("avatar.visual_style".localized)) {
                    Picker("avatar.style".localized, selection: $selectedStyle) {
                        ForEach(TutorAvatarStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(header: Text("avatar.outfit_character".localized)) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            ForEach(AvatarOutfitLibrary.outfits) { outfit in
                                Button {
                                    selectedOutfitId = outfit.id
                                } label: {
                                    VStack(spacing: 8) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 18)
                                                .fill(Color(.secondarySystemBackground))

                                            if UIImage(named: outfit.imageName) != nil {
                                                Image(outfit.imageName)
                                                    .resizable()
                                                    .scaledToFill()
                                                    .frame(width: 90, height: 120)
                                                    .clipped()
                                                    .clipShape(RoundedRectangle(cornerRadius: 18))
                                            } else {
                                                Image(systemName: "person.fill")
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(width: 40, height: 40)
                                                    .foregroundColor(.secondary)
                                            }
                                        }
                                        .frame(width: 90, height: 120)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 18)
                                                .stroke(
                                                    selectedOutfitId == outfit.id
                                                    ? Color.accentColor
                                                    : Color.clear,
                                                    lineWidth: 2
                                                )
                                        )

                                        Text(outfit.name)
                                            .font(.caption2)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if let selected = AvatarOutfitLibrary.outfits.first(where: { $0.id == selectedOutfitId }) {
                        Text(selected.description)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("nav.customize_tutor".localized)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("button.close".localized) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("button.done".localized) {
                        dismiss()
                    }
                }
            }
        }
    }
}

