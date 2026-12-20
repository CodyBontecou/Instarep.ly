//
//  OnboardingView.swift
//  Instarep.ly
//
//  Onboarding flow for first-time users
//

import SwiftUI

struct OnboardingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var hasCompletedOnboarding: Bool
    @AppStorage("onboardingCurrentPage") private var currentPage = 0
    @EnvironmentObject private var purchaseManager: PurchaseManager

    @State private var didTrackOnboardingStart = false
    @State private var viewedSteps: Set<OnboardingAnalyticsStep> = []

    private let analytics = OnboardingAnalyticsClient.shared
    private let totalPages = 4

    var body: some View {
        ZStack {
            OnboardingBackdrop()

            VStack(spacing: 0) {
                progressBar
                    .padding(.top, 60)
                    .padding(.horizontal, 24)

                TabView(selection: $currentPage) {
                    WelcomePage()
                        .onboardingScrollable()
                        .tag(0)

                    SetupPage(onOpenSettings: {
                        analytics.trackOnboardingSettingsOpened(step: .keyboardSetup)
                    })
                    .onboardingScrollable()
                    .tag(1)

                    FullAccessPage()
                        .onboardingScrollable()
                        .tag(2)

                    GetStartedPage()
                        .onboardingScrollable()
                        .tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .motionAnimation(.spring(response: 0.42, dampingFraction: 0.82), value: currentPage)

                navigationBar
                    .padding(.horizontal, 24)
                    .padding(.bottom, 50)
            }
        }
        .onAppear {
            #if DEBUG
            // UI tests: start from the first page on every run (the page index is persisted).
            if CommandLine.arguments.contains("-resetOnboardingProgress") {
                currentPage = 0
            }
            #endif
            currentPage = min(max(currentPage, 0), totalPages - 1)
            trackOnboardingStartIfNeeded()
            trackStepViewedIfNeeded(page: currentPage)
        }
        .onChange(of: hasCompletedOnboarding) {
            if hasCompletedOnboarding {
                currentPage = 0
            }
        }
        .onChange(of: currentPage) {
            trackStepViewedIfNeeded(page: currentPage)
        }
    }

    private var progressBar: some View {
        HStack(spacing: 8) {
            ForEach(0..<totalPages, id: \.self) { index in
                Capsule()
                    .fill(index <= currentPage ? OnboardingPalette.accent : OnboardingPalette.midGrey)
                    .frame(height: 3)
                    .motionAnimation(.spring(response: 0.3), value: currentPage)
            }
        }
    }

    private var navigationBar: some View {
        HStack {
            if currentPage > 0 {
                Button {
                    withMotionAnimation(.spring(response: 0.42, dampingFraction: 0.82), reduceMotion: reduceMotion) {
                        currentPage -= 1
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                            .font(.system(.caption, weight: .semibold))
                        Text("BACK")
                            .font(.onboardingMicro)
                            .tracking(1.4)
                    }
                    .foregroundStyle(OnboardingPalette.textSecondary)
                }
                .accessibilityLabel("Back")
                .accessibilityHint("Goes to the previous onboarding step")
            } else {
                Color.clear
                    .frame(width: 80, height: 1)
            }

            Spacer()

            if currentPage < totalPages - 1 {
                Button {
                    withMotionAnimation(.spring(response: 0.42, dampingFraction: 0.82), reduceMotion: reduceMotion) {
                        currentPage += 1
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("NEXT")
                        Image(systemName: "chevron.right")
                            .font(.system(.caption, weight: .semibold))
                    }
                }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .accessibilityLabel("Next")
                .accessibilityHint("Goes to the next onboarding step")
            } else {
                Button {
                    analytics.trackOnboardingCompleted(
                        quotaState: purchaseManager.accessSnapshot.onboardingAnalyticsQuotaState
                    )
                    hasCompletedOnboarding = true
                } label: {
                    HStack(spacing: 6) {
                        Text("onboarding.final.button".localized)
                        Image(systemName: "checkmark")
                            .font(.system(.caption, weight: .semibold))
                    }
                }
                .buttonStyle(OnboardingPrimaryButtonStyle())
            }
        }
    }

    private func trackOnboardingStartIfNeeded() {
        guard !didTrackOnboardingStart else { return }
        didTrackOnboardingStart = true
        analytics.trackOnboardingStarted(initialStep: onboardingStep(for: currentPage))
    }

    private func trackStepViewedIfNeeded(page: Int) {
        let step = onboardingStep(for: page)
        guard !viewedSteps.contains(step) else { return }
        viewedSteps.insert(step)
        analytics.trackOnboardingStepViewed(
            step: step,
            stepIndex: page,
            stepCount: totalPages
        )
    }

    private func onboardingStep(for page: Int) -> OnboardingAnalyticsStep {
        switch page {
        case 0:
            return .welcome
        case 1:
            return .keyboardSetup
        case 2:
            return .fullAccess
        default:
            return .ready
        }
    }
}

