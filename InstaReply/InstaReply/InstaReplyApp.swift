//
//  InstaReplyApp.swift
//  Instarep.ly
//
//  Main app entry point
//

import SwiftUI

@main
struct InstaReplyApp: App {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var showSuccessToast = false
    @State private var toastMessage = ""
    @State private var toastIsError = false
    @State private var showPaywallFromDeepLink = false
    @State private var showSettingsFromDeepLink = false
    @State private var showCreateProfileFromDeepLink = false
    @State private var showProfilesFromDeepLink = false
    @StateObject private var localizationManager = LocalizationManager.shared

    init() {
        // StoreKit/credits only apply to backend mode. Local Apple Intelligence mode has no credit gate.
        if FeatureFlags.useBackendServices {
            Task {
                await StoreKitService.shared.configure()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if hasCompletedOnboarding {
                    ContentView(
                        showPaywallFromDeepLink: $showPaywallFromDeepLink,
                        showSettingsFromDeepLink: $showSettingsFromDeepLink,
                        showCreateProfileFromDeepLink: $showCreateProfileFromDeepLink,
                        showProfilesFromDeepLink: $showProfilesFromDeepLink
                    )
                } else {
                    OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding)
                }
            }
            .environmentObject(localizationManager)
            .id(localizationManager.refreshID) // Force re-render when language changes
            .onOpenURL { url in
                handleDeepLink(url: url)
            }
            .overlay(alignment: .top) {
                if showSuccessToast {
                    HStack(spacing: 12) {
                        Image(systemName: toastIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .foregroundColor(.white)
                        Text(toastMessage)
                            .foregroundColor(.white)
                            .fontWeight(.medium)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(toastIsError ? Color.red : Color.green)
                    .cornerRadius(10)
                    .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
                    .padding(.top, 50)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
                }
            }
        }
    }

    // MARK: - Deep Link Handler

    private func handleDeepLink(url: URL) {
        print("📱 Deep link received: \(url.absoluteString)")

        // Parse the URL
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            print("❌ Failed to parse deep link URL")
            return
        }

        // Handle different deep link paths
        switch components.host {
        case "email-confirmation":
            handleEmailConfirmation(components: components)
        case "reset-password":
            handlePasswordReset(components: components)
        case "premium":
            handlePremiumDeepLink()
        case "settings":
            handleSettingsDeepLink(components: components)
        default:
            print("⚠️ Unknown deep link host: \(components.host ?? "none")")
        }
    }

    private func handleEmailConfirmation(components: URLComponents) {
        print("✅ Email confirmation deep link detected")
        print("📍 Full URL: \(components.url?.absoluteString ?? "unknown")")

        // Extract parameters from URL fragment (Supabase uses # instead of ?)
        guard let fragment = components.fragment else {
            print("❌ No fragment in email confirmation URL")
            print("   Query items: \(components.queryItems?.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&") ?? "none")")
            return
        }

        print("📦 Fragment: \(fragment)")

        // Parse fragment parameters manually
        let parameters = parseFragmentParameters(fragment)
        print("🔍 Parsed parameters: \(parameters.keys.joined(separator: ", "))")

        // Check for errors first
        if let error = parameters["error"], let errorDescription = parameters["error_description"] {
            let decodedDescription = errorDescription.replacingOccurrences(of: "+", with: " ")
            print("❌ Email confirmation error: \(error) - \(decodedDescription)")

            // Handle specific error cases
            if error == "access_denied" && parameters["error_code"] == "otp_expired" {
                showToast(message: "Verification link expired. Please sign up again.", isError: true, duration: 5.0)
            } else {
                showToast(message: decodedDescription, isError: true, duration: 5.0)
            }
            return
        }

        // Supabase sends: access_token, refresh_token, expires_in, token_type, type
        if let accessToken = parameters["access_token"], !accessToken.isEmpty {
            print("🔑 Access token received from email confirmation (length: \(accessToken.count))")

            // IMPORTANT: This token is from Supabase email verification and should not be
            // treated as an authenticated app session token. Route users back to sign-in.
            AuthService.shared.signOut()
            hasCompletedOnboarding = true
            showToast(message: "Email confirmed. Please sign in to continue.")
            print("✅ Email confirmed. Redirecting user to sign-in.")
        } else {
            print("❌ No access token in email confirmation URL")
            print("   Available parameters: \(parameters.keys.joined(separator: ", "))")
            showToast(message: "Invalid verification link. Please try again.", isError: true)
        }
    }

    // MARK: - Helper Methods

    private func parseFragmentParameters(_ fragment: String) -> [String: String] {
        var parameters: [String: String] = [:]

        let pairs = fragment.split(separator: "&")
        for pair in pairs {
            let keyValue = pair.split(separator: "=", maxSplits: 1)
            if keyValue.count == 2 {
                let key = String(keyValue[0])
                let value = String(keyValue[1])
                parameters[key] = value
            }
        }

        return parameters
    }

    private func showToast(message: String, isError: Bool = false, duration: Double = 3.0) {
        toastMessage = message
        toastIsError = isError
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            showSuccessToast = true
        }

        // Auto-hide after specified duration
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                showSuccessToast = false
            }
        }
    }

    private func handlePasswordReset(components: URLComponents) {
        print("🔑 Password reset deep link detected")

        // Extract the access_token from URL query parameters
        guard let queryItems = components.queryItems,
              let _ = queryItems.first(where: { $0.name == "access_token" })?.value else {
            print("❌ No access token in password reset URL")
            return
        }

        print("🔑 Access token received for password reset")

        // TODO: Navigate to a password reset view where user can enter new password
        // The access token will be used to authorize the password update
        print("📝 User should be shown a new password entry screen")
    }

    private func handlePremiumDeepLink() {
        guard FeatureFlags.useBackendServices else {
            print("👑 Premium deep link ignored in local Apple Intelligence mode")
            return
        }

        print("👑 Premium deep link detected - opening paywall")
        showPaywallFromDeepLink = true
    }

    private func handleSettingsDeepLink(components: URLComponents) {
        print("⚙️ Settings deep link detected - opening settings")

        // Check if there's a path to navigate to specific settings
        let path = components.path
        if path == "/profiles/new" {
            print("📝 Navigate to create profile")
            showCreateProfileFromDeepLink = true
        } else if path == "/profiles" {
            print("📝 Navigate to profiles")
            showProfilesFromDeepLink = true
        } else {
            showSettingsFromDeepLink = true
        }
    }
}
