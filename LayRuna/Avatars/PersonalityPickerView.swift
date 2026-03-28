import SwiftUI
import Foundation

/// Simplified tutor selection - just personalities, no avatar customization
struct PersonalityPickerView: View {
    @Binding var selected: TutorPersonality
    @Environment(\.dismiss) private var dismiss
    @State private var previewingVoice: String? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackgroundView(theme: .purple)
                
                ScrollView {
                    VStack(spacing: LayRunaTheme.Spacing.lg) {
                        // Header
                        headerSection
                        
                        // Personality Cards
                        ForEach(TutorPersonalityLibrary.all) { personality in
                            PersonalityCard(
                                personality: personality,
                                isSelected: personality.id == selected.id,
                                isPreviewingVoice: previewingVoice == personality.id,
                                onSelect: {
                                    selected = personality
                                    saveSelection(personality)
                                },
                                onPreviewVoice: {
                                    previewVoice(personality)
                                }
                            )
                        }
                        
                        voiceCustomizationSection
                        
                        Spacer().frame(height: 100)
                    }
                    .padding(.horizontal, LayRunaTheme.Spacing.md)
                    .padding(.top, LayRunaTheme.Spacing.lg)
                }
            }
            .navigationTitle("nav.choose_tutor".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(LayRunaTheme.Purple.surface.opacity(0.92), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("button.done".localized) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.primary)
                }
            }
        }
    }
    
    // MARK: - Header
    
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
            Text("tutor_picker.title".localized)
                .font(LayRunaTheme.Typography.title(22))
                .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text("tutor_picker.subtitle".localized)
                .font(LayRunaTheme.Typography.body(14))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    // MARK: - Voice Customization
    
    private var voiceCustomizationSection: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            HStack(spacing: LayRunaTheme.Spacing.sm) {
                Image(systemName: "waveform")
                    .foregroundColor(LayRunaTheme.Purple.primary)
                Text("Voice")
                    .font(LayRunaTheme.Typography.headline(14))
                    .fontWeight(.bold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
            }

            Text("Each tutor uses one ElevenLabs voice for lessons and café (multilingual). Preview a tutor to hear them in your target language. To use a different voice for a specific language (e.g. Korean for Claudia), add the voice ID in TutorVoiceCatalog.swift.")
                .font(LayRunaTheme.Typography.caption(12))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(LayRunaTheme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Purple.surface)
                .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 4)
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .stroke(LayRunaTheme.Purple.primary.opacity(0.25), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Actions
    
    private func saveSelection(_ personality: TutorPersonality) {
        UserDefaults.standard.set(personality.id, forKey: "selectedTutorPersonalityId")
        UserDefaults.standard.synchronize()
    }
    
    /// Target language code (2-letter) for tutor TTS so preview uses the same voice as in-app.
    private var targetLanguageCode: String {
        if let db = UserDefaults.standard.string(forKey: "targetLanguageDbCode"), !db.isEmpty { return db }
        let full = UserDefaults.standard.string(forKey: "targetLanguageCode") ?? "es"
        return full
    }

    private func previewVoice(_ personality: TutorPersonality) {
        previewingVoice = personality.id
        
        // Play a sample greeting in the user's target language so they hear how the tutor will sound
        Task {
            let sampleText = getSampleGreeting(for: personality)
            await ElevenLabsService.shared.speak(sampleText, language: targetLanguageCode, personalityId: personality.id)
            
            await MainActor.run {
                previewingVoice = nil
            }
        }
    }
    
    private func getSampleGreeting(for personality: TutorPersonality) -> String {
        switch personality.id {
        case "friendly":
            return "¡Hola! Soy Sofia, tu amiga. ¡Vamos a aprender juntos!"
        case "direct":
            return "Buenos días. Soy George. Empecemos la lección sin perder tiempo."
        case "playful":
            return "¡Hola amigo! Soy Kayla. ¿Listo para divertirte aprendiendo español?"
        case "calm":
            return "Bienvenido. Soy Claudia. Tómate tu tiempo, no hay prisa."
        case "business":
            return "Buenas tardes. Soy Fred. Comencemos con la sesión de hoy."
        default:
            return "¡Hola! Soy tu tutor de español."
        }
    }
}

// MARK: - Personality Card

struct PersonalityCard: View {
    let personality: TutorPersonality
    let isSelected: Bool
    let isPreviewingVoice: Bool
    let onSelect: () -> Void
    let onPreviewVoice: () -> Void
    
