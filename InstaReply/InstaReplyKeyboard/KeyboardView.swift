//
//  KeyboardView.swift
//  InstaReplyKeyboard
//
//  SwiftUI view for the custom keyboard
//

import SwiftUI
import UIKit
import os.log

private let logger = Logger(subsystem: "com.isotech.InstaReply.keyboard", category: "ProfilePicker")

struct KeyboardView: View {
    weak var controller: KeyboardViewController?

    @State private var commentText = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var showSuccess = false
    @State private var userStats: UserUsageStats?
    @State private var showLanguagePicker = false
    @State private var selectedLanguage: AppLanguage = .english
    @State private var languageRefreshID = UUID()
    @State private var showProfilePicker = false
    @State private var profiles: [UserProfile] = []
    @State private var selectedProfile: UserProfile?
    @State private var isLoadingProfiles = false

    // Cache management for stats
    @State private var lastStatsFetchTime: Date?
    private let statsCacheValidityDuration: TimeInterval = 180 // 3 minutes
    @State private var isFetchingStats = false // Request deduplication flag

    // Cache management for profiles
    @State private var lastProfilesFetchTime: Date?
    private let profilesCacheValidityDuration: TimeInterval = 180 // 3 minutes
    @State private var isFetchingProfiles = false // Request deduplication flag

    // Task management for cancellation
    @State private var backgroundTasks: [Task<Void, Never>] = []

    @Environment(\.openURL) private var openURL

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared

