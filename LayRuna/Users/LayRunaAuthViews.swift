// LayRunaAuthViews.swift
// LayRuna - Authentication UI Views
// Login, Register, Forgot Password screens
// UPDATED: Added keyboard dismiss on button taps and background tap

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI
import AuthenticationServices

// MARK: - Auth Flow Container

struct LayRunaAuthFlow: View {
    @ObservedObject private var authService = LayRunaAuthService.shared
    @State private var currentScreen: AuthScreen = .login
    @State private var showForgotPassword = false
    
    enum AuthScreen {
        case login
        case register
    }
    
    var body: some View {
        ZStack {
            // Background - tap here to dismiss keyboard
            // 🔧 FIX: Only the background intercepts taps, NOT the root ZStack
            // Putting .onTapGesture on the ZStack steals taps from the .sheet on iOS 17+
            AmbientBackgroundView(theme: .gold)
                .contentShape(Rectangle())
                .onTapGesture {
                    hideKeyboard()
                }
            
            VStack(spacing: 0) {
                // Logo header
                authHeader
                    .padding(.top, 60)
                
                Spacer()
                
                // Auth form
                Group {
                    switch currentScreen {
                    case .login:
                        LoginForm(
                            onSwitchToRegister: { currentScreen = .register },
                            onForgotPassword: { showForgotPassword = true }
                        )
                    case .register:
                        RegisterForm(
                            onSwitchToLogin: { currentScreen = .login },
                            onSignupSuccess: { currentScreen = .login }
                        )
                    }
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
                .animation(.easeInOut(duration: 0.3), value: currentScreen)
                
                Spacer()
            }
        }
        .sheet(isPresented: $showForgotPassword) {
            ForgotPasswordSheet()
        }
    }
    
    private var authHeader: some View {
        VStack(spacing: 16) {
            // Full brand logo (mark + LAYRUNA + tagline)
            LayRunaFullLogo(maxWidth: 160)
            
            Text(currentScreen == .login ? "auth.welcome_back".localized : "auth.create_account_header".localized)
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Gold.textSecondary)
        }
    }
}

// MARK: - Login Form

struct LoginForm: View {
    @ObservedObject private var authService = LayRunaAuthService.shared
    
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var showError = false
    @State private var errorMessage = ""
    
    // ADDED: Focus state for keyboard management
    @FocusState private var focusedField: LoginField?
    
    enum LoginField {
        case email, password
    }
    
    let onSwitchToRegister: () -> Void
    let onForgotPassword: () -> Void
    
