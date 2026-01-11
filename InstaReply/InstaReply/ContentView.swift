//
//  ContentView.swift
//  Instarep.ly
//
//  Main app view - Home screen with profiles and keyboard setup
//

import SwiftUI

struct ContentView: View {
    @Binding var showPaywallFromDeepLink: Bool
    @Binding var showSettingsFromDeepLink: Bool
    @Binding var showCreateProfileFromDeepLink: Bool
    @Binding var showProfilesFromDeepLink: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme

    @State private var showingSettings = false
    @State private var showKeyboardReadyToast = false
    @State private var isInitialLoading = true
    @State private var shouldShowPermissionsPrompt = true
    @State private var profiles: [UserProfile] = []
    @State private var isLoadingProfiles = false
    @State private var showingCreateProfile = false
    @State private var editingProfile: UserProfile?

    private let storage = AppGroupStorage.shared
    private let profileService = ProfileService.shared
    private let permissionsChecker = KeyboardPermissionsChecker.shared
    @ObservedObject private var authService = AuthService.shared

    private var isKeyboardReady: Bool {
        return storage.hasAuthToken() && !shouldShowPermissionsPrompt
    }

    var body: some View {
        Group {
            if !authService.isAuthenticated {
                AuthView()
            } else {
                mainView
            }
        }
        .task {
            authService.refreshAuthenticationStatus()
            try? await Task.sleep(nanoseconds: 300_000_000)
            isInitialLoading = false

            if authService.isAuthenticated {
                try? await profileService.ensureDefaultProfileExists()
                await loadProfiles()
            }

            shouldShowPermissionsPrompt = permissionsChecker.shouldShowPermissionsPrompt()

            if isKeyboardReady && !storage.hasShownKeyboardReadyToast() {
                try? await Task.sleep(nanoseconds: 200_000_000)
                showKeyboardReadyToast = true
                storage.markKeyboardReadyToastAsShown()
            }
        }
    }

