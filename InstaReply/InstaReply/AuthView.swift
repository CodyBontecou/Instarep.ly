//
//  AuthView.swift
//  Instarep.ly
//
//  Authentication view with Sign in with Apple
//

import SwiftUI
import AuthenticationServices

struct AuthView: View {
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showEmailAuth = false
    @Binding var isAuthenticated: Bool

    private let authService = AuthService.shared

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            // App Icon/Logo
            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)

            VStack(spacing: 8) {
                Text("Welcome to Instarep.ly")
                    .font(.title)
                    .fontWeight(.bold)

                Text("AI-Powered Reply Keyboard")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            VStack(spacing: 12) {
                Text("Get 30 free AI-generated replies every month")
                    .font(.caption)
                    .foregroundColor(.secondary)

                HStack(spacing: 16) {
                    FeatureBadge(icon: "sparkles", text: "Smart Replies")
                    FeatureBadge(icon: "timer", text: "Save Time")
                    FeatureBadge(icon: "lock.shield", text: "Secure")
                }
            }
            .padding(.vertical)

            Spacer()

            VStack(spacing: 12) {
                // Sign in with Apple Button
                SignInWithAppleButton(
                    onRequest: { _ in },
                    onCompletion: handleSignInCompletion
                )
                .signInWithAppleButtonStyle(.black)
                .frame(height: 50)
                .cornerRadius(8)
                .padding(.horizontal, 32)
                .disabled(isLoading)
                .opacity(isLoading ? 0.6 : 1.0)

                // Google Sign-In Button
                Button(action: handleGoogleSignIn) {
                    HStack {
                        Image(systemName: "g.circle.fill")
                        Text("Continue with Google")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color.white)
                    .foregroundColor(.black)
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )
                }
                .padding(.horizontal, 32)
                .disabled(isLoading)
                .opacity(isLoading ? 0.6 : 1.0)

                // Email/Password Button
                Button(action: { showEmailAuth = true }) {
                    HStack {
                        Image(systemName: "envelope.fill")
                        Text("Continue with Email")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color.brandPrimary)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                }
                .padding(.horizontal, 32)
                .disabled(isLoading)
                .opacity(isLoading ? 0.6 : 1.0)
            }

            if isLoading {
                ProgressView()
                    .padding(.top, 8)
            }

            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            VStack(spacing: 4) {
                Text("Free Tier: 30 requests/month")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Text("By continuing, you agree to our [Privacy Policy](https://isolated.tech/instareply/privacy) and [Terms of Service](https://isolated.tech/instareply/terms)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .tint(.brandPrimary)
                    .padding(.horizontal, 32)
            }
            .padding(.bottom, 16)
        }
        .background(Color(.systemBackground))
        .sheet(isPresented: $showEmailAuth) {
            EmailAuthView(isAuthenticated: $isAuthenticated)
        }
    }

    private func handleSignInCompletion(_ result: Result<ASAuthorization, Error>) {
        isLoading = true
        errorMessage = nil

        switch result {
        case .success(let authorization):
            guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let identityTokenData = appleIDCredential.identityToken,
                  let identityToken = String(data: identityTokenData, encoding: .utf8) else {
                isLoading = false
                errorMessage = "Failed to get Sign in with Apple credential"
                return
            }

            // Authenticate with backend
            Task {
                do {
                    _ = try await authService.authenticateWithBackend(identityToken: identityToken)
                    await MainActor.run {
                        isLoading = false
                        isAuthenticated = true
                    }
                } catch {
                    await MainActor.run {
                        isLoading = false
                        errorMessage = error.localizedDescription
                    }
                }
            }

        case .failure(let error):
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }

    private func handleGoogleSignIn() {
        guard let viewController = getRootViewController() else {
            errorMessage = "Unable to present Google Sign-In"
            return
        }

        isLoading = true
        errorMessage = nil

        authService.signInWithGoogle(presentingViewController: viewController) { result in
            DispatchQueue.main.async {
                self.isLoading = false

                switch result {
                case .success:
                    self.isAuthenticated = true
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func getRootViewController() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootViewController = scene.windows.first?.rootViewController else {
            return nil
        }
        return rootViewController
    }
}

// Helper view for feature badges
struct FeatureBadge: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(.brandMedium)

            Text(text)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }
}
