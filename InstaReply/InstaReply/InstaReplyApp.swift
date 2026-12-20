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
    @State private var showSettingsFromDeepLink = false
    @State private var showCreateProfileFromDeepLink = false
    @State private var showProfilesFromDeepLink = false
    @State private var showPaywallFromDeepLink = false
    @StateObject private var localizationManager = LocalizationManager.shared
    @StateObject private var purchaseManager = PurchaseManager.shared

    init() {
        #if DEBUG
        // e2e tests: -resetOnboardingProgress without a -hasCompletedOnboarding override starts from the
        // first onboarding page every run, and lets finishing onboarding persist (a launch-argument
        // override would mask the stored value).
        if CommandLine.arguments.contains("-resetOnboardingProgress"),
           !CommandLine.arguments.contains("-hasCompletedOnboarding") {
            UserDefaults.standard.set(false, forKey: "hasCompletedOnboarding")
        }
        #endif
    }

    private static var showsKeyboardChromePreview: Bool {
        #if DEBUG
        return CommandLine.arguments.contains("-keyboardChromePreview")
        #else
        return false
        #endif
    }

    init() {
        #if DEBUG
        // DEBUG-only: lets e2e tests start onboarding from the first page on every run.
        if CommandLine.arguments.contains("-resetOnboarding") {
            UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding")
            UserDefaults.standard.removeObject(forKey: "onboardingCurrentPage")
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if Self.showsKeyboardChromePreview {
                    #if DEBUG
                    KeyboardChromePreview()
                    #endif
                } else if hasCompletedOnboarding {
                    ContentView(
                        showSettingsFromDeepLink: $showSettingsFromDeepLink,
                        showCreateProfileFromDeepLink: $showCreateProfileFromDeepLink,
                        showProfilesFromDeepLink: $showProfilesFromDeepLink,
                        showPaywallFromDeepLink: $showPaywallFromDeepLink
                    )
                } else {
                    OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding)
                }
            }
            .environmentObject(localizationManager)
            .environmentObject(purchaseManager)
            .id(localizationManager.refreshID)
            .task {
                await purchaseManager.configure()
            }
            .onOpenURL { url in
                handleDeepLink(url: url)
            }
        }
    }

    // MARK: - Deep Link Handler

    private func handleDeepLink(url: URL) {
        print("📱 Deep link received: \(url.absoluteString)")

        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            print("❌ Failed to parse deep link URL")
            return
        }

        switch components.host {
        case "settings":
            handleSettingsDeepLink(components: components)
        case "unlock":
            showPaywallFromDeepLink = true
        default:
            print("⚠️ Unknown deep link host: \(components.host ?? "none")")
        }
    }

    private func handleSettingsDeepLink(components: URLComponents) {
        print("⚙️ Settings deep link detected - opening settings")

        let path = components.path
        if path == "/profiles/new" {
            print("📝 Navigate to create profile")
            showCreateProfileFromDeepLink = true
        } else if path == "/profiles" {
            print("📝 Navigate to profiles")
            showProfilesFromDeepLink = true
        } else if path == "/unlock" {
            showPaywallFromDeepLink = true
        } else {
            showSettingsFromDeepLink = true
        }
    }
}
