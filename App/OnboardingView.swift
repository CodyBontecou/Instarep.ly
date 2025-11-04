//
//  OnboardingView.swift
//  Instarep.ly
//
//  Onboarding flow for first-time users
//

import SwiftUI

struct OnboardingView: View {
    @Binding var hasCompletedOnboarding: Bool
    @State private var currentPage = 0

    var body: some View {
        TabView(selection: $currentPage) {
            // Page 1: Welcome
            OnboardingPage(
                systemImage: "hand.wave.fill",
                title: "Welcome to Instarep.ly",
                description: "Generate AI-powered replies to your social media comments in seconds.",
                color: .blue
            )
            .tag(0)

            // Page 2: How it works
            OnboardingPage(
                systemImage: "keyboard.fill",
                title: "Custom Keyboard",
                description: "Use our keyboard in any app to generate contextual replies powered by ChatGPT.",
                color: .purple
            )
            .tag(1)

            // Page 3: Setup Instructions
            SetupInstructionsPage()
                .tag(2)

            // Page 4: Get Started
            GetStartedPage(hasCompletedOnboarding: $hasCompletedOnboarding)
                .tag(3)
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
    }
}

struct OnboardingPage: View {
    let systemImage: String
    let title: String
    let description: String
    let color: Color

    var body: some View {
        VStack(spacing: 30) {
            Spacer()

            Image(systemName: systemImage)
                .font(.system(size: 100))
                .foregroundColor(color)

            VStack(spacing: 16) {
                Text(title)
                    .font(.title)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                Text(description)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Spacer()
        }
        .padding()
    }
}

struct SetupInstructionsPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 12) {
                    Image(systemName: "list.number")
                        .font(.system(size: 60))
                        .foregroundColor(.orange)

                    Text("Setup Instructions")
                        .font(.title)
                        .fontWeight(.bold)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)

                VStack(alignment: .leading, spacing: 20) {
                    InstructionStep(
                        number: 1,
                        title: "Enable the Keyboard",
                        description: "Go to Settings → General → Keyboard → Keyboards → Add New Keyboard → InstaReply"
                    )

                    InstructionStep(
                        number: 2,
                        title: "Allow Full Access",
                        description: "Required for network requests to ChatGPT. Your data is never stored or logged."
                    )

                    InstructionStep(
                        number: 3,
                        title: "Start Using",
                        description: "Switch to the InstaReply keyboard in any app and generate replies!"
                    )
                }

                Button(action: {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }) {
                    Label("Open Settings", systemImage: "gear")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .padding(.top, 20)

                Spacer()
            }
            .padding()
        }
    }
}

struct InstructionStep: View {
    let number: Int
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.blue)
                    .frame(width: 32, height: 32)
                Text("\(number)")
                    .font(.headline)
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
    }
}

struct GetStartedPage: View {
    @Binding var hasCompletedOnboarding: Bool

    var body: some View {
        VStack(spacing: 30) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 100))
                .foregroundColor(.green)

            VStack(spacing: 16) {
                Text("You're All Set!")
                    .font(.title)
                    .fontWeight(.bold)

                Text("Start generating AI-powered replies to your social media comments.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Button(action: {
                hasCompletedOnboarding = true
            }) {
                Text("Get Started")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            .padding(.horizontal, 32)

            Spacer()
        }
        .padding()
    }
}

#Preview {
    OnboardingView(hasCompletedOnboarding: .constant(false))
}