    var body: some View {
        VStack(spacing: 0) {
            // Top Bar
            HStack(spacing: 12) {
                // App Branding
                HStack(spacing: 4) {
                    Image("KeyboardIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 14, height: 14)

                    Text("Instarep.ly")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                }

                Spacer()

                // Credit Counter with Buy Credits Button (fixed width to prevent layout shift)
                Group {
                    if let stats = userStats {
                        Button(action: {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            if let url = URL(string: "instarep://premium") {
                                openURL(url)
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "crown.fill")
                                    .font(.system(size: 10))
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

                                Text("\(stats.totalCreditsAvailable)")
                                    .font(.system(size: 11))
                                    .foregroundColor(stats.creditBalance > 0 ? .brandPrimary : .secondary)
                                    .monospacedDigit()
                            }
                            .frame(height: 32)
                            .contentShape(Rectangle())
                        }
                        .transition(.identity)
                    } else {
                        // Buy Credits Button (shown when stats aren't available)
                        Button(action: {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            if let url = URL(string: "instarep://premium") {
                                openURL(url)
                            }
                        }) {
                            Image(systemName: "crown.fill")
                                .font(.caption)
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
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .transition(.identity)
                    }
                }
                .frame(minWidth: 32)

                // Profile Selector Button
                Button(action: {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    // Close language picker if it's open
                    if showLanguagePicker {
                        showLanguagePicker = false
                    }
                    showProfilePicker.toggle()
                }) {
                    Image(systemName: "person.crop.rectangle")
                        .font(.caption)
                        .foregroundColor(showProfilePicker ? .blue : .secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .id("profile-button")

                // Language Selector Button
                Button(action: {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    // Close profile picker if it's open
                    if showProfilePicker {
                        showProfilePicker = false
                    }
                    showLanguagePicker.toggle()
                }) {
                    Image(systemName: "globe")
                        .font(.caption)
                        .foregroundColor(showLanguagePicker ? .blue : .secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .id("language-button")

                // Settings Button
                Button(action: {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if let url = URL(string: "instarep://settings") {
                        openURL(url)
                    }
                }) {
                    Image(systemName: "gearshape.fill")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .id("settings-button")

                Button(action: {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    controller?.switchToNextKeyboard()
                }) {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .id("keyboard-switch-button")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            // Main Content
            if !openAI.isAPIKeyRequired && !storage.hasAuthToken() {
                // Backend mode requires authentication
                NotAuthenticatedView()
                    .onAppear {
                        print("⚠️  Keyboard: Not authenticated - showing NotAuthenticatedView")
                        print("   isAPIKeyRequired: \(openAI.isAPIKeyRequired)")
                        print("   hasAuthToken: \(storage.hasAuthToken())")
                    }
            } else if openAI.isAPIKeyRequired && !storage.hasAPIKey() {
                // Direct mode requires API key
                NoAPIKeyView()
                    .onAppear {
                        print("⚠️  Keyboard: No API key - showing NoAPIKeyView")
                    }
            } else {
                MainKeyboardView(
                    commentText: $commentText,
                    isGenerating: $isGenerating,
                    errorMessage: $errorMessage,
                    showSuccess: $showSuccess,
                    selectedProfile: $selectedProfile,
                    controller: controller,
                    onStatsChanged: {
                        Task {
                            await fetchUserStatsAsync()
                        }
                    }
                )
                .onAppear {
                    print("✅ Keyboard: Authenticated - showing MainKeyboardView")
                    print("   isAPIKeyRequired: \(openAI.isAPIKeyRequired)")
                    print("   hasAuthToken: \(storage.hasAuthToken())")
                }
            }
        }
        .background(Color.clear)
        .overlay(
            // Pickers Overlay
            Group {
                if showLanguagePicker {
                    ZStack {
                        // Transparent background for tap gesture
                        Color.clear
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation {
                                    showLanguagePicker = false
                                }
                            }

                        // Language Picker
                        VStack {
                            LanguagePickerView(
                                selectedLanguage: $selectedLanguage,
                                showPicker: $showLanguagePicker,
                                onLanguageSelected: { language in
                                    withAnimation {
                                        selectedLanguage = language
                                        storage.saveSelectedLanguage(language.rawValue)

                                        // Update Bundle language for localized strings
                                        Bundle.setLanguage(language.code)

                                        // Force view refresh by changing ID
                                        languageRefreshID = UUID()

                                        showLanguagePicker = false
                                    }
                                }
                            )
                            .padding(.top, 50) // Position below the top bar

                            Spacer()
                        }
                    }
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: showLanguagePicker)
                } else if showProfilePicker {
                    ZStack {
                        // Transparent background for tap gesture
                        Color.clear
                            .ignoresSafeArea()
                            .onTapGesture {
                                logger.info("🎯 Background tapped - closing modal")
                                withAnimation {
                                    showProfilePicker = false
                                }
                            }

                        // Profile Picker
                        VStack {
                            ProfilePickerView(
                                profiles: profiles,
                                selectedProfile: $selectedProfile,
                                showPicker: $showProfilePicker,
                                isLoading: isLoadingProfiles,
                                onProfileSelected: { [weak storage] profile in
                                    logger.info("🎯 Profile selected: \(profile.name)")
                                    let startTime = Date()

                                    // Close modal immediately for instant feedback
                                    withAnimation {
                                        showProfilePicker = false
                                    }

                                    // Sync with backend first to get authoritative state
                                    let syncTask = Task { @MainActor in
                                        let syncStart = Date()
                                        logger.info("🎯 Starting background sync...")
                                        do {
                                            let updatedProfile = try await ProfileService.shared.setDefaultProfile(profileId: profile.id)

                                            // Check if task was cancelled
                                            guard !Task.isCancelled else {
                                                logger.info("🎯 Background sync cancelled")
                                                return
                                            }

                                            let syncDuration = Date().timeIntervalSince(syncStart) * 1000
                                            logger.info("🎯 Backend sync completed in \(String(format: "%.2f", syncDuration))ms")

                                            // Single batched UI update after network call
                                            logger.info("🎯 Applying server response...")

                                            // Batch all state updates together
                                            selectedProfile = updatedProfile
                                            storage?.saveActiveProfileId(updatedProfile.id)

                                            // Efficiently update profiles using firstIndex
                                            if let currentIndex = profiles.firstIndex(where: { $0.isDefault }) {
                                                profiles[currentIndex].isDefault = false
                                            }
                                            if let newIndex = profiles.firstIndex(where: { $0.id == updatedProfile.id }) {
                                                profiles[newIndex] = updatedProfile
                                            }

                                            // Single cache write after all updates
                                            storage?.cacheProfiles(profiles)

                                            let duration = Date().timeIntervalSince(startTime) * 1000
                                            logger.info("🎯 Update completed in \(String(format: "%.2f", duration))ms")
                                        } catch {
                                            let syncDuration = Date().timeIntervalSince(syncStart) * 1000
                                            logger.error("❌ Failed to sync with backend after \(String(format: "%.2f", syncDuration))ms: \(error)")
                                        }
                                    }

                                    // Track task for cancellation
                                    backgroundTasks.append(syncTask)
                                },
                                onProfileDeselected: {
                                    logger.info("🎯 Profile deselected")
                                    withAnimation {
                                        // Batch all state updates together
                                        selectedProfile = nil
                                        storage.clearActiveProfileId()

                                        // Efficiently clear isDefault flag using firstIndex
                                        if let defaultIndex = profiles.firstIndex(where: { $0.isDefault }) {
                                            profiles[defaultIndex].isDefault = false
                                        }
                                        storage.cacheProfiles(profiles)
                                        logger.info("🎯 Cleared isDefault flag")

                                        showProfilePicker = false
                                    }

                                    // TODO: Sync with backend to clear default profile
                                    // Currently no backend endpoint exists for clearing defaults
                                }
                            )
                            .padding(.top, 50) // Position below the top bar

                            Spacer()
                        }
                    }
                    .onAppear {
                        logger.info("🎯 Modal appeared on screen")
                    }
                    .onDisappear {
                        logger.info("🎯 Modal disappeared from screen")
                    }
                }
            }
        )
        .id(languageRefreshID) // Force view refresh when language changes
        .task {
            // Fire-and-forget initialization to avoid blocking keyboard appearance
            // The keyboard UI will render immediately while data loads in background

            // Load language synchronously (very fast, no I/O)
            loadSelectedLanguage()

            // Start background tasks without awaiting them
            let task1 = Task(priority: .userInitiated) {
                await loadCachedProfiles()
            }

            let task2 = Task(priority: .utility) {
                await fetchUserStatsAsync()
            }

            let task3 = Task(priority: .utility) {
                await loadProfilesAsync()
            }

            // Track tasks for cancellation
            backgroundTasks.append(task1)
            backgroundTasks.append(task2)
            backgroundTasks.append(task3)
        }
        .onDisappear {
            // Cancel all background tasks when view disappears
            print("⌨️ KeyboardView: Cancelling \(backgroundTasks.count) background tasks")
            backgroundTasks.forEach { $0.cancel() }
            backgroundTasks.removeAll()
        }
    }

    private func loadSelectedLanguage() {
        if let savedLanguage = storage.getSelectedLanguage(),
           let language = AppLanguage(rawValue: savedLanguage) {
            selectedLanguage = language
            // Set Bundle language on load
            Bundle.setLanguage(language.code)
            print("🌐 Loaded language: \(language.rawValue) (code: \(language.code))")
        } else {
            // Default to English
            Bundle.setLanguage("en")
            print("🌐 No saved language, defaulting to English")
        }
    }

    private func fetchUserStatsAsync() async {
        // Only fetch stats if using backend mode and authenticated
        guard !openAI.isAPIKeyRequired, storage.hasAuthToken() else {
            return
        }

        // Check cache validity
        if let lastFetch = lastStatsFetchTime,
           Date().timeIntervalSince(lastFetch) < statsCacheValidityDuration,
           userStats != nil {
            #if DEBUG
            print("⌨️ KeyboardView: Using cached stats (age: \(String(format: "%.1f", Date().timeIntervalSince(lastFetch)))s)")
            #endif
            return
        }

        // Request deduplication: avoid multiple concurrent fetches
        guard !isFetchingStats else {
            #if DEBUG
            print("⌨️ KeyboardView: Stats fetch already in progress, skipping...")
            #endif
            return
        }

        // CHECK FULL ACCESS FIRST!
        // iOS keyboard extensions cannot make network requests without Full Access enabled
        guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
            print("[Stats] Cannot fetch: Full Access not enabled")
            await MainActor.run {
                userStats = nil
            }
            return
        }

        isFetchingStats = true

        do {
            // Get valid token (will refresh if expired)
            let token = try await TokenManager.shared.getValidToken()

            // Simple inline implementation to fetch stats
            let url = APIConfig.endpoint("/api/user-stats")
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await APIClient.shared.dataTask(for: request, retries: 3)

            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                print("Failed to fetch user stats: HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
                isFetchingStats = false
                return
            }

            // The API returns {"usage": {...}}
            struct UserStatsResponse: Codable {
                let usage: UserUsageStats
            }

            // Decode JSON on background thread to avoid blocking
            let statsResponse = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UserStatsResponse, Error>) in
                DispatchQueue.global(qos: .utility).async {
                    do {
                        let decoded = try JSONDecoder().decode(UserStatsResponse.self, from: data)
                        continuation.resume(returning: decoded)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }

            await MainActor.run {
                userStats = statsResponse.usage
                lastStatsFetchTime = Date()
                isFetchingStats = false
            }
        } catch {
            print("Failed to fetch user stats in keyboard: \(error)")
            isFetchingStats = false
            // Don't show error to user, just silently fail
        }
    }

    private func loadCachedProfiles() async {
        // Load cached profiles for immediate display (async to avoid blocking)
        if let cachedProfiles = await storage.getCachedProfiles() {
            await MainActor.run {
                profiles = cachedProfiles
                print("✅ Loaded \(cachedProfiles.count) cached profiles")

                // Load active profile
                if let activeProfileId = storage.getActiveProfileId() {
                    // Check for explicit deselection sentinel
                    if activeProfileId == "NONE" {
                        selectedProfile = nil
                        print("✅ User explicitly deselected profile")
                    } else if let activeProfile = cachedProfiles.first(where: { $0.id == activeProfileId }) {
                        selectedProfile = activeProfile
                        print("✅ Loaded active profile: \(activeProfile.name)")
                    }
                } else if let defaultProfile = cachedProfiles.first(where: { $0.isDefault }) {
                    // Only auto-select default if user hasn't explicitly deselected
                    selectedProfile = defaultProfile
                    storage.saveActiveProfileId(defaultProfile.id)
                    print("✅ Set default profile as active: \(defaultProfile.name)")
                }
            }
        } else {
            print("⚠️ No cached profiles found")
        }
    }

    private func loadProfilesAsync() async {
        // Fetch fresh profiles from backend if authenticated and has full access
        guard !openAI.isAPIKeyRequired, storage.hasAuthToken() else {
            print("⚠️ Keyboard: Cannot fetch profiles - not in backend mode or not authenticated")
            return
        }

        // Check cache validity
        if let lastFetch = lastProfilesFetchTime,
           Date().timeIntervalSince(lastFetch) < profilesCacheValidityDuration,
           !profiles.isEmpty {
            #if DEBUG
            print("⌨️ KeyboardView: Using cached profiles (age: \(String(format: "%.1f", Date().timeIntervalSince(lastFetch)))s)")
            #endif
            return
        }

        // Request deduplication: avoid multiple concurrent fetches
        guard !isFetchingProfiles else {
            #if DEBUG
            print("⌨️ KeyboardView: Profile fetch already in progress, skipping...")
            #endif
            return
        }

        guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
            print("⚠️ Keyboard: Cannot fetch profiles - Full Access not enabled")
            return
        }

        isFetchingProfiles = true

        // Only show loading state if we don't have cached profiles
        await MainActor.run {
            if profiles.isEmpty {
                isLoadingProfiles = true
            }
        }

        do {
            print("📡 Keyboard: Fetching profiles from backend...")
            let fetchedProfiles = try await ProfileService.shared.fetchProfiles()
            print("✅ Keyboard: Fetched \(fetchedProfiles.count) profiles from backend")

            // Cache the profiles
            storage.cacheProfiles(fetchedProfiles)

            await MainActor.run {
                profiles = fetchedProfiles
                lastProfilesFetchTime = Date()
                isLoadingProfiles = false
                isFetchingProfiles = false

                // Update selected profile if needed
                if let activeProfileId = storage.getActiveProfileId() {
                    // Check for explicit deselection sentinel
                    if activeProfileId == "NONE" {
                        selectedProfile = nil
                        print("✅ Keyboard: User explicitly deselected profile (persisted)")
                    } else if let activeProfile = fetchedProfiles.first(where: { $0.id == activeProfileId }) {
                        selectedProfile = activeProfile
                        print("✅ Keyboard: Updated active profile: \(activeProfile.name)")
                    }
                } else if let defaultProfile = fetchedProfiles.first(where: { $0.isDefault }) {
                    // Only auto-select default if user hasn't explicitly deselected
                    selectedProfile = defaultProfile
                    storage.saveActiveProfileId(defaultProfile.id)
                    print("✅ Keyboard: Set default profile as active: \(defaultProfile.name)")
                }
            }
        } catch {
            print("❌ Keyboard: Failed to fetch profiles: \(error)")
            await MainActor.run {
                isLoadingProfiles = false
                isFetchingProfiles = false
            }
            // Continue using cached profiles on error
        }
    }
}

// MARK: - Main Keyboard View

struct MainKeyboardView: View {
    @Binding var commentText: String
    @Binding var isGenerating: Bool
    @Binding var errorMessage: String?
    @Binding var showSuccess: Bool
    @Binding var selectedProfile: UserProfile?
    @State private var showInsufficientCreditsError = false
    @State private var commentTextDebounceTask: Task<Void, Never>?
    @State private var delayedTasks: [Task<Void, Never>] = []

    weak var controller: KeyboardViewController?
    var onStatsChanged: (() -> Void)?

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared
    private let permissionsChecker = KeyboardPermissionsChecker.shared

    // Debug states (hidden by default)
    @State private var debugStatus: String = "Ready"
    @State private var clipboardPreview: String = ""
    @State private var showDebug: Bool = false
    @State private var hasGeneratedReply: Bool = false

    var body: some View {
        VStack(spacing: 12) {
            // Full Access Banner (if not enabled)
            if !permissionsChecker.hasFullAccess() {
                FullAccessBanner()
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Debug Panel (hidden by default, long-press title to show)
            if showDebug {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("DEBUG")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundColor(.brandLight)

                        Spacer()

                        Button(action: {
                            showDebug = false
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }

                    Text("Status: \(debugStatus)")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    if !clipboardPreview.isEmpty {
                        Text("Clipboard: \(clipboardPreview.prefix(50))...")
                            .font(.caption2)
                            .foregroundColor(.brandMedium)
                    }

                    let settings = storage.getSettings()
                    Text("Auto-generate: \(settings.autoGenerateOnPaste ? "ON" : "OFF")")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(8)
                .background(Color.brandLight.opacity(0.2))
                .cornerRadius(12)
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }

            // Comment Input Area
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    // "Comment to Reply To:" header
                    Text("Comment to Reply To:")
                        .font(.caption)
                        .foregroundColor(.primary)

                    Spacer()

                    // Profile Name (right aligned)
                    if let profile = selectedProfile {
                        Text(profile.name)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    if !commentText.isEmpty {
                        Button(action: {
                            commentText = ""
                            errorMessage = nil
                            debugStatus = "Cleared"
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                TextEditor(text: $commentText)
                    .frame(height: 60)
                    .padding(8)
                    .background(Color(.systemBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color(.systemGray5), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .onChange(of: commentText) { _ in
                        // Cancel any existing debounce task
                        commentTextDebounceTask?.cancel()

                        // Create a new debounced task (300ms delay)
                        commentTextDebounceTask = Task {
                            try? await Task.sleep(nanoseconds: 300_000_000) // 300ms

                            // Check if task was cancelled
                            guard !Task.isCancelled else { return }

                            // Update state after debounce
                            await MainActor.run {
                                errorMessage = nil
                                showSuccess = false
                                hasGeneratedReply = false
                                showInsufficientCreditsError = false
                            }
                        }
                    }

                // Paste Button
                Button(action: pasteFromClipboard) {
                    Label("keyboard.paste_button".localized, systemImage: "doc.on.clipboard")
                        .font(.caption)
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(.systemGray4))
                        .foregroundColor(.primary)
                        .cornerRadius(12)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            // Action Buttons
            HStack(spacing: 12) {
                // Generate Button
                Button(action: generateReply) {
                    HStack {
                        if isGenerating {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text(isGenerating ? "keyboard.generating".localized : "keyboard.generate_button".localized)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(commentText.isEmpty || isGenerating ? Color.gray : Color.brandPrimary)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(commentText.isEmpty || isGenerating)

                // Regenerate Button
                Button(action: regenerateReply) {
                    Image(systemName: "arrow.circlepath")
                        .frame(width: 44, height: 44)
                        .background(hasGeneratedReply && !isGenerating ? Color.brandPrimary : Color.gray)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
                .disabled(!hasGeneratedReply || isGenerating)

                // Backspace Button
                Button(action: {
                    controller?.deleteBackward()
                }) {
                    Image(systemName: "delete.left")
                        .font(.system(size: 20))
                        .frame(width: 44, height: 44)
                        .background(Color(.systemGray4))
                        .foregroundColor(.primary)
                        .cornerRadius(12)
                }
            }
            .padding(.horizontal, 12)

            Spacer(minLength: 8)
        }
        .overlay(
            // Overlays (don't affect layout)
            Group {
                // Success Toast
                if showSuccess {
                    VStack {
                        Spacer()
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.white)
                            Text("keyboard.success_message".localized)
                                .font(.caption)
                                .foregroundColor(.white)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 16)
                        .background(Color.brandMedium.opacity(0.95))
                        .cornerRadius(20)
                        .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
                        .padding(.bottom, 16)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.spring(response: 0.3), value: showSuccess)
                }

                // Error Toast
                if let error = errorMessage {
                    VStack {
                        Spacer()
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.white)
                                .font(.caption)
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.white)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 16)
                        .background(Color.brandError.opacity(0.95))
                        .cornerRadius(20)
                        .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
                        .padding(.bottom, 16)
                        .padding(.horizontal, 16)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.spring(response: 0.3), value: errorMessage != nil)
                }

                // Insufficient Credits Modal
                if showInsufficientCreditsError {
                    ZStack {
                        // Dimmed background
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation {
                                    showInsufficientCreditsError = false
                                }
                            }

                        // Insufficient Credits Modal
                        InsufficientCreditsModal(
                            controller: controller,
                            showModal: $showInsufficientCreditsError
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: showInsufficientCreditsError)
                }
            }
        )
        .onDisappear {
            // Cancel all delayed tasks when view disappears
            print("⌨️ MainKeyboardView: Cancelling \(delayedTasks.count) delayed tasks")
            delayedTasks.forEach { $0.cancel() }
            delayedTasks.removeAll()

            // Cancel debounce task
            commentTextDebounceTask?.cancel()
        }
    }

    private func pasteFromClipboard() {
        debugStatus = "Pasting from clipboard..."

        // Note: Keyboard extensions have restricted pasteboard access unless
        // "Allow Full Access" is enabled in Settings > Keyboard
        guard UIPasteboard.general.hasStrings,
              let clipboardText = UIPasteboard.general.string,
              !clipboardText.isEmpty else {
            debugStatus = "Clipboard empty or access restricted"
            return
        }

        // Paste the text
        commentText = clipboardText
        clipboardPreview = clipboardText
        debugStatus = "Pasted \(clipboardText.count) chars"

        // Check if auto-generate is enabled
        let settings = storage.getSettings()
        if settings.autoGenerateOnPaste {
            debugStatus = "Auto-generate enabled, starting generation..."
            // Auto-generate reply after a brief delay to allow UI to update
            let autoGenerateTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000) // 0.3 seconds

                // Check if task was cancelled
                guard !Task.isCancelled else {
                    debugStatus = "Auto-generate cancelled"
                    return
                }

                generateReply()
            }

            // Track task for cancellation
            delayedTasks.append(autoGenerateTask)
        }
    }

    private func generateReply() {
        guard !commentText.isEmpty else {
            debugStatus = "❌ Cannot generate: comment text is empty"
            return
        }

        // Check consent before generating
        guard storage.hasDataProcessingConsent() else {
            errorMessage = "keyboard.consent_error".localized
            return
        }

        debugStatus = "🚀 Generating reply..."
        errorMessage = nil
        showSuccess = false
        showInsufficientCreditsError = false
        isGenerating = true

        Task {
            do {
                debugStatus = "📡 Calling OpenAI API..."
                let reply = try await openAI.generateReply(for: commentText)

                await MainActor.run {
                    debugStatus = "✓ Got reply! Inserting..."

                    // Insert the reply into the text field
                    controller?.insertText(reply)

                    // Show success and mark as generated
                    showSuccess = true
                    hasGeneratedReply = true
                    isGenerating = false
                    debugStatus = "✅ Success! Reply inserted"

                    // Refresh user stats after successful generation
                    onStatsChanged?()

                    // Hide success message after short delay
                    let hideSuccessTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000) // 1.5 seconds

                        // Check if task was cancelled
                        guard !Task.isCancelled else { return }

                        showSuccess = false
                    }

                    // Track task for cancellation
                    delayedTasks.append(hideSuccessTask)
                }
            } catch {
                await MainActor.run {
                    // Check if this is an insufficient credits error
                    if let instaReplyError = error as? InstaReplyError,
                       case .insufficientCredits = instaReplyError {
                        showInsufficientCreditsError = true
                        errorMessage = nil
                        debugStatus = "❌ Insufficient credits"
                    } else {
                        errorMessage = error.localizedDescription
                        showInsufficientCreditsError = false
                        debugStatus = "❌ Error: \(error.localizedDescription)"
                    }
                    isGenerating = false
                }
            }
        }
    }

    private func regenerateReply() {
        debugStatus = "🔄 Regenerating reply..."

        // Check if we should clear the text field based on settings
        let settings = storage.getSettings()
        if settings.replaceEntireInputOnRegenerate {
            // Clear the text field first
            controller?.clearText()
        }

        // Then generate a new reply
        generateReply()
    }
}

// MARK: - Full Access Banner

struct FullAccessBanner: View {
    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.orange)

                VStack(alignment: .leading, spacing: 6) {
                    Text("keyboard.full_access.title".localized)
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    Text("keyboard.full_access.subtitle".localized)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Image(systemName: "chart.bar")
                                .font(.caption2)
                            Text("keyboard.full_access.feature1".localized)
                                .font(.caption2)
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.caption2)
                            Text("keyboard.full_access.feature2".localized)
                                .font(.caption2)
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.caption2)
                            Text("keyboard.full_access.feature3".localized)
                                .font(.caption2)
                        }
                    }
                    .foregroundColor(.secondary)
                    .padding(.top, 2)

                    Text("keyboard.full_access.instructions".localized)
                        .font(.caption2)
                        .foregroundColor(.brandPrimary)
                        .padding(.top, 4)
                }

                Spacer()
            }
            .padding(12)
            .background(Color.orange.opacity(0.1))
            .cornerRadius(12)
        }
    }
}

