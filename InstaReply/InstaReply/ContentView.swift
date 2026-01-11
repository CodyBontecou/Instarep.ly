//
//  ContentView.swift
//  Instarep.ly
//
//  Main app view
//

import SwiftUI

struct ContentView: View {
    @Binding var showPaywallFromDeepLink: Bool
    @Binding var showSettingsFromDeepLink: Bool
    @Binding var showCreateProfileFromDeepLink: Bool
    @Binding var showProfilesFromDeepLink: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var showingSettings = false
    @State private var testComment = ""
    @State private var generatedReply = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var showKeyboardReadyToast = false
    @State private var isInitialLoading = true
    @FocusState private var isTextEditorFocused: Bool

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared
    private let profileService = ProfileService.shared
    @ObservedObject private var authService = AuthService.shared

    private var canGenerateReply: Bool {
        return storage.hasAuthToken()
    }

    private var isKeyboardReady: Bool {
        return storage.hasAuthToken()
    }

    var body: some View {
        Group {
            if !authService.isAuthenticated {
                // Backend mode requires authentication
                AuthView()
            } else {
                mainView
            }
        }
        .task {
            // Defer non-critical work to avoid blocking UI interaction
            authService.refreshAuthenticationStatus()

            // Short delay to ensure auth state is loaded
            try? await Task.sleep(nanoseconds: 300_000_000) // 300ms
            isInitialLoading = false

            // Ensure default profile exists for authenticated users
            if authService.isAuthenticated {
                try? await profileService.ensureDefaultProfileExists()
            }

            // Show toast if keyboard is ready and hasn't been shown before
            if isKeyboardReady && !storage.hasShownKeyboardReadyToast() {
                // Delay to let the view become fully interactive first
                try? await Task.sleep(nanoseconds: 200_000_000) // 200ms more
                showKeyboardReadyToast = true
                storage.markKeyboardReadyToastAsShown()
            }
        }
    }

    private var mainView: some View {
        ZStack {
            NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    VStack(spacing: 8) {
                        Image("AppLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 80, height: 80)

                        Text("Instarep.ly")
                            .font(.title)
                            .fontWeight(.bold)

                        Text("content.app_subtitle".localized)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 20)

                    // Usage Statistics (moved to top)
                    StatisticsCard()

                    // Status Card (only show when setup is not complete)
                    if !isKeyboardReady {
                        StatusCard()
                    }

                    // Test Section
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
                            .background(canGenerateReply ? Color.brandPrimary : Color.gray)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                        }
                        .disabled(!canGenerateReply || testComment.isEmpty || isGenerating)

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
                            }
                        }
                    }
                    .padding()
                    .background(Color.brandBackground)
                    .cornerRadius(12)
                    .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)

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
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView(
                    showCreateProfileFromDeepLink: $showCreateProfileFromDeepLink,
                    showProfilesFromDeepLink: $showProfilesFromDeepLink,
                    onSignOut: {
                        // No need to set isAuthenticated - AuthService will handle it
                    }
                )
                .presentationDetents(horizontalSizeClass == .regular ? [.large] : [.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showPaywallFromDeepLink) {
                PaywallView(onPurchased: {
                    // Notify StatisticsCard to refresh after purchase
                    NotificationCenter.default.post(name: NSNotification.Name("CreditPurchaseCompleted"), object: nil)
                })
                .presentationDetents(horizontalSizeClass == .regular ? [.large] : [.large])
                .presentationDragIndicator(.visible)
            }
            .toast(isShowing: $showKeyboardReadyToast, message: "content.toast.keyboard_ready".localized, icon: "checkmark.circle.fill", duration: 3.0)
            .onChange(of: isKeyboardReady) { newValue in
                // Show toast when keyboard becomes ready and hasn't been shown before
                if newValue && !storage.hasShownKeyboardReadyToast() {
                    showKeyboardReadyToast = true
                    storage.markKeyboardReadyToastAsShown()
                }
            }
            .onChange(of: showSettingsFromDeepLink) { newValue in
                // Show settings when deep link triggers it
                if newValue {
                    showingSettings = true
                    // Reset the binding
                    showSettingsFromDeepLink = false
                }
            }
            .onChange(of: showCreateProfileFromDeepLink) { newValue in
                // Show settings when create profile deep link triggers it
                if newValue {
                    showingSettings = true
                    // showCreateProfileFromDeepLink will be handled by SettingsView
                }
            }
            .onChange(of: showProfilesFromDeepLink) { newValue in
                // Show settings when profiles deep link triggers it
                if newValue {
                    showingSettings = true
                    // showProfilesFromDeepLink will be handled by SettingsView
                }
            }
        }

            // Loading overlay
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
    }

    private func generateTestReply() {
        errorMessage = nil
        generatedReply = ""
        isGenerating = true

        Task {
            do {
                let reply = try await openAI.generateReply(for: testComment)
                await MainActor.run {
                    generatedReply = reply
                    isGenerating = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isGenerating = false
                }
            }
        }
    }
}