    var body: some View {
        VStack(spacing: 20) {
            // Email field
            AuthTextField(
                icon: "envelope.fill",
                placeholder: "auth.email".localized,
                text: $email,
                keyboardType: .emailAddress,
                autocapitalization: .never
            )
            .focused($focusedField, equals: .email)
            .submitLabel(.next)
            .onSubmit { focusedField = .password }
            
            // Password field
            AuthSecureField(
                icon: "lock.fill",
                placeholder: "auth.password".localized,
                text: $password,
                showPassword: $showPassword
            )
            .focused($focusedField, equals: .password)
            .submitLabel(.go)
            .onSubmit {
                focusedField = nil
                Task { await signIn() }
            }
            
            // Forgot password
            HStack {
                Spacer()
                Button {
                    // 🔧 FIX: Dismiss keyboard first, then present sheet after a brief delay
                    // Presenting sheet while keyboard is animating away causes layout race → instant dismiss
                    focusedField = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        onForgotPassword()
                    }
                } label: {
                    Text("auth.forgot_password".localized)
                        .font(LayRunaTheme.Typography.body(14))
                        .foregroundColor(LayRunaTheme.Gold.primary)
                }
            }
            .padding(.top, -8)
            
            // Error message
            if showError {
                Text(errorMessage)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Purple.error)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
            
            // Sign in button
            Button {
                focusedField = nil  // Dismiss keyboard
                Task { await signIn() }
            } label: {
                HStack {
                    if authService.isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .black))
                    } else {
                        Text("auth.sign_in".localized)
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
            .disabled(authService.isLoading || email.isEmpty || password.isEmpty)
            .opacity(email.isEmpty || password.isEmpty ? 0.6 : 1)
            
            // Divider
            HStack {
                Rectangle()
                    .fill(LayRunaTheme.Gold.textMuted.opacity(0.4))
                    .frame(height: 1)
                Text("auth.or".localized)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
                Rectangle()
                    .fill(LayRunaTheme.Gold.textMuted.opacity(0.4))
                    .frame(height: 1)
            }
            .padding(.vertical, 8)
            
            // Apple Sign In
            AppleSignInButton()
            
            // Switch to register
            HStack(spacing: 4) {
                Text("auth.dont_have_account".localized)
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
                Button {
                    focusedField = nil
                    onSwitchToRegister()
                } label: {
                    Text("auth.sign_up".localized)
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Gold.primary)
                }
            }
            .font(LayRunaTheme.Typography.body(15))
            .padding(.top, 8)
        }
        .padding(.horizontal, 28)
    }
    
    private func signIn() async {
        showError = false
        
        do {
            try await authService.signIn(email: email, password: password)
        } catch let error as LayRunaAuthError {
            errorMessage = error.localizedDescription
            showError = true
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

// MARK: - Register Form

struct RegisterForm: View {
    @ObservedObject private var authService = LayRunaAuthService.shared
    
    @State private var displayName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var showPassword = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showSuccess = false
    
    // ADDED: Focus state for keyboard management
    @FocusState private var focusedField: RegisterField?
    
    enum RegisterField {
        case name, email, password, confirmPassword
    }
    
    let onSwitchToLogin: () -> Void
    let onSignupSuccess: () -> Void
    
    var passwordsMatch: Bool {
        !password.isEmpty && password == confirmPassword
    }
    
    var isFormValid: Bool {
        !displayName.isEmpty && !email.isEmpty && password.count >= 6 && passwordsMatch
    }
    
    var body: some View {
        VStack(spacing: 20) {
            // Name field
            AuthTextField(
                icon: "person.fill",
                placeholder: "auth.your_name".localized,
                text: $displayName,
                autocapitalization: .words
            )
            .focused($focusedField, equals: .name)
            .submitLabel(.next)
            .onSubmit { focusedField = .email }
            
            // Email field
            AuthTextField(
                icon: "envelope.fill",
                placeholder: "auth.email".localized,
                text: $email,
                keyboardType: .emailAddress,
                autocapitalization: .never
            )
            .focused($focusedField, equals: .email)
            .submitLabel(.next)
            .onSubmit { focusedField = .password }
            
            // Password field
            AuthSecureField(
                icon: "lock.fill",
                placeholder: "auth.password_min".localized,
                text: $password,
                showPassword: $showPassword
            )
            .focused($focusedField, equals: .password)
            .submitLabel(.next)
            .onSubmit { focusedField = .confirmPassword }
            
            // Confirm password field
            AuthSecureField(
                icon: "lock.fill",
                placeholder: "auth.confirm_password".localized,
                text: $confirmPassword,
                showPassword: $showPassword
            )
            .focused($focusedField, equals: .confirmPassword)
            .submitLabel(.done)
            .onSubmit {
                focusedField = nil
                if isFormValid { Task { await signUp() } }
            }
            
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
                .padding(.top, -8)
            }
            
            // Error message
            if showError {
                Text(errorMessage)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Purple.error)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
            
            // Success message
            if showSuccess {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(LayRunaTheme.Typography.title(28))
                        .foregroundColor(LayRunaTheme.Purple.success)
                    Text("auth.account_created".localized)
                        .font(LayRunaTheme.Typography.body(14))
                        .foregroundColor(LayRunaTheme.Purple.success)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 8)
                .transition(.opacity)
            }
            
            // Sign up button
            Button {
                focusedField = nil  // Dismiss keyboard
                Task { await signUp() }
            } label: {
                HStack {
                    if authService.isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .black))
                    } else {
                        Text("auth.create_account".localized)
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
            .disabled(authService.isLoading || !isFormValid || showSuccess)
            .opacity(!isFormValid ? 0.6 : 1)
            
            // Divider
            HStack {
                Rectangle()
                    .fill(LayRunaTheme.Gold.textMuted.opacity(0.4))
                    .frame(height: 1)
                Text("auth.or".localized)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
                Rectangle()
                    .fill(LayRunaTheme.Gold.textMuted.opacity(0.4))
                    .frame(height: 1)
            }
            .padding(.vertical, 8)
            
            // Apple Sign In
            AppleSignInButton()
            
            // Switch to login
            HStack(spacing: 4) {
                Text("auth.already_have_account".localized)
                    .foregroundColor(LayRunaTheme.Gold.textSecondary)
                Button {
                    focusedField = nil
                    onSwitchToLogin()
                } label: {
                    Text("auth.sign_in".localized)
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Gold.primary)
                }
            }
            .font(LayRunaTheme.Typography.body(15))
            .padding(.top, 8)
        }
        .padding(.horizontal, 28)
    }
    
    private func signUp() async {
        showError = false
        showSuccess = false
        
        do {
            try await authService.signUp(email: email, password: password, displayName: displayName)
            // If we get here without error, signup was successful but may need email verification
        } catch let error as LayRunaAuthError {
            // Check if it's the "please check email" message (not really an error)
            if error.localizedDescription.contains("check your email") {
                showSuccess = true
                // Auto-switch to login after 3 seconds
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    onSignupSuccess()
                }
            } else {
                errorMessage = error.localizedDescription
                showError = true
            }
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

// MARK: - Forgot Password Sheet

struct ForgotPasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var authService = LayRunaAuthService.shared
    
    @State private var email = ""
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showSuccess = false
    
    // ADDED: Focus state
    @FocusState private var isEmailFocused: Bool
    
    var body: some View {
        NavigationView {
            ZStack {
                // Background
                LayRunaTheme.Gold.backgroundDeep.ignoresSafeArea()
                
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
                    
                    Text("auth.reset_password".localized)
                        .font(LayRunaTheme.Typography.title(24))
                    .fontWeight(.bold)
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    
                    Text("auth.reset_instructions".localized)
                        .font(LayRunaTheme.Typography.body(15))
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    
                    // Email field
                    AuthTextField(
                        icon: "envelope.fill",
                        placeholder: "auth.email".localized,
                        text: $email,
                        keyboardType: .emailAddress,
                        autocapitalization: .never
                    )
                    .focused($isEmailFocused)
                    .submitLabel(.go)
                    .onSubmit {
                        isEmailFocused = false
                        Task { await sendReset() }
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 20)
                    
                    // Error/Success messages
                    if showError {
                        Text(errorMessage)
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Purple.error)
                            .transition(.opacity)
                    }
                    
                    if showSuccess {
                        Text("auth.reset_sent".localized)
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Purple.success)
                            .transition(.opacity)
                    }
                    
                    // Send button
                    Button {
                        isEmailFocused = false  // Dismiss keyboard
                        Task { await sendReset() }
                    } label: {
                        HStack {
                            if authService.isLoading {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .black))
                            } else {
                                Text("auth.send_reset_link".localized)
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
                    .disabled(authService.isLoading || email.isEmpty)
                    .opacity(email.isEmpty ? 0.6 : 1)
                    .padding(.horizontal, 28)
                    
                    Spacer()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("auth.cancel".localized) { dismiss() }
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                }
            }
            .onTapGesture {
                isEmailFocused = false
            }
        }
    }
    
    private func sendReset() async {
        showError = false
        showSuccess = false
        
        do {
            try await authService.sendPasswordReset(email: email)
            showSuccess = true
            
            // Dismiss after showing success
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                dismiss()
            }
        } catch let error as LayRunaAuthError {
            errorMessage = error.localizedDescription
            showError = true
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

// MARK: - Apple Sign In Button

struct AppleSignInButton: View {
    @ObservedObject private var authService = LayRunaAuthService.shared
    @State private var showError = false
    @State private var errorMessage = ""
    
    var body: some View {
        VStack(spacing: 8) {
            SignInWithAppleButton(.signIn) { request in
                let nonce = authService.generateNonce()
                request.requestedScopes = [.fullName, .email]
                request.nonce = nonce
            } onCompletion: { result in
                Task {
                    await handleResult(result)
                }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 54)
            .cornerRadius(14)
            
            if showError {
                Text(errorMessage)
                    .font(LayRunaTheme.Typography.body(14))
                    .foregroundColor(LayRunaTheme.Purple.error)
            }
        }
    }
    
    private func handleResult(_ result: Result<ASAuthorization, Error>) async {
        showError = false
        
        switch result {
        case .success(let authorization):
            if let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential {
                do {
                    try await authService.handleAppleSignIn(credential: appleIDCredential)
                } catch let error as LayRunaAuthError {
                    errorMessage = error.localizedDescription
                    showError = true
                } catch {
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        case .failure(let error):
            // User cancelled is not an error we need to show
            if (error as NSError).code != ASAuthorizationError.canceled.rawValue {
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}

// MARK: - Reusable Components

struct AuthTextField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var keyboardType: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .sentences
    
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.headline(18))
                .foregroundColor(LayRunaTheme.Gold.textMuted)
                .frame(width: 24)
            
            TextField(placeholder, text: $text)
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Gold.textPrimary)
                .keyboardType(keyboardType)
                .textInputAutocapitalization(autocapitalization)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 18)
        .frame(height: 56)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(LayRunaTheme.Gold.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(LayRunaTheme.Gold.textMuted.opacity(0.25), lineWidth: 1)
                )
        )
    }
}

struct AuthSecureField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    @Binding var showPassword: Bool
    
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(LayRunaTheme.Typography.headline(18))
                .foregroundColor(LayRunaTheme.Gold.textMuted)
                .frame(width: 24)
            
            Group {
                if showPassword {
                    TextField(placeholder, text: $text)
                } else {
                    SecureField(placeholder, text: $text)
                }
            }
            .font(LayRunaTheme.Typography.body(16))
            .foregroundColor(LayRunaTheme.Gold.textPrimary)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            
            Button {
                showPassword.toggle()
            } label: {
                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                    .font(LayRunaTheme.Typography.body(16))
                    .foregroundColor(LayRunaTheme.Gold.textMuted)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 56)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(LayRunaTheme.Gold.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(LayRunaTheme.Gold.textMuted.opacity(0.25), lineWidth: 1)
                )
        )
    }
}

// MARK: - Keyboard Helper

extension View {
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

// MARK: - Preview

#Preview {
    LayRunaAuthFlow()
}