// MARK: - Welcome Page
struct WelcomePage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLogoAnimating = false

    var body: some View {
        VStack(spacing: 32) {
            #if DEBUG
            // Test hooks: report the motion state the code actually resolved.
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier(reduceMotion ? "reduce-motion-on" : "reduce-motion-off")
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier(isLogoAnimating ? "onboarding-logo-pulsing" : "onboarding-logo-static")
            #endif
            Spacer()

            Image("AppLogo")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 110, height: 110)
                .accessibilityHidden(true)
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .overlay {
                    RoundedRectangle(cornerRadius: 22)
                        .stroke(OnboardingPalette.midGrey, lineWidth: 1)
                }
                .shadow(
                    color: OnboardingPalette.accent.opacity(isLogoAnimating ? 0.32 : 0.12),
                    radius: isLogoAnimating ? 18 : 8
                )
                .scaleEffect(isLogoAnimating ? 1.03 : 1)
                .onAppear {
                    // No decorative pulsing when Reduce Motion is on.
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) {
                        isLogoAnimating = true
                    }
                }

            VStack(spacing: 12) {
                Text("ONBOARDING")
                    .font(.onboardingMicro)
                    .tracking(3)
                    .foregroundStyle(OnboardingPalette.textMuted)

                Text("onboarding.welcome.title".localized)
                    .font(.onboardingDisplay)
                    .foregroundStyle(OnboardingPalette.textPrimary)
                    .multilineTextAlignment(.center)

                Text("onboarding.welcome.subtitle".localized)
                    .font(.onboardingBody)
                    .foregroundStyle(OnboardingPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    .padding(.horizontal, 24)
            }

            HStack(spacing: 16) {
                ForEach(0..<3, id: \.self) { index in
                    OnboardingSignalLine(delay: Double(index) * 0.2)
                }
            }
            .padding(.top, 12)

            Spacer()
            Spacer()
        }
        .padding(.horizontal, 24)
    }
}

// MARK: - Setup Page
struct SetupPage: View {
    let onOpenSettings: () -> Void

    var body: some View {
        OnboardingFeaturePage(
            icon: "gearshape.fill",
            eyebrow: "STEP 01",
            title: "onboarding.setup.title".localized,
            description: nil
        ) {
            VStack(alignment: .leading, spacing: 14) {
                SetupStep(number: "1", text: "onboarding.setup.step1".localized)
                SetupStep(number: "2", text: "onboarding.setup.step2".localized)
                SetupStep(number: "3", text: "onboarding.setup.step3".localized)
            }
            .padding(16)
            .onboardingCard()
            .padding(.horizontal, 24)

            Button {
                onOpenSettings()
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gear")
                        .accessibilityHidden(true)
                    Text("onboarding.setup.open_settings".localized)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())
            .padding(.horizontal, 24)
        }
    }
}

