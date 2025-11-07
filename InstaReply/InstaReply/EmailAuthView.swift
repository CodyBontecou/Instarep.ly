//
//  EmailAuthView.swift
//  Instarep.ly
//
//  Email/Password authentication view
//

import SwiftUI

struct EmailAuthView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var isAuthenticated: Bool

    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isSignUp = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var showResetPassword = false
    @State private var resetEmail = ""
    @State private var resetMessage: String?
    @FocusState private var focusedField: Field?

    private let authService = AuthService.shared

    enum Field {
        case email, password, confirmPassword
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // Logo/Icon
                    Image(systemName: "envelope.circle.fill")
                        .font(.system(size: 60))
                        .foregroundColor(.blue)
                        .padding(.top, 40)

                    Text(isSignUp ? "Create Account" : "Sign In")
                        .font(.title)
                        .fontWeight(.bold)

                    VStack(spacing: 16) {
                        // Email field
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Email")
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            TextField("your@email.com", text: $email)
                                .textContentType(.emailAddress)
                                .autocapitalization(.none)
                                .keyboardType(.emailAddress)
                                .padding()
                                .background(Color(.systemGray6))
                                .cornerRadius(8)
                                .focused($focusedField, equals: .email)
                                .submitLabel(.next)
                                .onSubmit {
                                    focusedField = .password
                                }
                        }

                        // Password field
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Password")
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            SecureField("Password", text: $password)
                                .textContentType(isSignUp ? .newPassword : .password)
                                .padding()
                                .background(Color(.systemGray6))
                                .cornerRadius(8)
                                .focused($focusedField, equals: .password)
                                .submitLabel(isSignUp ? .next : .done)
                                .onSubmit {
                                    if isSignUp {
                                        focusedField = .confirmPassword
                                    } else {
                                        focusedField = nil
                                        if isFormValid {
                                            handleAuth()
                                        }
                                    }
                                }

                            if isSignUp && !password.isEmpty && focusedField != .password {
                                let isValid = password.count >= 6
                                HStack(spacing: 4) {
                                    Image(systemName: isValid ? "checkmark.circle.fill" : "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundColor(isValid ? .green : .red)
                                    Text("At least 6 characters")
                                        .font(.caption)
                                        .foregroundColor(isValid ? .green : .secondary)
                                }
                            }
                        }

                        // Confirm password (only for sign up)
                        if isSignUp {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Confirm Password")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)

                                SecureField("Confirm Password", text: $confirmPassword)
                                    .textContentType(.newPassword)
                                    .padding()
                                    .background(Color(.systemGray6))
                                    .cornerRadius(8)
                                    .focused($focusedField, equals: .confirmPassword)
                                    .submitLabel(.done)
                                    .onSubmit {
                                        focusedField = nil
                                        if isFormValid {
                                            handleAuth()
                                        }
                                    }

                                if !confirmPassword.isEmpty && focusedField != .confirmPassword {
                                    let passwordsMatch = password == confirmPassword
                                    HStack(spacing: 4) {
                                        Image(systemName: passwordsMatch ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundColor(passwordsMatch ? .green : .red)
                                        Text(passwordsMatch ? "Passwords match" : "Passwords don't match")
                                            .font(.caption)
                                            .foregroundColor(passwordsMatch ? .green : .red)
                                    }
                                }
                            }
                        }

                        // Error message
                        if let error = errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }

                        // Success message
                        if let success = successMessage {
                            Text(success)
                                .font(.caption)
                                .foregroundColor(.green)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }

                        // Main action button
                        Button(action: handleAuth) {
                            HStack {
                                if isLoading {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                } else {
                                    Text(isSignUp ? "Create Account" : "Sign In")
                                        .fontWeight(.semibold)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(isFormValid ? Color.blue : Color.gray)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                        .disabled(!isFormValid || isLoading)

                        // Forgot password (only for sign in)
                        if !isSignUp {
                            Button(action: { showResetPassword = true }) {
                                Text("Forgot Password?")
                                    .font(.caption)
                                    .foregroundColor(.blue)
                            }
                        }

                        Divider()
                            .padding(.vertical, 8)

                        // Toggle between sign in and sign up
                        Button(action: toggleMode) {
                            HStack(spacing: 4) {
                                Text(isSignUp ? "Already have an account?" : "Don't have an account?")
                                    .foregroundColor(.secondary)
                                Text(isSignUp ? "Sign In" : "Sign Up")
                                    .fontWeight(.semibold)
                                    .foregroundColor(.blue)
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.horizontal, 32)

                    if isSignUp {
                        Text("By continuing, you agree to our [Privacy Policy](https://isolated.tech/instareply/privacy) and [Terms of Service](https://isolated.tech/instareply/terms)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .tint(.brandPrimary)
                            .padding(.horizontal, 32)
                    }

                    Spacer()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showResetPassword) {
                ResetPasswordView(isPresented: $showResetPassword)
            }
        }
    }

    private var isFormValid: Bool {
        let emailValid = !email.isEmpty && email.contains("@")
        let passwordValid = password.count >= 6

        if isSignUp {
            return emailValid && passwordValid && password == confirmPassword
        } else {
            return emailValid && passwordValid
        }
    }

    private func toggleMode() {
        isSignUp.toggle()
        errorMessage = nil
        successMessage = nil
        confirmPassword = ""
        focusedField = nil
    }

    private func handleAuth() {
        errorMessage = nil
        successMessage = nil
        isLoading = true

        Task {
            do {
                if isSignUp {
                    _ = try await authService.signUpWithEmail(email: email, password: password)
                } else {
                    _ = try await authService.signInWithEmail(email: email, password: password)
                }

                await MainActor.run {
                    isLoading = false
                    isAuthenticated = true
                    dismiss()
                }
            } catch let error as InstaReplyError {
                await MainActor.run {
                    isLoading = false

                    // Show email verification as success message, not error
                    if case .emailVerificationRequired(let message) = error {
                        successMessage = message
                    } else {
                        errorMessage = error.localizedDescription
                    }
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Reset Password View

struct ResetPasswordView: View {
    @Binding var isPresented: Bool
    @State private var email = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @FocusState private var isEmailFocused: Bool

    private let authService = AuthService.shared

    var body: some View {
        NavigationView {
            VStack(spacing: 24) {
                Image(systemName: "lock.rotation")
                    .font(.system(size: 60))
                    .foregroundColor(.blue)
                    .padding(.top, 40)

                Text("Reset Password")
                    .font(.title)
                    .fontWeight(.bold)

                Text("Enter your email address and we'll send you a link to reset your password.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Email")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    TextField("your@email.com", text: $email)
                        .textContentType(.emailAddress)
                        .autocapitalization(.none)
                        .keyboardType(.emailAddress)
                        .padding()
                        .background(Color(.systemGray6))
                        .cornerRadius(8)
                        .focused($isEmailFocused)
                        .submitLabel(.send)
                        .onSubmit {
                            if isEmailValid {
                                handleReset()
                            }
                        }
                }
                .padding(.horizontal, 32)

                if let error = errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                if let success = successMessage {
                    Text(success)
                        .font(.caption)
                        .foregroundColor(.green)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                Button(action: handleReset) {
                    HStack {
                        if isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else {
                            Text("Send Reset Link")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(isEmailValid ? Color.blue : Color.gray)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                }
                .disabled(!isEmailValid || isLoading)
                .padding(.horizontal, 32)

                Spacer()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        isPresented = false
                    }
                }
            }
        }
    }

    private var isEmailValid: Bool {
        !email.isEmpty && email.contains("@")
    }

    private func handleReset() {
        errorMessage = nil
        successMessage = nil
        isLoading = true

        Task {
            do {
                try await authService.resetPassword(email: email)

                await MainActor.run {
                    isLoading = false
                    successMessage = "Password reset email sent! Check your inbox."

                    // Dismiss after showing success message
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        isPresented = false
                    }
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
