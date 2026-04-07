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
    private let llmService = LLMService.shared
    private let profileService = ProfileService.shared
    @ObservedObject private var authService = AuthService.shared

    private var hasValidBackendSession: Bool {
        authService.isAuthenticated && storage.hasAuthToken() && storage.hasRefreshToken()
    }

    private var canGenerateReply: Bool {
        return hasValidBackendSession
    }

    private var isKeyboardReady: Bool {
        return hasValidBackendSession
    }

    var body: some View {
        Group {
            if !hasValidBackendSession {
                // Backend mode requires a complete authenticated session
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

            // Validate token lifecycle and force sign-out on invalid sessions
            await validateSessionIfNeeded()
            isInitialLoading = false

            // Ensure default profile exists for authenticated users
            if hasValidBackendSession {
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
            .onChange(of: isKeyboardReady) {
                // Show toast when keyboard becomes ready and hasn't been shown before
                if isKeyboardReady && !storage.hasShownKeyboardReadyToast() {
                    showKeyboardReadyToast = true
                    storage.markKeyboardReadyToastAsShown()
                }
            }
            .onChange(of: showSettingsFromDeepLink) {
                // Show settings when deep link triggers it
                if showSettingsFromDeepLink {
                    showingSettings = true
                    // Reset the binding
                    showSettingsFromDeepLink = false
                }
            }
            .onChange(of: showCreateProfileFromDeepLink) {
                // Show settings when create profile deep link triggers it
                if showCreateProfileFromDeepLink {
                    showingSettings = true
                    // showCreateProfileFromDeepLink will be handled by SettingsView
                }
            }
            .onChange(of: showProfilesFromDeepLink) {
                // Show settings when profiles deep link triggers it
                if showProfilesFromDeepLink {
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

    private func validateSessionIfNeeded() async {
        guard authService.isAuthenticated else { return }

        do {
            _ = try await TokenManager.shared.getValidToken()
        } catch let error as TokenManagerError {
            switch error {
            case .notAuthenticated, .invalidRefreshToken:
                await MainActor.run {
                    authService.signOut()
                }
            case .refreshFailed:
                // Keep user signed in for transient network failures.
                break
            }
        } catch {
            // Non-token errors should not force sign-out here.
        }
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
    private let storage = AppGroupStorage.shared
    private let authService = AuthService.shared

    @ObservedObject private var storeKitService = StoreKitService.shared
    @Environment(\.colorScheme) var colorScheme

    @State private var userStats: UserUsageStats?
    @State private var statsError: String?
    @State private var isLoading = false
    @State private var showPaywall = false

    // Cache management
    @State private var lastFetchTime: Date?
    private let cacheValidityDuration: TimeInterval = 180 // 3 minutes cache (improved from 30s)
    @State private var isFetchingStats = false // Request deduplication flag

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isLoading && userStats == nil {
                // Show full skeleton loader only on initial load
                StatisticsCardSkeleton()
            } else if let error = statsError {
                // Show error state
                Text("content.stats.title".localized)
                    .font(.headline)

                VStack(spacing: 12) {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.brandLight)
                            .font(.title2)
                        Text(error)
                            .foregroundColor(.secondary)
                    }

                    Button(action: fetchUserStats) {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text("content.stats.retry".localized)
                        }
                        .font(.caption)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.brandLight.opacity(0.2))
                        .foregroundColor(.brandPrimary)
                        .cornerRadius(8)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
            } else if let stats = userStats {
                // Show backend usage stats with credit system
                HStack {
                    Text("content.stats.title".localized)
                        .font(.headline)
                    Spacer()
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }

                VStack(spacing: 16) {
                    HStack {
                        VStack(alignment: .leading) {
                            HStack(alignment: .top, spacing: 4) {
                                Text("\(stats.totalCreditsAvailable)")
                                    .font(.title)
                                    .fontWeight(.bold)
                                    .foregroundColor(colorScheme == .dark ? .white : .brandPrimary)

                                // Small golden crown for users without purchased credits
                                if stats.creditBalance == 0 {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 12))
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
                                        .rotationEffect(.degrees(-15))
                                        .offset(y: -2)
                                }
                            }

                            HStack(spacing: 2) {
                                Text("content.stats.credits_remaining".localized)
                                    .font(.caption)
                                    .foregroundColor(.secondary)

                                // "Buy Credits" link - always available
                                Button(action: { showPaywall = true }) {
                                    Text("content.stats.buy_credits".localized)
                                        .font(.caption)
                                        .fontWeight(.medium)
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
                        Spacer()
                    }

                    // Credit breakdown
                    VStack(spacing: 8) {
                        HStack {
                            HStack(spacing: 4) {
                                Image(systemName: "purchased.circle.fill")
                                    .font(.caption)
                                    .foregroundColor(.brandMedium)
                                Text(String(format: "content.stats.purchased_label".localized, stats.creditBalance))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if stats.creditBalance > 0 {
                                Text("content.stats.never_expires".localized)
                                    .font(.caption2)
                                    .foregroundColor(.green)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.1))
                                    .cornerRadius(4)
                            }
                        }

                        HStack {
                            HStack(spacing: 4) {
                                Image(systemName: "gift.circle.fill")
                                    .font(.caption)
                                    .foregroundColor(.brandLight)
                                Text(String(format: "content.stats.free_today_label".localized, stats.dailyFreeRemaining, stats.dailyFreeLimit))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(String(format: "content.stats.resets_label".localized, formatResetDate(stats.dailyResetAt)))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding()
                    .background(Color(UIColor.secondarySystemBackground).opacity(0.5))
                    .cornerRadius(8)
                }
            } else {
                // Show local usage count (direct mode)
                Text("content.stats.title".localized)
                    .font(.headline)

                HStack {
                    VStack(alignment: .leading) {
                        HStack(alignment: .top, spacing: 4) {
                            Text("\(storage.getUsageCount())")
                                .font(.title)
                                .fontWeight(.bold)
                        }

                        HStack(spacing: 2) {
                            Text("content.stats.replies_generated".localized)
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Button(action: { showPaywall = true }) {
                                Text("content.stats.buy_credits".localized)
                                    .font(.caption)
                                    .fontWeight(.medium)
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
                    Spacer()
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.brandLight.opacity(0.5))
                }
            }
        }
        .padding()
        .background(Color.brandBackground)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
        .sheet(isPresented: $showPaywall) {
            PaywallView(onPurchased: {
                // Notify to refresh stats after purchase
                NotificationCenter.default.post(name: NSNotification.Name("CreditPurchaseCompleted"), object: nil)
            })
        }
        .task {
            // Defer stats fetching to avoid blocking UI interaction
            if storage.hasAuthToken() {
                // Small delay to let UI become responsive first
                try? await Task.sleep(nanoseconds: 100_000_000) // 100ms
                await fetchUserStatsAsync()
            }
        }
        .refreshable {
            if storage.hasAuthToken() {
                await fetchUserStatsAsync()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("CreditPurchaseCompleted"))) { _ in
            // Refresh stats after credit purchase from any view
            if storage.hasAuthToken() {
                Task {
                    // Delay to allow backend to process purchase, then refresh
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    await fetchUserStatsAsync()
                }
            }
        }
    }

    private func fetchUserStats() {
        // Check cache validity
        if let lastFetch = lastFetchTime,
           Date().timeIntervalSince(lastFetch) < cacheValidityDuration,
           userStats != nil {
            #if DEBUG
            print("📊 ContentView: Using cached stats (age: \(String(format: "%.1f", Date().timeIntervalSince(lastFetch)))s)")
            #endif
            return
        }

        // Request deduplication: avoid multiple concurrent fetches
        guard !isFetchingStats else {
            #if DEBUG
            print("📊 ContentView: Stats fetch already in progress, skipping...")
            #endif
            return
        }

        // Clear error state before fetching
        statsError = nil
        isLoading = true
        isFetchingStats = true
        Task {
            await fetchUserStatsAsync()
            isFetchingStats = false
        }
    }

    @MainActor
    private func fetchUserStatsAsync() async {
        do {
            #if DEBUG
            print("📊 ContentView: Starting to fetch user stats...")
            #endif
            let stats = try await authService.getUserStats()
            userStats = stats
            lastFetchTime = Date()
            #if DEBUG
            print("📊 ContentView: Successfully fetched stats - creditBalance: \(stats.creditBalance), totalAvailable: \(stats.totalCreditsAvailable)")
            #endif
            statsError = nil
            isLoading = false
        } catch {
            isLoading = false
            userStats = nil
            statsError = "content.stats.failed_to_load".localized
            #if DEBUG
            print("❌ ContentView: Failed to fetch user stats: \(error)")
            print("   Error type: \(type(of: error))")
            print("   Error description: \(error.localizedDescription)")
            #endif
        }
    }

    private func formatResetDate(_ timestamp: Int) -> String {
        // Backend sends timestamp in milliseconds (EXTRACT(EPOCH)*1000 from Postgres)
        // Convert to seconds for Date initialization
        let date: Date

        // Validate timestamp - should be a reasonable Unix timestamp in milliseconds (after year 2000)
        // Year 2000 in milliseconds: 946684800000
        let year2000TimestampMs = 946684800000

        if timestamp == 0 || timestamp < year2000TimestampMs {
            // Invalid timestamp - calculate next midnight UTC (12am UTC, not 12pm)
            let calendar = Calendar(identifier: .gregorian)
            let now = Date()
            var components = calendar.dateComponents(in: TimeZone(identifier: "UTC")!, from: now)
            components.hour = 0  // Midnight UTC (12am)
            components.minute = 0
            components.second = 0
            components.nanosecond = 0

            if let midnightToday = calendar.date(from: components) {
                // If we're past midnight UTC today, show tomorrow's midnight
                if midnightToday <= now {
                    date = calendar.date(byAdding: .day, value: 1, to: midnightToday) ?? now
                } else {
                    date = midnightToday
                }
            } else {
                date = now
            }
        } else {
            // Convert milliseconds to seconds
            date = Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000.0)
        }

        let formatter = DateFormatter()
        formatter.timeZone = TimeZone.current  // Show in user's local time
        formatter.dateStyle = .none
        formatter.timeStyle = .short

        // Calculate time until reset
        let timeUntilReset = date.timeIntervalSince(Date())

        if timeUntilReset > 0 && timeUntilReset < 86400 {
            // Less than 24 hours - show relative time
            let hours = Int(timeUntilReset / 3600)
            let minutes = Int((timeUntilReset.truncatingRemainder(dividingBy: 3600)) / 60)

            if hours > 0 {
                return "\(hours)h \(minutes)m"
            } else {
                return "\(minutes)m"
            }
        } else {
            // More than 24 hours or in the past - show time
            return formatter.string(from: date)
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