// MARK: - Setup Step
struct SetupStep: View {
    @ScaledMetric(relativeTo: .subheadline) private var badgeSize: CGFloat = 28
    let number: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.onboardingCaption)
                .foregroundStyle(OnboardingPalette.black)
                .frame(width: badgeSize, height: badgeSize)
                .background(OnboardingPalette.accent)
                .clipShape(Circle())

            Text(.init(text))
                .font(.onboardingBody)
                .foregroundStyle(OnboardingPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Full Access Page
struct FullAccessPage: View {
    var body: some View {
        OnboardingFeaturePage(
            icon: "lock.open.fill",
            eyebrow: "STEP 02",
            title: "onboarding.full_access.title".localized,
            description: "onboarding.full_access.subtitle".localized
        ) {
            VStack(alignment: .leading, spacing: 12) {
                OnboardingFeatureRow(icon: "sparkles", text: "onboarding.full_access.feature1".localized)
                OnboardingFeatureRow(icon: "doc.on.clipboard", text: "onboarding.full_access.feature2".localized)
                OnboardingFeatureRow(icon: "chart.bar", text: "onboarding.full_access.feature3".localized)
            }
            .padding(16)
            .onboardingCard()
            .padding(.horizontal, 24)

            VStack(alignment: .leading, spacing: 10) {
                Text("onboarding.privacy.title".localized)
                    .font(.onboardingMicro)
                    .tracking(1)
                    .foregroundStyle(OnboardingPalette.textMuted)

                PrivacyBullet(text: "onboarding.privacy.point1".localized)
                PrivacyBullet(text: "onboarding.privacy.point2".localized)
                PrivacyBullet(text: "onboarding.privacy.point3".localized)
            }
            .padding(16)
            .onboardingCard()
            .padding(.horizontal, 24)
        }
    }
}

// MARK: - Feature Row
struct OnboardingFeatureRow: View {
    @ScaledMetric(relativeTo: .subheadline) private var badgeSize: CGFloat = 28
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(OnboardingPalette.black)
                .frame(width: badgeSize, height: badgeSize)
                .background(OnboardingPalette.accent)
                .clipShape(RoundedRectangle(cornerRadius: 2))

            Text(text)
                .font(.onboardingBody)
                .foregroundStyle(OnboardingPalette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct PrivacyBullet: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(OnboardingPalette.accent)
                .frame(width: 6, height: 6)
                .padding(.top, 6)

            Text(text)
                .font(.onboardingMicro)
                .foregroundStyle(OnboardingPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Info Row
struct InfoRow: View {
    @ScaledMetric(relativeTo: .subheadline) private var badgeSize: CGFloat = 28
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(OnboardingPalette.black)
                .frame(width: badgeSize, height: badgeSize)
                .background(OnboardingPalette.accent)
                .clipShape(RoundedRectangle(cornerRadius: 2))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.onboardingCaption)
                    .foregroundStyle(OnboardingPalette.textPrimary)

                Text(description)
                    .font(.onboardingMicro)
                    .foregroundStyle(OnboardingPalette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Final Page
struct GetStartedPage: View {
    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            ZStack {
                Circle()
                    .fill(OnboardingPalette.darkGrey)
                    .frame(width: 100, height: 100)
                    .overlay {
                        Circle()
                            .stroke(OnboardingPalette.midGrey, lineWidth: 1)
                    }

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(.largeTitle, weight: .regular))
                    .foregroundStyle(OnboardingPalette.success)
            }

            VStack(spacing: 12) {
                Text("FINAL STEP")
                    .font(.onboardingMicro)
                    .tracking(3)
                    .foregroundStyle(OnboardingPalette.textMuted)

                Text("onboarding.final.title".localized)
                    .font(.onboardingDisplay)
                    .foregroundStyle(OnboardingPalette.textPrimary)
                    .multilineTextAlignment(.center)

                Text("onboarding.final.subtitle".localized)
                    .font(.onboardingBody)
                    .foregroundStyle(OnboardingPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    .padding(.horizontal, 24)
            }

            VStack(spacing: 8) {
                Text("FREE TO START")
                    .font(.onboardingMicro)
                    .tracking(1)
                    .foregroundStyle(OnboardingPalette.textMuted)

                Text("Includes \(MonetizationConstants.freeGenerationLimit) free successful replies. Unlock unlimited replies forever with one $9.99 purchase when you need more.")
                    .font(.onboardingMicro)
                    .foregroundStyle(OnboardingPalette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(16)
            .onboardingCard()
            .padding(.horizontal, 24)

            VStack(spacing: 8) {
                Text("onboarding.privacy.title".localized)
                    .font(.onboardingMicro)
                    .tracking(1)
                    .foregroundStyle(OnboardingPalette.textMuted)

                Text(.init("onboarding.final.privacy_notice".localized))
                    .font(.onboardingMicro)
                    .foregroundStyle(OnboardingPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .tint(OnboardingPalette.accent)
            }
            .padding(16)
            .onboardingCard()
            .padding(.horizontal, 24)

            Spacer()
            Spacer()
        }
    }
}

// MARK: - Shared Onboarding Building Blocks

private struct OnboardingFeaturePage<AccentContent: View>: View {
    let icon: String
    let eyebrow: String
    let title: String
    let description: String?
    @ViewBuilder let accentContent: () -> AccentContent

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            ZStack {
                Circle()
                    .fill(OnboardingPalette.darkGrey)
                    .frame(width: 100, height: 100)
                    .overlay {
                        Circle()
                            .stroke(OnboardingPalette.midGrey, lineWidth: 1)
                    }

                Image(systemName: icon)
                    .font(.system(.largeTitle, weight: .light))
                    .foregroundStyle(OnboardingPalette.accent)
            }

            VStack(spacing: 10) {
                Text(eyebrow)
                    .font(.onboardingMicro)
                    .tracking(3)
                    .foregroundStyle(OnboardingPalette.textMuted)

                Text(title)
                    .font(.onboardingDisplay)
                    .foregroundStyle(OnboardingPalette.textPrimary)
                    .multilineTextAlignment(.center)

                if let description, !description.isEmpty {
                    Text(description)
                        .font(.onboardingBody)
                        .foregroundStyle(OnboardingPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(6)
                        .padding(.horizontal, 24)
                }
            }

            accentContent()

            Spacer()
            Spacer()
        }
    }
}

private struct OnboardingSignalLine: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let delay: Double
    @State private var isAnimating = false

    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(OnboardingPalette.accent.opacity(isAnimating ? (1 - Double(index) * 0.18) : 0.2))
                    .frame(width: 4, height: CGFloat(20 - index * 3))
            }
        }
        #if DEBUG
        .accessibilityElement()
        .accessibilityIdentifier(reduceMotion ? "signal-bars-static" : "signal-bars-animated")
        #endif
        .onAppear {
            // Static, fully lit signal bars when Reduce Motion is on.
            guard !reduceMotion else {
                isAnimating = true
                return
            }
            withAnimation(
                .easeInOut(duration: 1.0)
                .repeatForever(autoreverses: true)
                .delay(delay)
            ) {
                isAnimating = true
            }
        }
    }
}

private struct OnboardingBackdrop: View {
    var body: some View {
        ZStack {
            OnboardingPalette.black

            LinearGradient(
                colors: [
                    OnboardingPalette.darkGrey.opacity(0.45),
                    OnboardingPalette.black,
                    OnboardingPalette.black
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

private struct OnboardingPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.onboardingCaption)
            .textCase(.uppercase)
            .tracking(1.4)
            .foregroundStyle(OnboardingPalette.black)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(OnboardingPalette.accent)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .motionAnimation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private enum OnboardingPalette {
    static let black = Color(white: 0.0)
    static let darkGrey = Color(white: 0.12)
    static let midGrey = Color(white: 0.25)
    static let accent = Color(white: 0.92)

    static let textPrimary = Color.white
    static let textSecondary = Color(white: 0.82)
    static let textMuted = Color(white: 0.68)

    static let success = Color(red: 0.2, green: 0.8, blue: 0.4)
}

private extension Font {
    static let onboardingDisplay = Font.system(.largeTitle, design: .monospaced, weight: .medium)
    static let onboardingBody = Font.system(.body, design: .monospaced, weight: .regular)
    static let onboardingCaption = Font.system(.callout, design: .monospaced, weight: .medium)
    static let onboardingMicro = Font.system(.footnote, design: .monospaced, weight: .semibold)
}

private struct OnboardingCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 4

    func body(content: Content) -> some View {
        content
            .background(OnboardingPalette.darkGrey)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(OnboardingPalette.midGrey, lineWidth: 1)
            }
    }
}

private extension View {
    func onboardingCard(cornerRadius: CGFloat = 4) -> some View {
        modifier(OnboardingCardModifier(cornerRadius: cornerRadius))
    }
}

#Preview {
    OnboardingView(hasCompletedOnboarding: .constant(false))
        .environmentObject(PurchaseManager.shared)
}

// MARK: - Scrollable pages

private struct OnboardingScrollableModifier: ViewModifier {
    func body(content: Content) -> some View {
        // Pages keep their centered layout at default sizes and scroll when larger
        // Dynamic Type sizes make them taller than the screen.
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

extension View {
    fileprivate func onboardingScrollable() -> some View {
        modifier(OnboardingScrollableModifier())
    }
}