// MARK: - No API Key View

struct NoAPIKeyView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "key.fill")
                .font(.system(size: 40))
                .foregroundColor(.brandLight)

            VStack(spacing: 8) {
                Text("keyboard.no_api_key.title".localized)
                    .font(.headline)

                Text("keyboard.no_api_key.message".localized)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Language Picker View

struct LanguagePickerView: View {
    @Binding var selectedLanguage: AppLanguage
    @Binding var showPicker: Bool
    let onLanguageSelected: (AppLanguage) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Select Language")
                    .font(.headline)
                Spacer()
                Button(action: {
                    showPicker = false
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                }
            }
            .padding()

            Divider()

            // Language List
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(AppLanguage.allCases) { language in
                        Button(action: {
                            print("🌐 Language selected: \(language.rawValue)")
                            onLanguageSelected(language)
                        }) {
                            HStack(spacing: 12) {
                                Text(language.flag)
                                    .font(.system(size: 24))

                                Text(language.rawValue)
                                    .font(.body)
                                    .foregroundColor(.primary)

                                Spacer()

                                if selectedLanguage == language {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.brandPrimary)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                selectedLanguage == language
                                    ? Color.brandPrimary.opacity(0.1)
                                    : Color(.systemBackground)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if language != AppLanguage.allCases.last {
                            Divider()
                                .padding(.leading, 60)
                        }
                    }
                }
            }
            .frame(maxHeight: 200)
        }
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 2)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

