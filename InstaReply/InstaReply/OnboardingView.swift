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
                Text("onboarding.welcome.title".localized)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                Text("onboarding.welcome.subtitle".localized)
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
                Text("onboarding.setup.title".localized)
                    .font(.largeTitle)
                    .fontWeight(.bold)

                VStack(alignment: .leading, spacing: 20) {
                    SetupStep(
                        number: "1",
                        text: "onboarding.setup.step1".localized
                    )

                    SetupStep(
                        number: "2",
                        text: "onboarding.setup.step2".localized
                    )

                    SetupStep(
                        number: "3",
                        text: "onboarding.setup.step3".localized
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
                    Text("onboarding.setup.open_settings".localized)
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
                Text("onboarding.full_access.title".localized)
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text("onboarding.full_access.subtitle".localized)
                    .font(.body)
                    .foregroundColor(.secondary)

                VStack(alignment: .leading, spacing: 16) {
                    OnboardingFeatureRow(icon: "sparkles", text: "onboarding.full_access.feature1".localized)
                    OnboardingFeatureRow(icon: "doc.on.clipboard", text: "onboarding.full_access.feature2".localized)
                    OnboardingFeatureRow(icon: "chart.bar", text: "onboarding.full_access.feature3".localized)
                }
                .padding(.horizontal, 24)
            }

            VStack(spacing: 8) {
                Text("onboarding.privacy.title".localized)
                    .font(.caption)
                    .fontWeight(.semibold)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption2)
                            .foregroundColor(.brandMedium)
                        Text("onboarding.privacy.point1".localized)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption2)
                            .foregroundColor(.brandMedium)
                        Text("onboarding.privacy.point2".localized)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption2)
                            .foregroundColor(.brandMedium)
                        Text("onboarding.privacy.point3".localized)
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
                Text("onboarding.data.title".localized)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: 16) {
                    InfoRow(
                        icon: "doc.text",
                        title: "onboarding.data.comments.title".localized,
                        description: "onboarding.data.comments.description".localized
                    )

                    InfoRow(
                        icon: "lock.shield",
                        title: "onboarding.data.privacy.title".localized,
                        description: "onboarding.data.privacy.description".localized
                    )

                    InfoRow(
                        icon: "keyboard",
                        title: "onboarding.data.keylogging.title".localized,
                        description: "onboarding.data.keylogging.description".localized
                    )
                }
                .padding(.horizontal, 24)
            }

            Divider()
                .padding(.horizontal, 32)

            VStack(spacing: 12) {
                Toggle(isOn: $hasConsented) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("onboarding.consent.title".localized)
                            .font(.subheadline)
                            .fontWeight(.semibold)

                        Text(.init("onboarding.consent.description".localized))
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
                Text("onboarding.final.title".localized)
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text("onboarding.final.subtitle".localized)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            VStack(spacing: 8) {
                Text("onboarding.privacy.title".localized)
                    .font(.caption)
                    .fontWeight(.semibold)

                Text(.init("onboarding.final.privacy_notice".localized))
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
                Text("onboarding.final.button".localized)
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
                Text("onboarding.final.consent_required".localized)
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
