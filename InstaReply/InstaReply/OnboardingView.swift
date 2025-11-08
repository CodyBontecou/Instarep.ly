//
//  OnboardingView.swift
//  Instarep.ly
//
//  Onboarding flow for first-time users
//

import SwiftUI

struct OnboardingView: View {
    @Binding var hasCompletedOnboarding: Bool
    @AppStorage("onboardingCurrentPage") private var currentPage = 0
    @State private var hasDataProcessingConsent = false

    private let storage = AppGroupStorage.shared

    var body: some View {
        TabView(selection: $currentPage) {
            // Page 1: Welcome
            WelcomePage()
                .tag(0)

            // Page 2: Setup Instructions
            SetupPage()
                .tag(1)

            // Page 3: Full Access Explanation
            FullAccessPage()
                .tag(2)

            // Page 4: Data Processing Consent
            DataProcessingConsentView(hasConsented: $hasDataProcessingConsent)
                .tag(3)

            // Page 5: Get Started
            GetStartedPage(
                hasCompletedOnboarding: $hasCompletedOnboarding,
                hasDataProcessingConsent: $hasDataProcessingConsent
            )
                .tag(4)
        }
        .tabViewStyle(.page)
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .background(Color.brandBackground)
        .onChange(of: hasCompletedOnboarding) { isCompleted in
            if isCompleted {
                // Save consent preference when onboarding completes
                storage.saveDataProcessingConsent(hasDataProcessingConsent)
                // Reset the page tracker when onboarding is complete
                currentPage = 0
            }
        }
    }
}

// MARK: - Welcome Page
struct WelcomePage: View {
    var body: some View {
        VStack(spacing: 40) {
            Spacer()

            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)

            VStack(spacing: 16) {
                Text("Welcome to InstaReply")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                Text("Generate AI-powered replies to your social media comments in seconds.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Spacer()
        }
        .padding()
    }
}

// MARK: - Setup Page
struct SetupPage: View {
    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            Image(systemName: "gearshape.fill")
                .font(.system(size: 70))
                .foregroundStyle(Color.brandMedium)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 20) {
                Text("Quick Setup")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                VStack(alignment: .leading, spacing: 20) {
                    SetupStep(
                        number: "1",
                        text: "Open **Settings** → **Keyboard** → **Keyboards**"
                    )

                    SetupStep(
                        number: "2",
                        text: "Tap **Add New Keyboard** → Select **InstaReply**"
                    )

                    SetupStep(
                        number: "3",
                        text: "Enable **Allow Full Access** for AI features"
                    )
                }
                .padding(.horizontal, 24)
            }

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                HStack {
                    Image(systemName: "gear")
                    Text("Open Settings")
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.brandPrimary)
                .cornerRadius(12)
            }
            .padding(.horizontal, 32)
            .padding(.top, 20)

            Spacer()
        }
        .padding()
    }
}

// MARK: - Setup Step Component
struct SetupStep: View {
    let number: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(number)
                .font(.title2)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color.brandPrimary)
                .clipShape(Circle())

            Text(.init(text))
                .font(.body)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Full Access Page
struct FullAccessPage: View {
    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            Image(systemName: "lock.open.fill")
                .font(.system(size: 70))
                .foregroundStyle(Color.brandMedium)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 20) {
                Text("Enable Full Access")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text("InstaReply needs Full Access to:")
                    .font(.body)
                    .foregroundColor(.secondary)

                VStack(alignment: .leading, spacing: 16) {
                    OnboardingFeatureRow(icon: "sparkles", text: "Generate AI-powered replies")
                    OnboardingFeatureRow(icon: "doc.on.clipboard", text: "Paste comments to reply to")
                    OnboardingFeatureRow(icon: "chart.bar", text: "Show your usage statistics")
                }
                .padding(.horizontal, 24)
            }

            VStack(spacing: 8) {
                Text("Your Privacy Matters")
                    .font(.caption)
                    .fontWeight(.semibold)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption2)
                            .foregroundColor(.brandMedium)
                        Text("We never store your keystrokes")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption2)
                            .foregroundColor(.brandMedium)
                        Text("Comments are only sent to OpenAI for reply generation")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption2)
                            .foregroundColor(.brandMedium)
                        Text("Your data is never shared or sold")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 24)
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(8)
            .padding(.horizontal, 32)

            Spacer()
        }
        .padding()
    }
}

// MARK: - Onboarding Feature Row Component
struct OnboardingFeatureRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.brandPrimary)
                .frame(width: 32, height: 32)
                .background(Color.brandPrimary.opacity(0.1))
                .clipShape(Circle())

            Text(text)
                .font(.body)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Data Processing Consent Page
struct DataProcessingConsentView: View {
    @Binding var hasConsented: Bool

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            Image(systemName: "shield.checkmark.fill")
                .font(.system(size: 70))
                .foregroundStyle(Color.brandMedium)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 20) {
                Text("How We Process Your Data")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: 16) {
                    InfoRow(
                        icon: "doc.text",
                        title: "Comments",
                        description: "Comments you paste are sent to OpenAI's API to generate replies"
                    )

                    InfoRow(
                        icon: "lock.shield",
                        title: "Privacy",
                        description: "We don't store your comments. They're processed in real-time and discarded"
                    )

                    InfoRow(
                        icon: "keyboard",
                        title: "No Keylogging",
                        description: "We only process text you explicitly paste. No keystroke tracking"
                    )
                }
                .padding(.horizontal, 24)
            }

            Divider()
                .padding(.horizontal, 32)

            VStack(spacing: 12) {
                Toggle(isOn: $hasConsented) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("I understand and consent")
                            .font(.subheadline)
                            .fontWeight(.semibold)

                        Text("By enabling this, you agree to have your pasted comments processed by OpenAI's API. [Learn more](https://openai.com/privacy)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .tint(.blue)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .brandPrimary))
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(8)
            .padding(.horizontal, 32)

            Spacer()
        }
        .padding()
    }
}

// MARK: - Info Row Component
struct InfoRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.brandPrimary)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)

                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Get Started Page
struct GetStartedPage: View {
    @Binding var hasCompletedOnboarding: Bool
    @Binding var hasDataProcessingConsent: Bool

    var body: some View {
        VStack(spacing: 40) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(Color.brandMedium)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 16) {
                Text("You're All Set!")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text("Start using InstaReply in any app by switching to the InstaReply keyboard.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            VStack(spacing: 8) {
                Text("Your Privacy Matters")
                    .font(.caption)
                    .fontWeight(.semibold)

                Text("We only process comments to generate replies. Read our [Privacy Policy](https://isolated.tech/instareply/privacy) to learn more.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .tint(.blue)
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(8)
            .padding(.horizontal, 32)

            Button {
                hasCompletedOnboarding = true
            } label: {
                Text("Get Started")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(hasDataProcessingConsent ? Color.brandPrimary : Color.gray)
                    .cornerRadius(12)
            }
            .disabled(!hasDataProcessingConsent)
            .padding(.horizontal, 32)

            if !hasDataProcessingConsent {
                Text("Please grant consent on the previous page to continue")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Spacer()
        }
        .padding()
    }
}

#Preview {
    OnboardingView(hasCompletedOnboarding: .constant(false))
}
