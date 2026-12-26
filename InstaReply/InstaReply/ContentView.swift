//
//  ContentView.swift
//  Instarep.ly
//
//  Main app view
//

import SwiftUI

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showSettingsFromDeepLink: Bool
    @Binding var showCreateProfileFromDeepLink: Bool
    @Binding var showProfilesFromDeepLink: Bool
    @Binding var showPaywallFromDeepLink: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.layoutDirection) private var layoutDirection
    @EnvironmentObject private var purchaseManager: PurchaseManager

    @State private var showingSettings = false
    @State private var testComment = ""
    @State private var generatedReply = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @AppStorage("discordInviteToastDismissed") private var discordInviteToastDismissed = false

    @State private var showKeyboardReadyToast = false
    @State private var showDiscordInviteToast = false
    @State private var showingPaywall = false
    @State private var paywallContext: OnboardingAnalyticsPaywallContext = .generationQuota
    @State private var isInitialLoading = true
    @FocusState private var isTextEditorFocused: Bool

    private static let discordInviteURL = URL(string: "https://discord.gg/RaQYS4t6gn")!

    private let storage = AppGroupStorage.shared
    private let llmService = LLMService.shared
    private let profileService = ProfileService.shared

    var body: some View {
        ZStack {
            #if DEBUG
            // Debug-only marker so e2e tests can assert the resolved layout direction.
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier(layoutDirection == .rightToLeft ? "layout-direction-rtl" : "layout-direction-ltr")
            #endif
            NavigationStack {
                ScrollView {
                    VStack(spacing: 24) {
                        header
                        StatisticsCard()
                        replyTester
                        Spacer()
                    }
                    .padding()
                    .frame(maxWidth: horizontalSizeClass == .regular ? 600 : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.immediately)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: { showingSettings = true }) {
                            Image(systemName: "gearshape.fill")
                        }
                        .accessibilityLabel("Settings")
                        .accessibilityHint("Opens settings, profiles, and keyboard setup")
                    }
                }
                .sheet(isPresented: $showingSettings) {
                    SettingsView(
                        showCreateProfileFromDeepLink: $showCreateProfileFromDeepLink,
                        showProfilesFromDeepLink: $showProfilesFromDeepLink
                    )
                    .presentationDetents(horizontalSizeClass == .regular ? [.large] : [.large])
                    .presentationDragIndicator(.visible)
                }
                .sheet(isPresented: $showingPaywall) {
                    PaywallView(context: paywallContext)
                        .environmentObject(purchaseManager)
                }
                .toast(isShowing: $showKeyboardReadyToast, message: "content.toast.keyboard_ready".localized, icon: "checkmark.circle.fill", duration: 3.0)
                .overlay(alignment: .bottom) {
                    if showDiscordInviteToast {
                        DiscordInviteToast(
                            onJoin: openDiscordInvite,
                            onDismiss: dismissDiscordInviteToast
                        )
                        .padding(.horizontal, 16)
                        .padding(.bottom, 18)
                        .motionTransition(.move(edge: .bottom).combined(with: .opacity), reduceMotion: reduceMotion)
                    }
                }
                .motionAnimation(.spring(response: 0.42, dampingFraction: 0.82), value: showDiscordInviteToast)
                .onAppear {
                    openPaywallIfNeeded()
                }
                .onChange(of: showSettingsFromDeepLink) {
                    if showSettingsFromDeepLink {
                        showingSettings = true
                        showSettingsFromDeepLink = false
                    }
                }
                .onChange(of: showCreateProfileFromDeepLink) {
                    if showCreateProfileFromDeepLink {
                        showingSettings = true
                    }
                }
                .onChange(of: showProfilesFromDeepLink) {
                    if showProfilesFromDeepLink {
                        showingSettings = true
                    }
                }
                .onChange(of: showPaywallFromDeepLink) {
                    openPaywallIfNeeded()
                }
            }

            if isInitialLoading {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()

                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.5)
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))

                    Text("Loading...")
                        .foregroundColor(.white)
                        .font(.subheadline)
                }
            }
        }
        .task {
            #if DEBUG
            // e2e tests: seed the comment field (-uiTestComment "text") instead of typing.
            if let index = CommandLine.arguments.firstIndex(of: "-uiTestComment"),
               CommandLine.arguments.indices.contains(index + 1) {
                testComment = CommandLine.arguments[index + 1]
            }
            #endif
            try? await profileService.ensureDefaultProfileExists()
            isInitialLoading = false

            let shouldShowKeyboardReadyToast = !storage.hasShownKeyboardReadyToast()

            if shouldShowKeyboardReadyToast {
                try? await Task.sleep(nanoseconds: 200_000_000)
                showKeyboardReadyToast = true
                storage.markKeyboardReadyToastAsShown()
            }

            if !discordInviteToastDismissed {
                let discordToastDelay: UInt64 = shouldShowKeyboardReadyToast ? 3_800_000_000 : 450_000_000
                try? await Task.sleep(nanoseconds: discordToastDelay)
                guard !Task.isCancelled, !discordInviteToastDismissed else { return }
                showDiscordInviteToast = true
            }
        }
    }

    private func openDiscordInvite() {
        UIApplication.shared.open(Self.discordInviteURL)
        dismissDiscordInviteToast()
    }

    private func dismissDiscordInviteToast() {
        withMotionAnimation(.spring(response: 0.35, dampingFraction: 0.85), reduceMotion: reduceMotion) {
            showDiscordInviteToast = false
        }
        discordInviteToastDismissed = true
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)

            Text("Instarep.ly")
                .font(.title)
                .fontWeight(.bold)

            Text("content.app_subtitle".localized)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding(.top, 20)
    }

    private var replyTester: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("content.test_section.title".localized)
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                Text("content.test_section.comment_label".localized)
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                TextEditor(text: $testComment)
                    .frame(height: 100)
                    .padding(8)
                    .background(Color(.systemGray6))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(.systemGray4), lineWidth: 1)
                    )
                    .focused($isTextEditorFocused)
            }

            Button(action: generateTestReply) {
                HStack {
                    if isGenerating {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "sparkles")
                    }
                    Text(isGenerating ? "content.test_section.generating".localized : "content.test_section.generate_button".localized)
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(testComment.isEmpty || isGenerating ? Color.gray : Color.brandPrimary)
                .foregroundColor(.white)
                .cornerRadius(10)
            }
            .disabled(testComment.isEmpty || isGenerating)

            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.brandError)
                    .padding(8)
                    .background(Color.brandError.opacity(0.1))
                    .cornerRadius(8)
            }

            if !generatedReply.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("content.test_section.generated_reply_label".localized)
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    Text(generatedReply)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.brandLight.opacity(0.2))
                        .cornerRadius(8)

                    Button(action: {
                        UIPasteboard.general.string = generatedReply
                    }) {
                        Label("content.test_section.copy_button".localized, systemImage: "doc.on.doc")
                            .font(.subheadline)
                    }
                    .accessibilityHint("Copies the generated reply to the clipboard")
                }
            }
        }
        .padding()
        .background(Color.brandBackground)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }

    private func openPaywallIfNeeded() {
        guard showPaywallFromDeepLink else { return }
        paywallContext = .deepLink
        showingPaywall = true
        showPaywallFromDeepLink = false
    }

    private func generateTestReply() {
        errorMessage = nil
        generatedReply = ""
        isGenerating = true

        Task {
            do {
                let reply = try await llmService.generateReply(for: testComment)
                await MainActor.run {
                    generatedReply = reply
                    purchaseManager.refreshAccessSnapshot()
                    isGenerating = false
                }
            } catch {
                await MainActor.run {
                    if let instaReplyError = error as? InstaReplyError,
                       case .freeGenerationLimitReached = instaReplyError {
                        paywallContext = .generationQuota
                        showingPaywall = true
                    }
                    errorMessage = error.localizedDescription
                    purchaseManager.refreshAccessSnapshot()
                    isGenerating = false
                }
            }
        }
    }
}

