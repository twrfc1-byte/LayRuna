// AppRootView.swift
// LayRuna - App Entry Point (UPDATED)
// Handles splash, auth, onboarding, placement assessment, and main app navigation
//
// FLOW:
// New User: Splash → Auth (Sign Up/Login) → Onboarding → Placement → Main App
// Returning User: Splash → Auto-login → Main App

import SwiftUI
import Supabase

/// Static tracker to survive view recreation (prevents infinite loops)
private enum SyncTracker {
    static var lastSyncedUserId: UUID? = nil
    static var lastSyncTime: Date? = nil
    
    static func shouldSync(userId: UUID) -> Bool {
        // Debounce: Don't sync same user within 10 seconds
        if userId == lastSyncedUserId,
           let lastTime = lastSyncTime,
           Date().timeIntervalSince(lastTime) < 10.0 {
            return false
        }
        return true
    }
    
    static func markSynced(userId: UUID) {
        lastSyncedUserId = userId
        lastSyncTime = Date()
    }
    
    static func reset() {
        lastSyncedUserId = nil
        lastSyncTime = nil
    }
}

struct AppRootView: View {
    @EnvironmentObject var session: AppSession
    @EnvironmentObject var userSession: UserSession
    @ObservedObject private var authService = LayRunaAuthService.shared
    
    @State private var isLoading = true
    @State private var loadingTimedOut = false
    
    // Check if user has completed onboarding/placement (UserDefaults fast path; both keys for CEFR + legacy)
    @AppStorage("hasCompletedPlacement") private var hasCompletedPlacement = false
    private var hasCompletedPlacementResolved: Bool {
        hasCompletedPlacement || UserDefaults.standard.bool(forKey: "has_completed_placement")
    }
    /// One-time: reset today's learning stats when user first lands in main app after onboarding
    @AppStorage("LayRuna_has_reset_tracking_after_placement") private var hasResetTrackingAfterPlacement = false
    
    var body: some View {
        Group {
            if isLoading && !loadingTimedOut {
                // Loading state - brief splash while checking auth
                loadingView
            } else if authService.isRestoringProgress {
                // Still restoring progress - show loading
                loadingView
            } else {
                // Route based on auth state
                switch authService.authState {
                case .unknown:
                    // Still checking auth state
                    loadingView
                    
                case .signedOut:
                    // Not authenticated - show auth flow
                    LayRunaAuthFlow()
                        .transition(.opacity)
                        .onAppear {
                            // Reset sync tracking when signed out
                            SyncTracker.reset()
                        }
                    
                case .signedIn(let user):
                    // Authenticated - check if onboarding completed
                    if !hasCompletedPlacementResolved {
                        // Show onboarding flow
                        LayRunaOnboardingContainer(didCompletePlacement: $hasCompletedPlacement)
                            .transition(.opacity)
                            .onAppear {
                                syncUserSessionOnce(user: user)
                            }
                    } else {
                        // Main app — preload ElevenLabs voices so first voice use is premium (fallback = ElevenLabs)
                        LayRunaMainTabView()
                            .transition(.opacity)
                            .onAppear {
                                syncUserSessionOnce(user: user)
                                // First time after placement: zero out today's stats so user doesn't see "2 words, 1 game" from stale data
                                if !hasResetTrackingAfterPlacement {
                                    LearningTracker.shared.resetTodaysProgress()
                                    hasResetTrackingAfterPlacement = true
                                }
                                // Schedule streak reminder notification if user has it enabled
                                StreakNotificationService.shared.configure()
                            }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: isLoading)
        .animation(.easeInOut(duration: 0.3), value: authService.authState.isSignedIn)
        .animation(.easeInOut(duration: 0.3), value: authService.isRestoringProgress)
        .animation(.easeInOut(duration: 0.3), value: hasCompletedPlacementResolved)
    }
    
    /// Sync UserSession only once per user to prevent infinite loops
    private func syncUserSessionOnce(user: LayRunaUser) {
        guard SyncTracker.shouldSync(userId: user.id) else {
            // Already synced recently, skip
            return
        }
        SyncTracker.markSynced(userId: user.id)
        userSession.updateFromAuth(user: user)
    }
    
    // MARK: - Loading View
    
    private var loadingView: some View {
        ZStack {
            AmbientBackgroundView(theme: .gold)
            
            VStack(spacing: 24) {
                // Full brand logo (mark + LAYRUNA + tagline)
                LayRunaFullLogo(maxWidth: 200)
                
                // Loading indicator
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: LayRunaTheme.Gold.primary))
                    .scaleEffect(1.2)
                
                Text("app.loading_session".localized)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
            }
        }
        .task {
            // Small delay for smoother transition
            try? await Task.sleep(nanoseconds: 800_000_000)
            
            await MainActor.run {
                isLoading = false
            }
        }
        .task {
            // Timeout after 5 seconds
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            await MainActor.run {
                if isLoading {
                    print("⚠️ Loading timed out, proceeding")
                    loadingTimedOut = true
                }
            }
        }
    }
}

// MARK: - Preview

#Preview {
    AppRootView()
        .environmentObject(AppSession())
        .environmentObject(UserSession.shared)
}