    /// Map personality ID to avatar name
    private var avatarName: String {
        switch personality.id {
        case "friendly": return "Sofia"
        case "direct": return "George"
        case "playful": return "Kayla"
        case "calm": return "Claudia"
        case "business": return "Fred"
        default: return "Sofia"
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.md) {
            // Header
            HStack {
                // Icon based on personality
                ZStack {
                    Circle()
                        .fill(personalityColor.opacity(0.14))
                        .frame(width: 50, height: 50)
                    
                    Image(systemName: personalityIcon)
                        .font(LayRunaTheme.Typography.title(22))
                        .foregroundColor(personalityColor)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    // Avatar name (Sofia, George, etc.)
                    Text(avatarName)
                        .font(LayRunaTheme.Typography.headline(16))
                        .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    
                    // Personality type as subtitle
                    Text(personality.displayName)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    
                    HStack(spacing: 4) {
                        energyBadge
                        styleBadge
                    }
                }
                
                Spacer()
                
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(LayRunaTheme.Typography.title(24))
                        .foregroundColor(LayRunaTheme.Purple.success)
                }
            }
            
            // Description
            Text(personality.description)
                .font(LayRunaTheme.Typography.body(14))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
            
            // Action Buttons
            HStack(spacing: LayRunaTheme.Spacing.md) {
                // Preview Voice Button
                Button(action: onPreviewVoice) {
                    HStack {
                        if isPreviewingVoice {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: LayRunaTheme.Purple.primary))
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "speaker.wave.2.fill")
                        }
                        Text(isPreviewingVoice ? "tutor_picker.playing".localized : "tutor_picker.preview_voice".localized)
                    }
                    .font(LayRunaTheme.Typography.caption(12))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.primary)
                    .padding(.horizontal, LayRunaTheme.Spacing.md)
                    .padding(.vertical, LayRunaTheme.Spacing.sm)
                    .background(
                        RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                            .fill(LayRunaTheme.Purple.surfaceLight)
                            .overlay(
                                RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                    .stroke(LayRunaTheme.Purple.primary.opacity(0.25), lineWidth: 1)
                            )
                    )
                }
                .disabled(isPreviewingVoice)
                
                Spacer()
                
                // Select Button
                Button(action: onSelect) {
                    Text(isSelected ? "tutor_picker.selected".localized : "tutor_picker.use_tutor".localized)
                        .font(LayRunaTheme.Typography.body(14))
                        .fontWeight(.semibold)
                        .foregroundColor(isSelected ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.textPrimary)
                        .padding(.horizontal, LayRunaTheme.Spacing.lg)
                        .padding(.vertical, LayRunaTheme.Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                .fill(isSelected ? LayRunaTheme.Purple.success.opacity(0.12) : LayRunaTheme.Gold.primary)
                        )
                }
            }
        }
        .padding(LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Purple.surface)
                .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .stroke(
                            isSelected ? LayRunaTheme.Gold.primary.opacity(0.55) : LayRunaTheme.Purple.textMuted.opacity(0.2),
                            lineWidth: isSelected ? 2 : 1
                        )
                )
        )
    }
    
    /// Brand-aligned accent per personality (olive + teal palette — no neon).
    private var personalityColor: Color {
        switch personality.id {
        case "friendly": return LayRunaTheme.Gold.primary
        case "direct": return LayRunaTheme.Purple.primary
        case "playful": return LayRunaTheme.Gold.primaryLight
        case "calm": return LayRunaTheme.Purple.primaryLight
        case "business": return LayRunaTheme.Purple.textSecondary
        default: return LayRunaTheme.Purple.primary
        }
    }
    
    private var personalityIcon: String {
        switch personality.id {
        case "friendly": return "heart.fill"
        case "direct": return "target"
        case "playful": return "star.fill"
        case "calm": return "leaf.fill"
        case "business": return "briefcase.fill"
        default: return "person.fill"
        }
    }
    
    private var energyBadge: some View {
        Text(personality.energyLevel.capitalized)
            .font(LayRunaTheme.Typography.mono(9))
            .foregroundColor(LayRunaTheme.Purple.textMuted)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(LayRunaTheme.Purple.backgroundDeep)
            )
    }
    
    private var styleBadge: some View {
        Text(personality.teachingStyle.capitalized)
            .font(LayRunaTheme.Typography.mono(9))
            .foregroundColor(personalityColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(personalityColor.opacity(0.12))
            )
    }
}

#Preview {
    PersonalityPickerView(selected: .constant(TutorPersonalityLibrary.defaultPersonality))
}