// MARK: - Statistics Card

struct StatisticsCard: View {
    private let storage = AppGroupStorage.shared

    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject private var purchaseManager: PurchaseManager

    var body: some View {
        let access = purchaseManager.accessSnapshot

        VStack(alignment: .leading, spacing: 12) {
            Text("On-device AI")
                .font(.headline)

            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(storage.getUsageCount())")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundColor(colorScheme == .dark ? .white : .brandPrimary)

                    Text("Replies generated locally")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if access.hasUnlockedUnlimited {
                        Label("Unlimited replies unlocked", systemImage: "checkmark.seal.fill")
                            .font(.caption2)
                            .foregroundColor(.green)
                    } else {
                        Text("\(access.remainingFreeGenerations) of \(access.freeGenerationLimit) free replies left")
                            .font(.caption2)
                            .foregroundColor(.secondary)

                        ProgressView(
                            value: Double(access.usedFreeGenerationsForDisplay),
                            total: Double(access.freeGenerationLimit)
                        )
                        .tint(Color.brandPrimary)
                    }

                    Text("Powered by Apple Intelligence")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    Text("Local generation. Unlock unlimited with one purchase.")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    Text("Requires an Apple Intelligence-capable device")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Image(systemName: "apple.intelligence")
                    .font(.system(.largeTitle))
                    .foregroundColor(.brandLight.opacity(0.7))
            }
        }
        .padding()
        .background(Color.brandBackground)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

// MARK: - Discord Invite Toast

struct DiscordInviteToast: View {
    let onJoin: () -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconBadgeSize: CGFloat = 38
    @ScaledMetric(relativeTo: .caption2) private var dismissSize: CGFloat = 28