// MARK: - Status Card

struct StatusCard: View {
    private let storage = AppGroupStorage.shared

    var isReady: Bool {
        return storage.hasAuthToken()
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: isReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(isReady ? .brandMedium : .brandLight)
                Text(isReady ? "content.status.ready".localized : "content.status.setup_required".localized)
                    .fontWeight(.semibold)
                Spacer()
            }

            if !isReady {
                Text("content.status.sign_in_needed".localized)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("content.status.ready_message".localized)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .background(isReady ? Color.brandMedium.opacity(0.1) : Color.brandLight.opacity(0.1))
        .cornerRadius(12)
    }
}

// MARK: - Statistics Card

struct StatisticsCard: View {
    @ObservedObject private var subscription = SubscriptionService.shared
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.openURL) private var openURL

    @State private var showPaywall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Subscription Status")
                .font(.headline)

            if subscription.isSubscribed {
                // Subscribed state
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.title2)
                                .foregroundColor(.green)

                            Text("Premium Active")
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundColor(colorScheme == .dark ? .white : .primary)
                        }

                        Text("Unlimited AI replies")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }

                // Manage subscription button
                Button(action: {
                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                        openURL(url)
                    }
                }) {
                    HStack {
                        Image(systemName: "gear")
                        Text("Manage Subscription")
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(UIColor.secondarySystemBackground))
                    .foregroundColor(.primary)
                    .cornerRadius(8)
                }
            } else {
                // Free state
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Free Plan")
                            .font(.title3)
                            .fontWeight(.bold)
                            .foregroundColor(colorScheme == .dark ? .white : .primary)

                        Text("Subscribe for unlimited replies")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }

                // Upgrade button
                Button(action: { showPaywall = true }) {
                    HStack {
                        Image(systemName: "star.fill")
                        Text("Upgrade to Premium")
                    }
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.brandPrimary)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                }
            }
        }
        .padding()
        .background(Color.brandBackground)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
        .sheet(isPresented: $showPaywall) {
            PaywallView(onPurchased: {
                // Refresh subscription status after purchase
                Task {
                    await subscription.checkEntitlements()
                }
            })
        }
        .task {
            // Check subscription entitlements on appear
            await subscription.checkEntitlements()
        }
    }
}

// MARK: - Premium CTA Button

struct PremiumCTAButton: View {
    @Binding var showPaywall: Bool

    var body: some View {
        Button(action: { showPaywall = true }) {
            HStack(spacing: 4) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 14))
                    .rotationEffect(.degrees(-15))

                Text("content.premium.upgrade_button".localized)
                    .font(.caption)
                    .fontWeight(.medium)
            }
            .foregroundStyle(
                LinearGradient(
                    colors: [
                        Color(red: 1.0, green: 0.84, blue: 0.0),
                        Color(red: 1.0, green: 0.75, blue: 0.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        .buttonStyle(PlainButtonStyle())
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
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.5, dampingFraction: 0.7), value: isShowing)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                        withAnimation {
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
        showPaywallFromDeepLink: .constant(false),
        showSettingsFromDeepLink: .constant(false),
        showCreateProfileFromDeepLink: .constant(false),
        showProfilesFromDeepLink: .constant(false)
    )
}
