import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var progressService = ProgressService.shared
    @ObservedObject private var authService = LayRunaAuthService.shared
    @ObservedObject private var userSession = UserSession.shared
    
    @State private var showResetConfirmation = false
    @State private var showResetSuccess = false
    @State private var isResetting = false
    @State private var showEditName = false
    @State private var editedName = ""
    @State private var showSignOutConfirmation = false
    @State private var isSigningOut = false
    
    // Change Password states
    @State private var showChangePassword = false
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmNewPassword = ""
    @State private var isChangingPassword = false
    @State private var changePasswordError: String?
    @State private var showChangePasswordSuccess = false
    
    // Delete Account states
    @State private var showDeleteConfirmation = false
    @State private var showDeleteFinalConfirmation = false
    @State private var deleteConfirmationText = ""
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @State private var showTutorMemoryView = false
    @State private var showMembershipPaywall = false
    
    // Language settings states
    @State private var showLanguageSettings = false
    @State private var selectedBaseLanguage: LayRunaLanguage?
    @State private var selectedTargetLanguage: LayRunaLanguage?
    @State private var isSavingLanguage = false
    
    // Region / accent (full locale e.g. es-MX vs es-ES)
    @State private var showRegionSettings = false
    @State private var regionDraftBase: LayRunaLanguage = UserSession.shared.baseLanguage
    @State private var regionDraftTarget: LayRunaLanguage = UserSession.shared.targetLanguage
    
    // Voice settings
    @AppStorage("useElevenLabs") private var useElevenLabs = true
    @AppStorage("speechRate") private var speechRate = 0.5
    @AppStorage("LayRuna_offline_mode_enabled") private var offlineModeEnabled = false
    
    // Notification settings
    @AppStorage("dailyReminders") private var dailyReminders = true
    @AppStorage("streakReminders") private var streakReminders = true
    
    var body: some View {
        NavigationStack {
            ZStack {
                LayRunaBackground(style: .mesh)
                
                List {
                    // Profile section
                    profileSection
                    
                    // Study preferences (NEW)
                    studyPreferencesSection

                    // Offline mode (Pro)
                    offlineModeSection
                    
                    // Voice settings
                    voiceSection

                    // Membership
                    membershipSection
                    
                    // Notifications
                    notificationsSection
                    
                    // Data & Privacy
                    dataSection
                    
                    // Account section (Sign Out)
                    accountSection
                    
                    // About
                    aboutSection
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("settings.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("alerts.done".localized) { dismiss() }
                }
            }
            .alert("alerts.reset_progress_title".localized, isPresented: $showResetConfirmation) {
                Button("alerts.cancel".localized, role: .cancel) { }
                Button("alerts.reset_everything".localized, role: .destructive) {
                    Task { await resetAllProgress() }
                }
            } message: {
                Text("alerts.reset_progress_message".localized)
            }
            .alert("alerts.progress_reset".localized, isPresented: $showResetSuccess) {
                Button("alerts.ok".localized) { }
            } message: {
                Text("alerts.progress_reset_message".localized)
            }
            .alert("alerts.sign_out_title".localized, isPresented: $showSignOutConfirmation) {
                Button("alerts.cancel".localized, role: .cancel) { }
                Button("button.sign_out".localized, role: .destructive) {
                    Task { await signOut() }
                }
            } message: {
                Text("alerts.sign_out_message".localized)
            }
            // Language settings sheet - at body level to avoid presentation conflicts
            .sheet(isPresented: $showLanguageSettings) {
                languageSettingsSheet
            }
            .sheet(isPresented: $showRegionSettings) {
                regionSettingsSheet
            }
            .sheet(isPresented: $showTutorMemoryView) {
                TutorMemoryViewerView()
            }
            .sheet(isPresented: $showMembershipPaywall) {
                LayRunaPaywallView()
                    .environmentObject(userSession)
            }
            // 🔧 FIX: Change Password sheet MUST be at NavigationStack level, not on Section.
            // Attaching .sheet to a Section inside a List is unreliable — the Section gets
            // lazily recreated by List when scrolling, resetting the binding → instant dismiss.
            .sheet(isPresented: $showChangePassword) {
                ChangePasswordSheet(
                    isPresented: $showChangePassword,
                    showSuccess: $showChangePasswordSuccess
                )
            }
        }
    }
    
    // MARK: - Profile Section
    
    private var profileSection: some View {
        Section {
            HStack(spacing: LayRunaDesignSystem.spacingMD) {
                // Avatar with initials
                Circle()
                    .fill(LayRunaDesignSystem.heroGradient)
                    .frame(width: 60, height: 60)
                    .overlay(
                        Text(userSession.userInitials)
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                    )
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(userSession.displayName)
                            .font(LayRunaDesignSystem.titleFont(18))
                            .foregroundColor(LayRunaDesignSystem.textNavy)
                        
                        Button {
                            editedName = userSession.displayName
                            showEditName = true
                        } label: {
                            Image(systemName: "pencil")
                                .font(LayRunaTheme.Typography.body(14))
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    if let progress = progressService.cachedProgress {
                        Text("settings.level_xp".localized.replacingOccurrences(of: "{level}", with: "\(progress.currentLevel)").replacingOccurrences(of: "{xp}", with: "\(progress.totalXp)"))
                            .font(LayRunaDesignSystem.captionFont(13))
                            .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
            }
            .padding(.vertical, 8)
            
            // Language info - tappable to edit
            Button {
                selectedBaseLanguage = userSession.baseLanguage
                selectedTargetLanguage = userSession.targetLanguage
                showLanguageSettings = true
            } label: {
                HStack {
                    Image(systemName: "globe")
                        .foregroundStyle(LayRunaDesignSystem.heroGradient)
                    Text("settings.learning_languages".localized.replacingOccurrences(of: "{target}", with: userSession.targetLanguageName))
                        .foregroundColor(LayRunaDesignSystem.textNavy)
                    Spacer()
                    Text("settings.from_language".localized.replacingOccurrences(of: "{base}", with: userSession.baseLanguageName))
                        .foregroundColor(.secondary)
                    Image(systemName: "chevron.right")
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(.secondary)
                }
            }
            
            Button {
                regionDraftBase = userSession.baseLanguage
                regionDraftTarget = userSession.targetLanguage
                showRegionSettings = true
            } label: {
                HStack {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundStyle(LayRunaDesignSystem.heroGradient)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("settings.region_and_accent".localized)
                            .foregroundColor(LayRunaDesignSystem.textNavy)
                        Text("settings.region_and_accent_subtitle".localized)
                            .font(LayRunaDesignSystem.captionFont(12))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(.secondary)
                }
            }
        } header: {
            Text("settings.profile".localized)
        }
        // NOTE: Language settings sheet moved to body level to avoid presentation conflicts
        .alert("alerts.edit_name".localized, isPresented: $showEditName) {
            TextField("auth.your_name".localized, text: $editedName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
            Button("alerts.cancel".localized, role: .cancel) { }
            Button("alerts.save".localized) {
                let trimmed = editedName.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty {
                    userSession.displayName = trimmed
                }
            }
        } message: {
            Text("settings.tutor_name_help".localized)
        }
    }
    
    // MARK: - Language Settings Sheet
    
    private var languageSettingsSheet: some View {
        NavigationStack {
            ZStack {
                LayRunaBackground(style: .mesh)
                
                List {
                    // Base Language (I speak...)
                    Section {
                        ForEach(LayRunaLanguage.all.filter { $0.code != selectedTargetLanguage?.code }, id: \.id) { language in
                            Button {
                                selectedBaseLanguage = language
                            } label: {
                                HStack {
                                    Text(language.name)
                                        .foregroundColor(LayRunaDesignSystem.textNavy)
                                    Spacer()
                                    if selectedBaseLanguage?.code == language.code {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(LayRunaDesignSystem.heroGradient)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("settings.i_speak".localized)
                    } footer: {
                        Text("settings.native_language_hint".localized)
                    }
                    
                    // Target Language (I want to learn...)
                    Section {
                        ForEach(LayRunaLanguage.all.filter { $0.code != selectedBaseLanguage?.code }, id: \.id) { language in
                            Button {
                                selectedTargetLanguage = language
                            } label: {
                                HStack {
                                    Text(language.name)
                                        .foregroundColor(LayRunaDesignSystem.textNavy)
                                    Spacer()
                                    if selectedTargetLanguage?.code == language.code {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(LayRunaDesignSystem.heroGradient)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("settings.i_want_to_learn".localized)
                    } footer: {
                        Text("settings.studying_language_hint".localized)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("settings.language_settings".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("alerts.cancel".localized) {
                        showLanguageSettings = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("alerts.save".localized) {
                        saveLanguageSettings()
                    }
                    .disabled(isSavingLanguage)
                }
            }
            .overlay {
                if isSavingLanguage {
                    Color.black.opacity(0.15)
                        .ignoresSafeArea()
                        .overlay(
                            ProgressView("alerts.saving".localized)
                                .padding()
                                .background(Color(.systemBackground))
                                .cornerRadius(10)
                        )
                }
            }
        }
    }
    
    // MARK: - Region & accent sheet
    
    private var regionSettingsSheet: some View {
        NavigationStack {
            ZStack {
                LayRunaBackground(style: .mesh)
                
                List {
                    if LayRunaLanguage.hasMultipleRegions(shortCode: userSession.baseLanguage.shortCode) {
                        Section {
                            ForEach(
                                LayRunaLanguage.regions(forBase: userSession.baseLanguage.shortCode),
                                id: \.id
                            ) { language in
                                Button {
                                    regionDraftBase = language
                                } label: {
                                    HStack {
                                        Text(language.name)
                                            .foregroundColor(LayRunaDesignSystem.textNavy)
                                        Spacer()
                                        if regionDraftBase.code == language.code {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(LayRunaDesignSystem.heroGradient)
                                        }
                                    }
                                }
                            }
                        } header: {
                            Text("settings.region_section_base".localized)
                        } footer: {
                            Text("settings.region_footer_base".localized)
                        }
                    }
                    
                    if LayRunaLanguage.hasMultipleRegions(shortCode: userSession.targetLanguage.shortCode) {
                        Section {
                            ForEach(
                                LayRunaLanguage.regions(forBase: userSession.targetLanguage.shortCode),
                                id: \.id
                            ) { language in
                                Button {
                                    regionDraftTarget = language
                                } label: {
                                    HStack {
                                        Text(language.name)
                                            .foregroundColor(LayRunaDesignSystem.textNavy)
                                        Spacer()
                                        if regionDraftTarget.code == language.code {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(LayRunaDesignSystem.heroGradient)
                                        }
                                    }
                                }
                            }
                        } header: {
                            Text("settings.region_section_target".localized)
                        } footer: {
                            Text("settings.region_footer_target".localized)
                        }
                    }
                    
                    if !LayRunaLanguage.hasMultipleRegions(shortCode: userSession.baseLanguage.shortCode),
                       !LayRunaLanguage.hasMultipleRegions(shortCode: userSession.targetLanguage.shortCode) {
                        Section {
                            Text("settings.region_none_needed".localized)
                                .font(LayRunaDesignSystem.captionFont(14))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("settings.region_settings_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                regionDraftBase = userSession.baseLanguage
                regionDraftTarget = userSession.targetLanguage
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("alerts.cancel".localized) {
                        showRegionSettings = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("alerts.save".localized) {
                        saveRegionSettings()
                    }
                    .disabled(isSavingLanguage)
                }
            }
            .overlay {
                if isSavingLanguage {
                    Color.black.opacity(0.15)
                        .ignoresSafeArea()
                        .overlay(
                            ProgressView("alerts.saving".localized)
                                .padding()
                                .background(Color(.systemBackground))
                                .cornerRadius(10)
                        )
                }
            }
        }
    }
    
    private func saveLanguageSettings() {
        guard let base = selectedBaseLanguage, let target = selectedTargetLanguage else { return }
        
        isSavingLanguage = true
        
        // Update UserSession (didSet persists UserDefaults)
        userSession.baseLanguage = base
        userSession.targetLanguage = target
        
        print("🌍 Settings: Saving language preferences:")
        print("   Base: \(base.name) (\(base.shortCode))")
        print("   Target: \(target.name) (\(target.shortCode))")
        
        Task {
            await LayRunaAuthService.shared.saveLanguagePreferences(
                targetLanguageCode: target.code,
                targetLanguageName: target.name,
                baseLanguageCode: base.shortCode,
                baseLanguageName: base.name
            )
            
            await MainActor.run {
                isSavingLanguage = false
                showLanguageSettings = false
                print("☁️ Settings: Language preferences synced to cloud")
                NotificationCenter.default.post(name: .decksDidChange, object: nil)
            }
        }
    }
    
    private func saveRegionSettings() {
        isSavingLanguage = true
        
        userSession.baseLanguage = regionDraftBase
        userSession.targetLanguage = regionDraftTarget
        
        print("🌍 Settings: Saving region preferences:")
        print("   Base: \(regionDraftBase.name) (\(regionDraftBase.code))")
        print("   Target: \(regionDraftTarget.name) (\(regionDraftTarget.code))")
        
        Task {
            await LayRunaAuthService.shared.saveLanguagePreferences(
                targetLanguageCode: regionDraftTarget.code,
                targetLanguageName: regionDraftTarget.name,
                baseLanguageCode: regionDraftBase.shortCode,
                baseLanguageName: regionDraftBase.name
            )
            
            await MainActor.run {
                isSavingLanguage = false
                showRegionSettings = false
                print("☁️ Settings: Region preferences synced to cloud")
                NotificationCenter.default.post(name: .decksDidChange, object: nil)
            }
        }
    }
    
    // MARK: - Study Preferences Section (NEW)
    
    private var studyPreferencesSection: some View {
        Section {
            // Card orientation toggle
            Toggle(isOn: $userSession.showTargetLanguageFirst) {
                HStack {
                    Image(systemName: "rectangle.2.swap")
                        .foregroundStyle(LayRunaDesignSystem.heroGradient)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("settings.flip_card_direction".localized)
                        Text(userSession.cardModeDescription)
                            .font(LayRunaDesignSystem.captionFont(12))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .tint(LayRunaDesignSystem.primaryIndigo)
        } header: {
            Text("settings.study_preferences".localized)
        } footer: {
            Text("settings.flip_explanation".localized.replacingOccurrences(of: "{target}", with: userSession.targetLanguageName).replacingOccurrences(of: "{base}", with: userSession.baseLanguageName))
        }
    }

    // MARK: - Offline Mode Section

    private var offlineModeSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { offlineModeEnabled },
                set: { requested in
                    if requested && !userSession.canAccess(.offlineMode) {
                        userSession.subscriptionManager.showPaywall = true
                        return
                    }
                    offlineModeEnabled = requested
                    LayRunaConfig.setOfflineModeEnabled(requested)
                }
            )) {
                HStack {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .foregroundStyle(LayRunaDesignSystem.heroGradient)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("settings.offline_mode".localized)
                        Text(
                            offlineModeEnabled
                            ? "settings.offline_mode_on_desc".localized
                            : "settings.offline_mode_off_desc".localized
                        )
                        .font(LayRunaDesignSystem.captionFont(12))
                        .foregroundColor(.secondary)
                    }
                }
            }
            .tint(LayRunaDesignSystem.primaryIndigo)
        } header: {
            Text("settings.offline_mode_header".localized)
        } footer: {
            Text("settings.offline_mode_footer".localized)
        }
    }
    
    // MARK: - Voice Section
    
    private var voiceSection: some View {
        Section {
            Toggle(isOn: $useElevenLabs) {
                HStack {
                    Image(systemName: "waveform")
                        .foregroundStyle(LayRunaDesignSystem.heroGradient)
                    Text("settings.voice".localized)
                }
            }
            .tint(LayRunaDesignSystem.primaryIndigo)
            .onAppear {
                ElevenLabsService.shared.setElevenLabsEnabled(useElevenLabs)
            }
            .onChange(of: useElevenLabs) { _, enabled in
                ElevenLabsService.shared.setElevenLabsEnabled(enabled)
            }
            
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "tortoise")
                        .foregroundColor(.secondary)
                    Slider(value: $speechRate, in: 0.3...0.7, step: 0.1)
                        .tint(LayRunaDesignSystem.primaryIndigo)
                    Image(systemName: "hare")
                        .foregroundColor(.secondary)
                }
                Text("settings.speech_speed".localized)
                    .font(LayRunaDesignSystem.captionFont(12))
                    .foregroundColor(.secondary)
            }
        } header: {
            Text("settings.voice".localized)
        } footer: {
            EmptyView()
        }
    }

    // MARK: - Membership Section

    private var membershipSection: some View {
        Section {
            HStack {
                Image(systemName: "crown.fill")
                    .foregroundColor(.yellow)
                Text("settings.membership".localized)
                Spacer()
                Text(userSession.subscriptionManager.subscriptionTier.displayName)
                    .foregroundColor(.secondary)
            }

            HStack {
                Image(systemName: "rectangle.stack.fill")
                    .foregroundStyle(LayRunaDesignSystem.heroGradient)
                Text("settings.daily_deck_limit".localized)
                Spacer()
                let limit = userSession.subscriptionManager.subscriptionTier.dailyDeckLimit
                Text(limit == .max ? "settings.unlimited".localized : "\(limit)")
                    .foregroundColor(.secondary)
            }

            HStack {
                Image(systemName: "chart.bar.fill")
                    .foregroundStyle(LayRunaDesignSystem.heroGradient)
                Text("settings.decks_used_today".localized)
                Spacer()
                Text("\(userSession.subscriptionManager.dailyDecksUsed)")
                    .foregroundColor(.secondary)
            }

            HStack {
                Image(systemName: "gamecontroller.fill")
                    .foregroundStyle(LayRunaDesignSystem.heroGradient)
                Text("settings.games_per_day_limit".localized)
                Spacer()
                Text(userSession.subscriptionManager.dailyGamesLimit.map(String.init) ?? "settings.unlimited".localized)
                    .foregroundColor(.secondary)
            }

            HStack {
                Image(systemName: "cup.and.saucer.fill")
                    .foregroundStyle(LayRunaDesignSystem.heroGradient)
                Text("settings.cafe_minutes_per_day".localized)
                Spacer()
                Text(userSession.subscriptionManager.dailyCafeMinutesLimit.map { "settings.minutes_short".localized(with: ["count": "\($0)"]) } ?? "settings.unlimited".localized)
                    .foregroundColor(.secondary)
            }

            Button {
                showMembershipPaywall = true
            } label: {
                HStack {
                    Image(systemName: "sparkles")
                        .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                    Text("settings.manage_or_upgrade".localized)
                        .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                }
            }

            Button {
                Task {
                    _ = try? await userSession.subscriptionManager.restorePurchases()
                }
            } label: {
                HStack {
                    Image(systemName: "arrow.clockwise")
                        .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                    Text("subscription.restore".localized)
                        .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                }
            }
        } header: {
            Text("settings.membership".localized)
        } footer: {
            Text("settings.membership_footer".localized)
        }
    }
    
    // MARK: - Notifications Section
    
    private var notificationsSection: some View {
        Section {
            Toggle(isOn: $dailyReminders) {
                HStack {
                    Image(systemName: "bell.badge")
                        .foregroundStyle(LayRunaDesignSystem.heroGradient)
                    Text("settings.daily_reminders".localized)
                }
            }
            .tint(LayRunaDesignSystem.primaryIndigo)
            
            Toggle(isOn: $streakReminders) {
                HStack {
                    Image(systemName: "flame.fill")
                        .foregroundColor(LayRunaDesignSystem.accentCoral)
                    Text("settings.streak_reminders".localized)
                }
            }
            .tint(LayRunaDesignSystem.primaryIndigo)
            .onChange(of: streakReminders) { _, enabled in
                StreakNotificationService.shared.setStreakReminders(enabled: enabled)
            }
        } header: {
            Text("settings.notifications".localized)
        } footer: {
            Text("settings.notification_explanation".localized)
        }
    }
    
    // MARK: - Data Section
    
    private var dataSection: some View {
        Section {
            Button {
                showResetConfirmation = true
            } label: {
                HStack {
                    Image(systemName: "arrow.counterclockwise")
                        .foregroundColor(LayRunaDesignSystem.errorRose)
                    Text("settings.reset_all_progress".localized)
                        .foregroundColor(LayRunaDesignSystem.errorRose)
                    
                    Spacer()
                    
                    if isResetting {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }
            }
            .disabled(isResetting)
            
            Button {
                showTutorMemoryView = true
            } label: {
                HStack {
                    Image(systemName: "brain.head.profile")
                        .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                    Text("settings.view_tutor_memory".localized)
                        .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                }
            }
            
            Button {
                // Clear tutor memory
                TutorMemoryService.shared.clearMemory()
            } label: {
                HStack {
                    Image(systemName: "brain")
                        .foregroundColor(.orange)
                    Text("settings.clear_tutor_memory".localized)
                        .foregroundColor(.orange)
                }
            }
            
            // TODO: Implement data export — post-launch v1.1
            // Button hidden until export functionality is built
        } header: {
            Text("settings.data_privacy".localized)
        } footer: {
            Text("settings.data_explanation".localized)
        }
    }
    
    // MARK: - About Section
    
    private var aboutSection: some View {
        Section {
            HStack {
                Text("settings.version".localized)
                Spacer()
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                    .foregroundColor(.secondary)
            }
            
            Link(destination: LayRunaConfig.privacyPolicyURL) {
                HStack {
                    Text("settings.privacy_policy".localized)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Link(destination: LayRunaConfig.termsOfServiceURL) {
                HStack {
                    Text("settings.terms_of_service".localized)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        } header: {
            Text("settings.about".localized)
        }
    }
    
    // MARK: - Account Section
    
    private var accountSection: some View {
        Section {
            // Show current account info
            if let email = userSession.userEmail {
                HStack {
                    Image(systemName: "envelope.fill")
                        .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                    Text(email)
                        .foregroundColor(.secondary)
                }
            }
            
            // Change Password button (only for email users, not Apple Sign In)
            if userSession.authProvider == .email {
                Button {
                    showChangePassword = true
                } label: {
                    HStack {
                        Image(systemName: "key.fill")
                            .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                        Text("settings.change_password".localized)
                            .foregroundColor(LayRunaDesignSystem.textNavy)
                    }
                }
            }
            
            // Sign Out button
            Button {
                showSignOutConfirmation = true
            } label: {
                HStack {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .foregroundColor(LayRunaDesignSystem.errorRose)
                    Text("settings.sign_out".localized)
                        .foregroundColor(LayRunaDesignSystem.errorRose)
                    
                    Spacer()
                    
                    if isSigningOut {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }
            }
            .disabled(isSigningOut)
            
            // Delete Account button
            Button {
                showDeleteConfirmation = true
            } label: {
                HStack {
                    Image(systemName: "trash.fill")
                        .foregroundColor(LayRunaDesignSystem.errorRose)
                    Text("settings.delete_account".localized)
                        .foregroundColor(LayRunaDesignSystem.errorRose)
                    Spacer()
                    if isDeletingAccount {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }
            }
            .disabled(isDeletingAccount)
        } header: {
            Text("settings.account".localized)
        } footer: {
            if userSession.isAuthenticated {
                Text("settings.signed_in_as".localized.replacingOccurrences(of: "{name}", with: userSession.displayName))
            }
        }
        .alert("alerts.password_changed".localized, isPresented: $showChangePasswordSuccess) {
            Button("alerts.ok".localized) { }
        } message: {
            Text("alerts.password_changed_message".localized)
        }
        .alert("alerts.delete_account_title".localized, isPresented: $showDeleteConfirmation) {
            Button("alerts.cancel".localized, role: .cancel) { }
            Button("button.continue".localized, role: .destructive) {
                showDeleteFinalConfirmation = true
            }
        } message: {
            Text("alerts.delete_account_message".localized)
        }
        .alert("alerts.final_confirmation".localized, isPresented: $showDeleteFinalConfirmation) {
            TextField("alerts.type_delete".localized, text: $deleteConfirmationText)
                .textInputAutocapitalization(.characters)
            Button("alerts.cancel".localized, role: .cancel) {
                deleteConfirmationText = ""
            }
            Button("button.delete_forever".localized, role: .destructive) {
                if deleteConfirmationText.uppercased() == "DELETE" {
                    Task { await deleteAccount() }
                }
            }
            .disabled(deleteConfirmationText.uppercased() != "DELETE")
        } message: {
            Text("alerts.type_delete".localized)
        }
        .alert("common.error".localized, isPresented: .init(
            get: { deleteAccountError != nil },
            set: { if !$0 { deleteAccountError = nil } }
        )) {
            Button("alerts.ok".localized) { deleteAccountError = nil }
        } message: {
            Text(deleteAccountError ?? "common.error_occurred".localized)
        }
    }
    
    // MARK: - Reset Progress
    
    private func resetAllProgress() async {
        isResetting = true
        
        do {
            try await ProgressService.shared.resetAllProgress()
            
            // Also clear local app storage
            UserDefaults.standard.removeObject(forKey: "placementComplete")
            UserDefaults.standard.removeObject(forKey: "placementLevelCode")
            UserDefaults.standard.removeObject(forKey: "onboardingComplete")
            
            // Clear tutor memory as well
            TutorMemoryService.shared.clearMemory()
            
            await MainActor.run {
                isResetting = false
                showResetSuccess = true
            }
        } catch {
            await MainActor.run {
                isResetting = false
                print("Failed to reset progress: \(error)")
            }
        }
    }
    
    // MARK: - Sign Out
    
    private func signOut() async {
        isSigningOut = true
        
        do {
            try await authService.signOut()
            
            // Clear user session data
            userSession.clearAuthData()
            
            // Clear placement flag so they go through onboarding on next sign in
            UserDefaults.standard.removeObject(forKey: "hasCompletedPlacement")
            UserDefaults.standard.removeObject(forKey: "LayRuna_has_reset_tracking_after_placement")
            
            await MainActor.run {
                isSigningOut = false
                dismiss()
            }
        } catch {
            await MainActor.run {
                isSigningOut = false
                print("Failed to sign out: \(error)")
            }
        }
    }
    
    // MARK: - Delete Account
    
    private func deleteAccount() async {
        isDeletingAccount = true
        deleteAccountError = nil
        
        do {
            try await authService.deleteAccount()
            
            // Clear all local data
            userSession.clearAuthData()
            UserDefaults.standard.removeObject(forKey: "hasCompletedPlacement")
            UserDefaults.standard.removeObject(forKey: "LayRuna_has_reset_tracking_after_placement")
            UserDefaults.standard.removeObject(forKey: "placementComplete")
            UserDefaults.standard.removeObject(forKey: "placementLevelCode")
            UserDefaults.standard.removeObject(forKey: "onboardingComplete")
            TutorMemoryService.shared.clearMemory()
            
            await MainActor.run {
                isDeletingAccount = false
                deleteConfirmationText = ""
                dismiss()
            }
        } catch {
            await MainActor.run {
                isDeletingAccount = false
                deleteAccountError = error.localizedDescription
            }
        }
    }
}

// MARK: - Change Password Sheet

struct ChangePasswordSheet: View {
    @Binding var isPresented: Bool
    @Binding var showSuccess: Bool
    
    // Don't use @ObservedObject here - it causes the sheet to dismiss when auth service updates
    // Instead, just reference the singleton directly in the async function
    
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showPasswords = false
    @State private var isUpdating = false
    @State private var errorMessage: String?
    
    private var passwordsMatch: Bool {
        !newPassword.isEmpty && newPassword == confirmPassword
    }
    
    private var isFormValid: Bool {
        !currentPassword.isEmpty && newPassword.count >= 6 && passwordsMatch
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                LayRunaBackground(style: .mesh)
                
                VStack(spacing: 24) {
                    // Icon
                    ZStack {
                        Circle()
                            .fill(LayRunaDesignSystem.primaryIndigo.opacity(0.2))
                            .frame(width: 80, height: 80)
                        Image(systemName: "key.fill")
                            .font(LayRunaTheme.Typography.title(28))
                            .foregroundColor(LayRunaDesignSystem.primaryIndigo)
                    }
                    .padding(.top, 20)
                    
                    Text("settings.change_password".localized)
                        .font(LayRunaDesignSystem.titleFont(24))
                        .foregroundColor(LayRunaDesignSystem.textNavy)
                    
                    VStack(spacing: 16) {
                        // Current password
                        SecureFieldWithToggle(
                            placeholder: "auth.current_password".localized,
                            text: $currentPassword,
                            showPassword: $showPasswords
                        )
                        
                        Divider()
                            .padding(.vertical, 8)
                        
                        // New password
                        SecureFieldWithToggle(
                            placeholder: "auth.new_password".localized,
                            text: $newPassword,
                            showPassword: $showPasswords
                        )
                        
                        // Confirm new password
                        SecureFieldWithToggle(
                            placeholder: "auth.confirm_password".localized,
                            text: $confirmPassword,
                            showPassword: $showPasswords
                        )
                        
                        // Password match indicator
                        if !confirmPassword.isEmpty {
                            HStack {
                                Image(systemName: passwordsMatch ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .foregroundColor(passwordsMatch ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.error)
                                Text(passwordsMatch ? "auth.passwords_match".localized : "auth.passwords_dont_match".localized)
                                    .font(LayRunaTheme.Typography.body(14))
                                    .foregroundColor(passwordsMatch ? LayRunaTheme.Purple.success : LayRunaTheme.Purple.error)
                                Spacer()
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    
                    // Error message
                    if let error = errorMessage {
                        Text(error)
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Purple.error)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    
                    // Update button
                    Button {
                        Task { await changePassword() }
                    } label: {
                        HStack {
                            if isUpdating {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Text("auth.update_password".localized)
                                    .font(LayRunaTheme.Typography.headline(17))
                            }
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(LayRunaDesignSystem.primaryIndigo)
                        )
                    }
                    .disabled(!isFormValid || isUpdating)
                    .opacity(isFormValid ? 1 : 0.6)
                    .padding(.horizontal, 24)
                    
                    Spacer()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("alerts.cancel".localized) {
                        isPresented = false
                    }
                }
            }
        }
        .interactiveDismissDisabled(isUpdating) // Prevent swipe dismiss while updating
    }
    
    private func changePassword() async {
        isUpdating = true
        errorMessage = nil
        
        // Capture the auth service reference outside the MainActor blocks
        let authService = LayRunaAuthService.shared
        
        do {
            // First verify current password by reauthenticating
            try await authService.reauthenticate(password: currentPassword)
            
            // Then update to new password
            try await authService.updatePassword(newPassword: newPassword)
            
            await MainActor.run {
                isUpdating = false
                showSuccess = true
                isPresented = false
            }
        } catch {
            await MainActor.run {
                isUpdating = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Secure Field With Toggle

struct SecureFieldWithToggle: View {
    let placeholder: String
    @Binding var text: String
    @Binding var showPassword: Bool
    
    var body: some View {
        HStack {
            if showPassword {
                TextField(placeholder, text: $text)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } else {
                SecureField(placeholder, text: $text)
                    .textContentType(.password)
            }
            
            Button {
                showPassword.toggle()
            } label: {
                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.systemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(.systemGray4), lineWidth: 1)
        )
    }
}

// MARK: - Preview

#Preview {
    SettingsView()
}