    private var buttonBackground: Color {
        colorScheme == .dark ? .white : .brandPrimary
    }

    private var buttonForeground: Color {
        colorScheme == .dark ? .brandDark : .white
    }

    var body: some View {
        // At accessibility sizes the text takes the full width and the buttons wrap below it.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08))
                    .frame(width: iconBadgeSize, height: iconBadgeSize)

                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(.body, weight: .semibold))
                    .foregroundColor(.primary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Join instarep.ly on Discord")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(.primary)

                Text("Reply tips, bugs, and feature ideas")
                    .font(.system(.caption))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onJoin) {
                Text("JOIN")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .tracking(0.7)
                    .foregroundColor(buttonForeground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(buttonBackground)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Join the InstaReply Discord community")

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(.caption2, weight: .bold))
                    .foregroundColor(.secondary)
                    .frame(width: dismissSize, height: dismissSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss Discord invite")
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 18, x: 0, y: 8)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Toast View

struct ToastView: View {
    let message: String
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(.white)
            Text(message)
                .foregroundColor(.white)
                .fontWeight(.medium)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.brandMedium)
        .cornerRadius(10)
        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
    }
}

// MARK: - Toast Modifier

struct ToastModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var isShowing: Bool
    let message: String
    let icon: String
    let duration: Double

    func body(content: Content) -> some View {
        ZStack {
            content

            if isShowing {
                VStack {
                    ToastView(message: message, icon: icon)
                        .padding(.top, 50)
                    Spacer()
                }
                .motionTransition(.move(edge: .top).combined(with: .opacity), reduceMotion: reduceMotion)
                .motionAnimation(.spring(response: 0.5, dampingFraction: 0.7), value: isShowing)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                        withMotionAnimation(reduceMotion: reduceMotion) {
                            isShowing = false
                        }
                    }
                }
            }
        }
    }
}

extension View {
    func toast(isShowing: Binding<Bool>, message: String, icon: String = "checkmark.circle.fill", duration: Double = 3.0) -> some View {
        self.modifier(ToastModifier(isShowing: isShowing, message: message, icon: icon, duration: duration))
    }
}

#Preview {
    ContentView(
        showSettingsFromDeepLink: .constant(false),
        showCreateProfileFromDeepLink: .constant(false),
        showProfilesFromDeepLink: .constant(false),
        showPaywallFromDeepLink: .constant(false)
    )
    .environmentObject(PurchaseManager.shared)
}
