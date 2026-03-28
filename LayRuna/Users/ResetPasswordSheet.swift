// ResetPasswordSheet.swift
// LayRuna - Password Reset View
// Shown when user clicks password reset link from email

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI

struct ResetPasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var deepLinkHandler: DeepLinkHandler
    @ObservedObject private var authService = LayRunaAuthService.shared
    
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showPassword = false
    @State private var isUpdating = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showSuccess = false
    
    var passwordsMatch: Bool {
        !newPassword.isEmpty && newPassword == confirmPassword
    }
    
    var isFormValid: Bool {
        newPassword.count >= 6 && passwordsMatch
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackgroundView(theme: .gold)
                
                VStack(spacing: 24) {
                    // Icon
                    ZStack {
                        Circle()
                            .fill(LayRunaTheme.Gold.primary.opacity(0.2))
                            .frame(width: 80, height: 80)
                        Image(systemName: "key.fill")
                            .font(LayRunaTheme.Typography.title(28))
                            .foregroundColor(LayRunaTheme.Gold.primary)
                    }
                    .padding(.top, 40)
                    
                    Text("auth.set_new_password".localized)
                        .font(LayRunaTheme.Typography.title(24))
                    .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    
                    Text("auth.enter_your_new_password_below".localized)
                        .font(LayRunaTheme.Typography.body(15))
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    
                    VStack(spacing: 16) {
                        // New password field
                        AuthSecureField(
                            icon: "lock.fill",
                            placeholder: "auth.new_password".localized,
                            text: $newPassword,
                            showPassword: $showPassword
                        )
                        
                        // Confirm password field
                        AuthSecureField(
                            icon: "lock.fill",
                            placeholder: "auth.confirm_password".localized,
                            text: $confirmPassword,
                            showPassword: $showPassword
                        )
                        
                        // Password match indicator
                        if !confirmPassword.isEmpty {
                            HStack {
                                Image(systemName: passwordsMatch ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .foregroundColor(passwordsMatch ? .green : .red)
                                Text(passwordsMatch ? "auth.passwords_match".localized : "auth.passwords_dont_match".localized)
                                    .font(LayRunaTheme.Typography.body(14))
                                    .foregroundColor(passwordsMatch ? .green : .red)
                                Spacer()
                            }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 20)
                    
                    // Error message
                    if showError {
                        Text(errorMessage)
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                            .transition(.opacity)
                    }
                    
                    // Success message
                    if showSuccess {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("auth.password_updated_successfully".localized)
                                .font(LayRunaTheme.Typography.body(14))
                                .foregroundColor(.green)
                        }
                        .transition(.opacity)
                    }
                    
                    // Update button
                    Button {
                        Task { await updatePassword() }
                    } label: {
                        HStack {
                            if isUpdating {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .black))
                            } else {
                                Text("auth.update_password".localized)
                                    .font(LayRunaTheme.Typography.headline(17))
                            }
                        }
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(LayRunaTheme.Gold.primary)
                        )
                    }
                    .disabled(isUpdating || !isFormValid || showSuccess)
                    .opacity(isFormValid && !showSuccess ? 1 : 0.6)
                    .padding(.horizontal, 28)
                    
                    Spacer()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("button.cancel".localized) {
                        deepLinkHandler.clearResetState()
                        dismiss()
                    }
                    .foregroundColor(LayRunaTheme.Gold.textPrimary)
                }
            }
            .animation(.easeInOut, value: showError)
            .animation(.easeInOut, value: showSuccess)
        }
    }
    
    private func updatePassword() async {
        showError = false
        isUpdating = true
        
        defer { isUpdating = false }
        
        do {
            try await authService.updatePassword(newPassword: newPassword)
            
            await MainActor.run {
                showSuccess = true
            }
            
            // Auto-dismiss after success
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            
            await MainActor.run {
                deepLinkHandler.clearResetState()
                dismiss()
            }
            
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}

// MARK: - Preview

#Preview {
    ResetPasswordSheet()
        .environmentObject(DeepLinkHandler.shared)
}
