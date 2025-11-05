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

    init() {
        // Configure StoreKit service on app launch
        Task {
            await StoreKitService.shared.configure()
        }
    }

    var body: some Scene {
        WindowGroup {
            if hasCompletedOnboarding {
                ContentView()
            } else {
                OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding)
            }
        }
        .onOpenURL { url in
            handleDeepLink(url: url)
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
        default:
            print("⚠️ Unknown deep link host: \(components.host ?? "none")")
        }
    }

    private func handleEmailConfirmation(components: URLComponents) {
        print("✅ Email confirmation deep link detected")

        // Extract the access_token and refresh_token from URL query parameters
        guard let queryItems = components.queryItems else {
            print("❌ No query items in email confirmation URL")
            return
        }

        // Supabase sends: access_token, refresh_token, expires_in, token_type, type
        if let accessToken = queryItems.first(where: { $0.name == "access_token" })?.value {
            print("🔑 Access token received from email confirmation")

            // Save the token
            AppGroupStorage.shared.saveAuthToken(accessToken)

            // Mark onboarding as complete if needed
            hasCompletedOnboarding = true

            // Show success message (you can customize this)
            print("✅ Email confirmed successfully!")
        } else {
            print("❌ No access token in email confirmation URL")
        }
    }

    private func handlePasswordReset(components: URLComponents) {
        print("🔑 Password reset deep link detected")

        // Extract the access_token from URL query parameters
        guard let queryItems = components.queryItems,
              let accessToken = queryItems.first(where: { $0.name == "access_token" })?.value else {
            print("❌ No access token in password reset URL")
            return
        }

        print("🔑 Access token received for password reset")

        // TODO: Navigate to a password reset view where user can enter new password
        // For now, just log it
        print("📝 User should be shown a new password entry screen")
    }
}