    private var mainView: some View {
        ZStack {
            // Background
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            NavigationStack {
                ScrollView {
                    VStack(spacing: 20) {
                        // Hero Header
                        heroHeader
                            .padding(.top, 8)

                        // Full Access Banner (when needed)
                        if shouldShowPermissionsPrompt {
                            fullAccessBanner
                        }

                        // Profiles Section
                        profilesSection

                        // Quick Stats
                        quickStatsRow
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                    .frame(maxWidth: horizontalSizeClass == .regular ? 600 : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: { showingSettings = true }) {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(.primary)
                        }
                    }
                }
                .sheet(isPresented: $showingSettings) {
                    SettingsView(
                        showCreateProfileFromDeepLink: $showCreateProfileFromDeepLink,
                        showProfilesFromDeepLink: $showProfilesFromDeepLink,
                        onSignOut: {}
                    )
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                }
                .sheet(isPresented: $showPaywallFromDeepLink) {
                    PaywallView(onPurchased: {
                        NotificationCenter.default.post(name: NSNotification.Name("CreditPurchaseCompleted"), object: nil)
                    })
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                }
                .sheet(isPresented: $showingCreateProfile) {
                    CreateProfileView(onProfileCreated: { _ in
                        Task { await loadProfiles() }
                        showingCreateProfile = false
                    })
                }
                .sheet(item: $editingProfile) { profile in
                    EditProfileView(profile: profile, onProfileUpdated: { _ in
                        Task { await loadProfiles() }
                        editingProfile = nil
                    })
                }
                .toast(isShowing: $showKeyboardReadyToast, message: "content.toast.keyboard_ready".localized, icon: "checkmark.circle.fill", duration: 3.0)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                    shouldShowPermissionsPrompt = permissionsChecker.shouldShowPermissionsPrompt()
                    Task { await loadProfiles() }
                }
                .onChange(of: isKeyboardReady) { newValue in
                    if newValue && !storage.hasShownKeyboardReadyToast() {
                        showKeyboardReadyToast = true
                        storage.markKeyboardReadyToastAsShown()
                    }
                }
                .onChange(of: showSettingsFromDeepLink) { newValue in
                    if newValue {
                        showingSettings = true
                        showSettingsFromDeepLink = false
                    }
                }
                .onChange(of: showCreateProfileFromDeepLink) { newValue in
                    if newValue {
                        showingCreateProfile = true
                        showCreateProfileFromDeepLink = false
                    }
                }
                .onChange(of: showProfilesFromDeepLink) { newValue in
                    if newValue {
                        showProfilesFromDeepLink = false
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

    // MARK: - Hero Header

    private var heroHeader: some View {
        VStack(spacing: 12) {
            // App Icon with subtle shadow
            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)

            VStack(spacing: 4) {
                Text("Instarep.ly")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)

                Text("content.app_subtitle".localized)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: - Full Access Banner

    private var fullAccessBanner: some View {
        Button(action: {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }) {
            HStack(spacing: 16) {
                // Animated icon container
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.orange.opacity(0.2), Color.orange.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 52, height: 52)

                    Image(systemName: "keyboard.badge.exclamationmark")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(.orange)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("permissions.required".localized)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)

                    Text("permissions.enable_message".localized)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                // CTA Button
                Text("Enable")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        LinearGradient(
                            colors: [Color.orange, Color.orange.opacity(0.85)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(Capsule())
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.orange.opacity(0.3), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Profiles Section

    private var profilesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Section Header
            HStack {
                Text("Profiles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)

                Spacer()

                Button(action: { showingCreateProfile = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("New")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.brandPrimary)
                }
            }
            .padding(.horizontal, 4)

            // Profiles Card
            VStack(spacing: 0) {
                if isLoadingProfiles && profiles.isEmpty {
                    // Skeleton loading
                    ForEach(0..<2, id: \.self) { index in
                        if index > 0 {
                            Divider()
                                .padding(.leading, 60)
                        }
                        profileSkeletonRow
                    }
                } else if profiles.isEmpty {
                    // Empty state
                    emptyProfilesState
                } else {
                    // Profile rows
                    ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
                        if index > 0 {
                            Divider()
                                .padding(.leading, 60)
                        }
                        profileRow(profile)
                    }
                }
            }
            .padding(4)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func profileRow(_ profile: UserProfile) -> some View {
        Button(action: { editingProfile = profile }) {
            HStack(spacing: 14) {
                // Profile avatar
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(colors: [.brandPrimary, .brandMedium], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .frame(width: 44, height: 44)

                    Text(String(profile.name.prefix(1)).uppercased())
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)

                    HStack(spacing: 4) {
                        Text(profile.preset.rawValue)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)

                        if let langCode = profile.language {
                            let language = AppLanguage.fromSystemCode(langCode)
                            Text("•")
                                .foregroundColor(.secondary)
                            Text(language.flag)
                                .font(.system(size: 12))
                        }
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(.tertiaryLabel))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var profileSkeletonRow: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(Color(.systemGray5))
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(.systemGray5))
                    .frame(width: 100, height: 14)

                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(.systemGray6))
                    .frame(width: 140, height: 12)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .shimmering()
    }

    private var emptyProfilesState: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.crop.rectangle.stack")
                .font(.system(size: 32))
                .foregroundColor(.secondary)

            Text("No profiles yet")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.secondary)

            Button(action: { showingCreateProfile = true }) {
                Text("Create Your First Profile")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.brandPrimary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    // MARK: - Quick Stats Row

    private var quickStatsRow: some View {
        HStack(spacing: 12) {
            // Replies generated stat
            statCard(
                value: "\(storage.getUsageCount())",
                label: "Replies",
                icon: "text.bubble.fill",
                color: .brandPrimary
            )

            // Profiles count stat
            statCard(
                value: "\(profiles.count)",
                label: "Profiles",
                icon: "person.2.fill",
                color: .brandMedium
            )
        }
    }

    private func statCard(value: String, label: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.12))
                    .frame(width: 40, height: 40)

                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)

                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Data Loading

    private func loadProfiles() async {
        isLoadingProfiles = true
        do {
            let fetchedProfiles = try await profileService.fetchProfiles()
            await MainActor.run {
                profiles = fetchedProfiles
                storage.cacheProfiles(fetchedProfiles)
                isLoadingProfiles = false
            }
        } catch {
            await MainActor.run {
                isLoadingProfiles = false
            }
        }
    }
}

// MARK: - Shimmer Effect

struct ShimmerModifier: ViewModifier {
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .overlay(
                GeometryReader { geometry in
                    LinearGradient(
                        gradient: Gradient(colors: [
                            .clear,
                            Color.white.opacity(0.4),
                            .clear
                        ]),
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geometry.size.width * 2)
                    .offset(x: -geometry.size.width + (geometry.size.width * 2 * phase))
                }
            )
            .clipped()
            .onAppear {
                withAnimation(
                    Animation.linear(duration: 1.5)
                        .repeatForever(autoreverses: false)
                ) {
                    phase = 1
                }
            }
    }
}

extension View {
    func shimmering() -> some View {
        modifier(ShimmerModifier())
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