// MARK: - Insufficient Credits Modal

struct InsufficientCreditsModal: View {
    weak var controller: KeyboardViewController?
    @Binding var showModal: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { geometry in
            let horizontalPadding: CGFloat = min(12, geometry.size.width * 0.035)
            let iconSize: CGFloat = min(32, geometry.size.width * 0.08)
            let buttonPadding: CGFloat = min(10, geometry.size.width * 0.025)

            VStack(spacing: 0) {
                // Header with close button
                HStack {
                    Text("Out of Credits")
                        .font(.footnote)
                        .fontWeight(.semibold)
                        .foregroundColor(.primary)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)

                    Spacer()

                    Button(action: {
                        showModal = false
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 8)

                Divider()

                // Content
                VStack(spacing: 8) {
                    // Icon
                    Image(systemName: "creditcard.fill")
                        .font(.system(size: iconSize))
                        .foregroundColor(.orange)
                        .padding(.top, 6)

                    // Message
                    VStack(spacing: 4) {
                        Text("You've used all your free credits for today")
                            .font(.caption)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.7)
                            .lineLimit(2)

                        Text("Free credits reset daily at midnight UTC")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, horizontalPadding)

                    // CTA Button
                    Button(action: openPaywall) {
                        HStack(spacing: 4) {
                            Image(systemName: "cart.fill")
                                .font(.system(size: 12))
                            Text("Buy Credits")
                                .fontWeight(.semibold)
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, buttonPadding)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.bottom, 8)
                }
                .background(Color(.systemBackground))
            }
            .background(Color(.systemBackground))
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 2)
        }
    }

    private func openPaywall() {
        // Open the main app's paywall using deep link
        if let url = URL(string: "instarep://premium") {
            openURL(url)
        }
    }
}

