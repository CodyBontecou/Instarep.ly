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

    var body: some Scene {
        WindowGroup {
            if hasCompletedOnboarding {
                ContentView()
            } else {
                OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding)
            }
        }
    }
}