// MARK: - Profile Picker View

struct ProfilePickerView: View {
    let profiles: [UserProfile]
    @Binding var selectedProfile: UserProfile?
    @Binding var showPicker: Bool
    let isLoading: Bool
    let onProfileSelected: (UserProfile) -> Void
    let onProfileDeselected: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        let _ = logger.info("🎯 ProfilePickerView body rendering - profiles: \(profiles.count), isLoading: \(isLoading)")
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Select Profile")
                    .font(.headline)
                Spacer()
                Button(action: {
                    // Navigate to create profile in settings
                    if let url = URL(string: "instarep://settings/profiles/new") {
                        openURL(url)
                    }
                    showPicker = false
                }) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                }
                Button(action: {
                    showPicker = false
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(Color(.systemBackground))

            Divider()

            // Profiles List
            if isLoading && profiles.isEmpty {
                // Show skeleton loaders while loading
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { _ in
                        ProfileSkeletonRow()
                        Divider()
                    }
                }
                .padding(.vertical, 8)
            } else if profiles.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "person.crop.rectangle.stack")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)

                    Text("No Profiles")
                        .font(.headline)

                    Text("Create profiles in the main app")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)

                    Button(action: {
                        if let url = URL(string: "instarep://settings") {
                            openURL(url)
                        }
                    }) {
                        Text("Open Settings")
                            .font(.caption)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.brandPrimary)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                    }
                }
                .padding()
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(profiles) { profile in
                            Button(action: {
                                // Toggle off if clicking already selected profile
                                if selectedProfile?.id == profile.id {
                                    onProfileDeselected()
                                } else {
                                    onProfileSelected(profile)
                                }
                            }) {
                                HStack(spacing: 12) {
                                    Image(systemName: profile.preset.icon)
                                        .foregroundColor(.brandPrimary)
                                        .frame(width: 24)

                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(profile.name)
                                                .font(.body)
                                                .foregroundColor(.primary)
                                            if profile.isDefault {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundColor(.green)
                                            }
                                        }

                                        Text(profile.preset.rawValue)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }

                                    Spacer()

                                    if selectedProfile?.id == profile.id {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(.brandPrimary)
                                            .fontWeight(.semibold)
                                    }
                                }
                                .padding()
                                .background(
                                    selectedProfile?.id == profile.id ?
                                    Color.brandPrimary.opacity(0.1) : Color.clear
                                )
                            }

                            Divider()
                        }
                    }
                }
                .background(Color(.systemBackground))
            }
        }
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 2)
        .frame(maxWidth: 400)
    }
}

#Preview {
    KeyboardView(controller: nil)
        .frame(height: 300)
}
