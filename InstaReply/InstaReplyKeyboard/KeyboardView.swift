//
//  KeyboardView.swift
//  InstaReplyKeyboard
//
//  SwiftUI view for the custom keyboard
//

import SwiftUI
import UIKit
import os.log

private let logger = Logger(subsystem: "com.isotech.InstaReply.keyboard", category: "Keyboard")

// MARK: - Haptic Feedback Helper

private func triggerHaptic(style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    let generator = UIImpactFeedbackGenerator(style: style)
    generator.impactOccurred()
}

struct KeyboardView: View {
    weak var controller: KeyboardViewController?

    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var showSuccess = false
    @State private var userStats: UserUsageStats?
    @State private var profiles: [UserProfile] = []
    @State private var selectedProfile: UserProfile?
    @State private var isLoadingProfiles = false
    @State private var showInsufficientCreditsError = false
    @State private var showSignInRequired = false
    @State private var showProfilePicker = false
    @State private var currentSuggestions: [String] = []

    // Cache management for stats
    @State private var lastStatsFetchTime: Date?
    private let statsCacheValidityDuration: TimeInterval = 180 // 3 minutes
    @State private var isFetchingStats = false

    // Cache management for profiles
    @State private var lastProfilesFetchTime: Date?
    private let profilesCacheValidityDuration: TimeInterval = 180 // 3 minutes
    @State private var isFetchingProfiles = false

    // Task management for cancellation
    @State private var backgroundTasks: [Task<Void, Never>] = []

    @Environment(\.openURL) private var openURL

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared

    var body: some View {
        VStack(spacing: 0) {
            // Compact Toolbar
            CompactToolbarView(
                selectedProfile: selectedProfile,
                profiles: profiles,
                isGenerating: $isGenerating,
                showProfilePicker: $showProfilePicker,
                currentSuggestions: currentSuggestions,
                controller: controller,
                isAuthenticated: storage.hasAuthToken(),
                onProfileTap: {
                    // Open app to profile management
                    if let url = URL(string: "instarep://settings/profiles") {
                        openURL(url)
                    }
                },
                onGenerateTap: generateReplyFromClipboard,
                onSuggestionTap: { suggestion in
                    replaceCurrentWord(with: suggestion)
                    currentSuggestions = []
                },
                onAuthRequired: {
                    withAnimation {
                        showSignInRequired = true
                    }
                }
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.clear)

            // Native-style QWERTY Keyboard (always shown, even when not authenticated)
            QWERTYKeyboardView(
                controller: controller,
                currentSuggestions: $currentSuggestions
            )
        }
        .background(Color.clear)
        .overlay(
            // Overlays
            Group {
                // Success Toast
                if showSuccess {
                    VStack {
                        Spacer()
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.white)
                            Text("Reply inserted!")
                                .font(.caption)
                                .foregroundColor(.white)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 16)
                        .background(Color.green.opacity(0.95))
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
                        .background(Color.red.opacity(0.95))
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
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation {
                                    showInsufficientCreditsError = false
                                }
                            }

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

                // Sign In Required Modal
                if showSignInRequired {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation {
                                    showSignInRequired = false
                                }
                            }

                        SignInRequiredModal(
                            showModal: $showSignInRequired
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: showSignInRequired)
                }

                // Profile Picker Dropdown
                if showProfilePicker {
                    ProfilePickerView(
                        profiles: profiles,
                        selectedProfile: selectedProfile,
                        showPicker: $showProfilePicker,
                        onProfileSelected: { profile in
                            selectProfile(profile)
                        },
                        onManageProfiles: {
                            if let url = URL(string: "instarep://settings/profiles") {
                                openURL(url)
                            }
                        }
                    )
                }
            }
        )
        .task {
            // Load cached profiles immediately
            let task1 = Task(priority: .userInitiated) {
                await loadCachedProfiles()
            }

            let task2 = Task(priority: .utility) {
                await fetchUserStatsAsync()
            }

            let task3 = Task(priority: .utility) {
                await loadProfilesAsync()
            }

            backgroundTasks.append(task1)
            backgroundTasks.append(task2)
            backgroundTasks.append(task3)
        }
        .onDisappear {
            logger.info("Cancelling \(self.backgroundTasks.count) background tasks")
            backgroundTasks.forEach { $0.cancel() }
            backgroundTasks.removeAll()
        }
    }

    private func replaceCurrentWord(with suggestion: String) {
        guard let currentWord = getCurrentWord() else { return }

        // Delete the current word
        for _ in 0..<currentWord.count {
            controller?.deleteBackward()
        }

        // Insert the suggestion
        controller?.insertText(suggestion)
    }

    private func getCurrentWord() -> String? {
        guard let textBefore = controller?.textDocumentProxy.documentContextBeforeInput else {
            return nil
        }

        // Get the last word (split by spaces)
        let components = textBefore.components(separatedBy: CharacterSet.whitespacesAndNewlines)
        return components.last?.filter { $0.isLetter }
    }

    private func generateReplyFromClipboard() {
        // Check authentication first
        guard storage.hasAuthToken() else {
            withAnimation {
                showSignInRequired = true
            }
            return
        }

        // Check clipboard access
        guard UIPasteboard.general.hasStrings,
              let clipboardText = UIPasteboard.general.string,
              !clipboardText.isEmpty else {
            errorMessage = "Clipboard is empty"

            // Clear error after 2 seconds
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                errorMessage = nil
            }
            return
        }

        // Check consent
        guard storage.hasDataProcessingConsent() else {
            errorMessage = "Please accept data processing consent in app settings"
            return
        }

        errorMessage = nil
        showSuccess = false
        showInsufficientCreditsError = false
        isGenerating = true

        Task {
            do {
                logger.info("Generating reply from clipboard: \(clipboardText.prefix(50))...")
                let reply = try await openAI.generateReply(for: clipboardText)

                await MainActor.run {
                    // Insert the reply into the text field
                    controller?.insertText(reply)

                    // Show success
                    showSuccess = true
                    isGenerating = false

                    // Refresh stats
                    Task {
                        await fetchUserStatsAsync()
                    }

                    // Hide success message after 1.5 seconds
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        showSuccess = false
                    }
                }
            } catch {
                await MainActor.run {
                    // Check if this is an insufficient credits error
                    if let instaReplyError = error as? InstaReplyError,
                       case .insufficientCredits = instaReplyError {
                        showInsufficientCreditsError = true
                        errorMessage = nil
                    } else {
                        errorMessage = error.localizedDescription
                        showInsufficientCreditsError = false
                    }
                    isGenerating = false
                }
            }
        }
    }

    private func fetchUserStatsAsync() async {
        guard storage.hasAuthToken() else {
            return
        }

        // Check cache validity
        if let lastFetch = lastStatsFetchTime,
           Date().timeIntervalSince(lastFetch) < statsCacheValidityDuration,
           userStats != nil {
            return
        }

        // Request deduplication
        guard !isFetchingStats else {
            return
        }

        guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
            await MainActor.run {
                userStats = nil
            }
            return
        }

        isFetchingStats = true

        do {
            let token = try await TokenManager.shared.getValidToken()
            let url = APIConfig.endpoint("/api/user-stats")
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await APIClient.shared.dataTask(for: request, retries: 3)

            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                isFetchingStats = false
                return
            }

            struct UserStatsResponse: Codable {
                let usage: UserUsageStats
            }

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
            logger.error("Failed to fetch user stats: \(error)")
            isFetchingStats = false
        }
    }

    private func loadCachedProfiles() async {
        if let cachedProfiles = await storage.getCachedProfiles() {
            await MainActor.run {
                profiles = cachedProfiles
                logger.info("Loaded \(cachedProfiles.count) cached profiles")

                // Load active profile
                if let activeProfileId = storage.getActiveProfileId() {
                    if activeProfileId == "NONE" {
                        selectedProfile = nil
                    } else if let activeProfile = cachedProfiles.first(where: { $0.id == activeProfileId }) {
                        selectedProfile = activeProfile
                        logger.info("Loaded active profile: \(activeProfile.name)")
                    }
                } else if let defaultProfile = cachedProfiles.first(where: { $0.isDefault }) {
                    selectedProfile = defaultProfile
                    storage.saveActiveProfileId(defaultProfile.id)
                    logger.info("Set default profile as active: \(defaultProfile.name)")
                }
            }
        }
    }

    private func loadProfilesAsync() async {
        guard storage.hasAuthToken() else {
            return
        }

        // Check cache validity
        if let lastFetch = lastProfilesFetchTime,
           Date().timeIntervalSince(lastFetch) < profilesCacheValidityDuration,
           !profiles.isEmpty {
            return
        }

        guard !isFetchingProfiles else {
            return
        }

        guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
            return
        }

        isFetchingProfiles = true

        await MainActor.run {
            if profiles.isEmpty {
                isLoadingProfiles = true
            }
        }

        do {
            let fetchedProfiles = try await ProfileService.shared.fetchProfiles()
            logger.info("Fetched \(fetchedProfiles.count) profiles from backend")

            storage.cacheProfiles(fetchedProfiles)

            await MainActor.run {
                profiles = fetchedProfiles
                lastProfilesFetchTime = Date()
                isLoadingProfiles = false
                isFetchingProfiles = false

                // Update selected profile if needed
                if let activeProfileId = storage.getActiveProfileId() {
                    if activeProfileId == "NONE" {
                        selectedProfile = nil
                    } else if let activeProfile = fetchedProfiles.first(where: { $0.id == activeProfileId }) {
                        selectedProfile = activeProfile
                    }
                } else if let defaultProfile = fetchedProfiles.first(where: { $0.isDefault }) {
                    selectedProfile = defaultProfile
                    storage.saveActiveProfileId(defaultProfile.id)
                }
            }
        } catch {
            logger.error("Failed to fetch profiles: \(error)")
            await MainActor.run {
                isLoadingProfiles = false
                isFetchingProfiles = false
            }
        }
    }

    private func selectProfile(_ profile: UserProfile?) {
        triggerHaptic(style: .medium)

        if let profile = profile {
            selectedProfile = profile
            storage.saveActiveProfileId(profile.id)
            logger.info("Selected profile: \(profile.name)")
        } else {
            selectedProfile = nil
            storage.clearActiveProfileId()
            logger.info("Cleared profile selection")
        }

        withAnimation(.easeInOut(duration: 0.2)) {
            showProfilePicker = false
        }
    }
}

// MARK: - Profile Picker View

struct ProfilePickerView: View {
    let profiles: [UserProfile]
    let selectedProfile: UserProfile?
    @Binding var showPicker: Bool
    let onProfileSelected: (UserProfile?) -> Void
    let onManageProfiles: () -> Void

    var body: some View {
        ZStack {
            // Dismiss background
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showPicker = false
                    }
                }

            // Dropdown positioned at top
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    // Profile options
                    if profiles.isEmpty {
                        HStack {
                            Text("No profiles available")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    } else {
                        ForEach(profiles) { profile in
                            ProfilePickerRowView(
                                profile: profile,
                                isSelected: profile.id == selectedProfile?.id,
                                onTap: {
                                    onProfileSelected(profile)
                                }
                            )

                            if profile.id != profiles.last?.id {
                                Divider()
                                    .padding(.horizontal, 12)
                            }
                        }
                    }

                    Divider()
                        .padding(.top, 4)

                    // Manage Profiles button
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showPicker = false
                        }
                        onManageProfiles()
                    }) {
                        HStack {
                            Image(systemName: "gearshape")
                                .font(.system(size: 14))
                            Text("Manage Profiles")
                                .font(.system(size: 14, weight: .medium))
                            Spacer()
                            Image(systemName: "arrow.up.forward")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        .foregroundColor(.primary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
                .background(Color.keyboardLetterKey)
                .cornerRadius(12)
                .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
                .padding(.horizontal, 12)
                .padding(.top, 8)

                Spacer()
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
        .animation(.easeInOut(duration: 0.2), value: showPicker)
    }
}

struct ProfilePickerRowView: View {
    let profile: UserProfile
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                // Profile icon
                Image(systemName: profile.preset.icon)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(
                        LinearGradient(
                            colors: [Color.brandPrimary, Color.brandMedium],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)

                        if profile.isDefault {
                            Text("Default")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(.systemGray5))
                                .cornerRadius(4)
                        }
                    }

                    Text(profile.preset.rawValue.capitalized)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.brandPrimary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Compact Toolbar

struct CompactToolbarView: View {
    let selectedProfile: UserProfile?
    let profiles: [UserProfile]
    @Binding var isGenerating: Bool
    @Binding var showProfilePicker: Bool
    let currentSuggestions: [String]
    weak var controller: KeyboardViewController?
    let isAuthenticated: Bool
    let onProfileTap: () -> Void
    let onGenerateTap: () -> Void
    let onSuggestionTap: (String) -> Void
    let onAuthRequired: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Show suggestions OR profile selector (Left)
            if !currentSuggestions.isEmpty {
                // Suggestions
                HStack(spacing: 8) {
                    ForEach(currentSuggestions.prefix(3), id: \.self) { suggestion in
                        Button(action: {
                            triggerHaptic()
                            onSuggestionTap(suggestion)
                        }) {
                            Text(suggestion)
                                .font(.system(size: 14, weight: .regular))
                                .foregroundColor(.keyboardKeyText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.keyboardLetterKey)
                                .cornerRadius(6)
                                .shadow(color: .black.opacity(0.2), radius: 1, x: 0, y: 0.5)
                        }
                    }
                }
            } else {
                // Profile Selector with dropdown chevron
                Button(action: {
                    triggerHaptic()
                    // Require auth to access profile features
                    guard isAuthenticated else {
                        onAuthRequired()
                        return
                    }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showProfilePicker.toggle()
                    }
                }) {
                    HStack(spacing: 4) {
                        if let profile = selectedProfile {
                            Text(profile.name)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                        } else {
                            Text("Select Profile")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Image(systemName: showProfilePicker ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.keyboardLetterKey)
                    .cornerRadius(8)
                    .shadow(color: .black.opacity(0.15), radius: 1, x: 0, y: 0.5)
                }
            }

            Spacer()

            // Generate Button (Right)
            Button(action: onGenerateTap) {
                HStack(spacing: 6) {
                    if isGenerating {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(0.7)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14))
                    }
                    Text(isGenerating ? "Generating..." : "Generate")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    isGenerating ? Color.gray : Color.brandPrimary
                )
                .cornerRadius(20)
            }
            .disabled(isGenerating)
        }
    }
}

// MARK: - Keyboard Colors

extension Color {
    // Native iOS keyboard colors - adaptive for light/dark mode
    static let keyboardLetterKey = Color(UIColor { traitCollection in
        if traitCollection.userInterfaceStyle == .dark {
            return UIColor(red: 0.26, green: 0.26, blue: 0.28, alpha: 1.0) // Dark mode: #424246
        } else {
            return UIColor.white // Light mode: white keys
        }
    })

    static let keyboardSpecialKey = Color(UIColor { traitCollection in
        if traitCollection.userInterfaceStyle == .dark {
            return UIColor(red: 0.37, green: 0.37, blue: 0.39, alpha: 1.0) // Dark mode: #5E5E63
        } else {
            return UIColor(red: 0.68, green: 0.70, blue: 0.74, alpha: 1.0) // Light mode: #AEB3BD
        }
    })

    static let keyboardKeyText = Color(UIColor { traitCollection in
        if traitCollection.userInterfaceStyle == .dark {
            return UIColor.white
        } else {
            return UIColor.black
        }
    })

    static let keyboardBackground = Color(red: 0.11, green: 0.11, blue: 0.12) // Dark background
}

// MARK: - Keyboard Mode

enum KeyboardMode {
    case letters
    case numbers
    case symbols
}

// MARK: - QWERTY Keyboard

struct QWERTYKeyboardView: View {
    weak var controller: KeyboardViewController?
    @Binding var currentSuggestions: [String]
    @State private var isShifted = false
    @State private var isCapsLock = false
    @State private var keyboardMode: KeyboardMode = .letters

    private let textChecker = UITextChecker()

    private let keyRows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"]
    ]

    private let numberRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
        [".", ",", "?", "!", "'"]
    ]

    private let symbolRows: [[String]] = [
        ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
        ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"],
        [".", ",", "?", "!", "'"]
    ]

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch keyboardMode {
                case .letters:
                    lettersKeyboard
                case .numbers:
                    numbersKeyboard
                case .symbols:
                    symbolsKeyboard
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 3)
        }
        .background(Color.clear)
    }

    private func getCurrentWord() -> String? {
        guard let textBefore = controller?.textDocumentProxy.documentContextBeforeInput else {
            return nil
        }

        // Get the last word (split by spaces)
        let components = textBefore.components(separatedBy: CharacterSet.whitespacesAndNewlines)
        return components.last?.filter { $0.isLetter }
    }

    private func checkSpelling() {
        guard let currentWord = getCurrentWord(), currentWord.count > 2 else {
            currentSuggestions = []
            return
        }

        let range = NSRange(location: 0, length: currentWord.utf16.count)
        let misspelledRange = textChecker.rangeOfMisspelledWord(
            in: currentWord,
            range: range,
            startingAt: 0,
            wrap: false,
            language: "en"
        )

        if misspelledRange.location != NSNotFound {
            let guesses = textChecker.guesses(
                forWordRange: range,
                in: currentWord,
                language: "en"
            ) ?? []

            currentSuggestions = Array(guesses.prefix(3))
        } else {
            currentSuggestions = []
        }
    }

    // MARK: - Letters Keyboard Layout

    private var lettersKeyboard: some View {
        VStack(spacing: 8) {
            // Row 1
            HStack(spacing: 6) {
                ForEach(keyRows[0], id: \.self) { key in
                    KeyButton(
                        title: isShifted || isCapsLock ? key.uppercased() : key,
                        action: {
                            let text = isShifted || isCapsLock ? key.uppercased() : key
                            controller?.insertText(text)
                            if isShifted && !isCapsLock {
                                isShifted = false
                            }
                            // Check spelling after typing
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                checkSpelling()
                            }
                        }
                    )
                }
            }
            .padding(.horizontal, 3)

            // Row 2
            HStack(spacing: 6) {
                Spacer()
                    .frame(width: 15)
                ForEach(keyRows[1], id: \.self) { key in
                    KeyButton(
                        title: isShifted || isCapsLock ? key.uppercased() : key,
                        action: {
                            let text = isShifted || isCapsLock ? key.uppercased() : key
                            controller?.insertText(text)
                            if isShifted && !isCapsLock {
                                isShifted = false
                            }
                            // Check spelling after typing
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                checkSpelling()
                            }
                        }
                    )
                }
                Spacer()
                    .frame(width: 15)
            }
            .padding(.horizontal, 3)

            // Row 3
            HStack(spacing: 6) {
                // Shift Key
                Button(action: {
                    triggerHaptic(style: .medium)
                    if isShifted {
                        isCapsLock.toggle()
                        isShifted = false
                    } else {
                        isShifted = true
                    }
                }) {
                    Image(systemName: isCapsLock ? "capslock.fill" : (isShifted ? "shift.fill" : "shift"))
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                ForEach(keyRows[2], id: \.self) { key in
                    KeyButton(
                        title: isShifted || isCapsLock ? key.uppercased() : key,
                        action: {
                            let text = isShifted || isCapsLock ? key.uppercased() : key
                            controller?.insertText(text)
                            if isShifted && !isCapsLock {
                                isShifted = false
                            }
                            // Check spelling after typing
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                checkSpelling()
                            }
                        }
                    )
                }

                // Delete Key
                Button(action: {
                    triggerHaptic(style: .medium)
                    controller?.deleteBackward()
                    // Check spelling after deletion
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        checkSpelling()
                    }
                }) {
                    Image(systemName: "delete.left")
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
            }
            .padding(.horizontal, 3)

            // Row 4 - Bottom row
            HStack(spacing: 6) {
                // 123 Key
                Button(action: {
                    triggerHaptic()
                    keyboardMode = .numbers
                    // Clear suggestions when switching modes
                    currentSuggestions = []
                }) {
                    Text("123")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                // Space Bar (extended to fill emoji button space)
                Button(action: {
                    triggerHaptic()
                    controller?.insertText(" ")
                    // Clear suggestions after space (word completed)
                    currentSuggestions = []
                }) {
                    Text("space")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                // Return Key
                Button(action: {
                    triggerHaptic(style: .medium)
                    controller?.insertText("\n")
                    // Clear suggestions after return
                    currentSuggestions = []
                }) {
                    Image(systemName: "return")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.0, green: 0.48, blue: 1.0), Color(red: 0.0, green: 0.42, blue: 0.92)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
            }
            .padding(.horizontal, 3)
        }
    }

    // MARK: - Numbers Keyboard Layout

    private var numbersKeyboard: some View {
        VStack(spacing: 8) {
            // Row 1 - Numbers
            HStack(spacing: 6) {
                ForEach(numberRows[0], id: \.self) { key in
                    KeyButton(
                        title: key,
                        action: {
                            controller?.insertText(key)
                        }
                    )
                }
            }
            .padding(.horizontal, 3)

            // Row 2 - Special characters
            HStack(spacing: 6) {
                ForEach(numberRows[1], id: \.self) { key in
                    KeyButton(
                        title: key,
                        action: {
                            controller?.insertText(key)
                        }
                    )
                }
            }
            .padding(.horizontal, 3)

            // Row 3 - Punctuation with delete
            HStack(spacing: 6) {
                // Symbols Key
                Button(action: {
                    triggerHaptic()
                    keyboardMode = .symbols
                }) {
                    Text("#+=")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                ForEach(numberRows[2], id: \.self) { key in
                    KeyButton(
                        title: key,
                        action: {
                            controller?.insertText(key)
                        }
                    )
                }

                // Delete Key
                Button(action: {
                    triggerHaptic(style: .medium)
                    controller?.deleteBackward()
                }) {
                    Image(systemName: "delete.left")
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
            }
            .padding(.horizontal, 3)

            // Row 4 - Bottom row
            HStack(spacing: 6) {
                // ABC Key
                Button(action: {
                    triggerHaptic()
                    keyboardMode = .letters
                }) {
                    Text("ABC")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                // Space Bar (extended to fill emoji button space)
                Button(action: {
                    triggerHaptic()
                    controller?.insertText(" ")
                }) {
                    Text("space")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                // Return Key
                Button(action: {
                    triggerHaptic(style: .medium)
                    controller?.insertText("\n")
                }) {
                    Image(systemName: "return")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.0, green: 0.48, blue: 1.0), Color(red: 0.0, green: 0.42, blue: 0.92)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
            }
            .padding(.horizontal, 3)
        }
    }

    // MARK: - Symbols Keyboard Layout

    private var symbolsKeyboard: some View {
        VStack(spacing: 8) {
            // Row 1 - Brackets and symbols
            HStack(spacing: 6) {
                ForEach(symbolRows[0], id: \.self) { key in
                    KeyButton(
                        title: key,
                        action: {
                            controller?.insertText(key)
                        }
                    )
                }
            }
            .padding(.horizontal, 3)

            // Row 2 - More symbols
            HStack(spacing: 6) {
                ForEach(symbolRows[1], id: \.self) { key in
                    KeyButton(
                        title: key,
                        action: {
                            controller?.insertText(key)
                        }
                    )
                }
            }
            .padding(.horizontal, 3)

            // Row 3 - Punctuation with delete
            HStack(spacing: 6) {
                // Numbers Key
                Button(action: {
                    triggerHaptic()
                    keyboardMode = .numbers
                }) {
                    Text("123")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                ForEach(symbolRows[2], id: \.self) { key in
                    KeyButton(
                        title: key,
                        action: {
                            controller?.insertText(key)
                        }
                    )
                }

                // Delete Key
                Button(action: {
                    triggerHaptic(style: .medium)
                    controller?.deleteBackward()
                }) {
                    Image(systemName: "delete.left")
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
            }
            .padding(.horizontal, 3)

            // Row 4 - Bottom row
            HStack(spacing: 6) {
                // ABC Key
                Button(action: {
                    triggerHaptic()
                    keyboardMode = .letters
                }) {
                    Text("ABC")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                // Space Bar (extended to fill emoji button space)
                Button(action: {
                    triggerHaptic()
                    controller?.insertText(" ")
                }) {
                    Text("space")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(Color.keyboardLetterKey)
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)

                // Return Key
                Button(action: {
                    triggerHaptic(style: .medium)
                    controller?.insertText("\n")
                }) {
                    Image(systemName: "return")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 42)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.0, green: 0.48, blue: 1.0), Color(red: 0.0, green: 0.42, blue: 0.92)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .cornerRadius(6)
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
            }
            .padding(.horizontal, 3)
        }
    }
}

// MARK: - Key Button

struct KeyButton: View {
    let title: String
    let action: () -> Void
    var isSpecialKey: Bool = false

    private let hapticFeedback = UIImpactFeedbackGenerator(style: .light)

    var body: some View {
        Button(action: {
            hapticFeedback.impactOccurred()
            action()
        }) {
            Text(title)
                .font(.system(size: 20, weight: .regular))
                .foregroundColor(.keyboardKeyText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 42)
        .background(isSpecialKey ? Color.keyboardSpecialKey : Color.keyboardLetterKey)
        .cornerRadius(6)
        .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 0.5)
    }
}

// MARK: - Sign In Required Modal

struct SignInRequiredModal: View {
    @Binding var showModal: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 16) {
            // Icon
            Image(systemName: "person.circle.fill")
                .font(.system(size: 40))
                .foregroundColor(.blue)

            // Message
            VStack(spacing: 8) {
                Text("Sign In Required")
                    .font(.headline)
                    .foregroundColor(.primary)

                Text("Sign in to the InstaReply app to use AI features and manage your profiles.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            // CTA Button
            Button(action: {
                if let url = URL(string: "instarep://") {
                    openURL(url)
                }
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.right.circle.fill")
                    Text("Open InstaReply")
                        .fontWeight(.semibold)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.brandPrimary)
                .cornerRadius(10)
            }

            // Dismiss Button
            Button(action: {
                withAnimation {
                    showModal = false
                }
            }) {
                Text("Maybe Later")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
        .padding(24)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)
    }
}

// MARK: - Profile Arrow Selector

struct ProfileArrowSelector: View {
    let profiles: [UserProfile]
    @Binding var selectedProfile: UserProfile?
    let onProfileChanged: (UserProfile) -> Void

    private var currentIndex: Int? {
        guard let selected = selectedProfile else { return nil }
        return profiles.firstIndex(where: { $0.id == selected.id })
    }

    var body: some View {
        HStack(spacing: 4) {
            // Left arrow
            Button(action: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selectPreviousProfile()
            }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(canGoBack ? .secondary : .secondary.opacity(0.3))
                    .frame(width: 20, height: 32)
                    .contentShape(Rectangle())
            }
            .disabled(!canGoBack)

            // Profile icon
            if let profile = selectedProfile {
                Image(systemName: profile.preset.icon)
                    .font(.system(size: 12))
                    .foregroundColor(.brandPrimary)
                    .frame(width: 20, height: 32)
            } else {
                Image(systemName: "person.crop.rectangle")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(width: 20, height: 32)
            }

            // Right arrow
            Button(action: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selectNextProfile()
            }) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(canGoForward ? .secondary : .secondary.opacity(0.3))
                    .frame(width: 20, height: 32)
                    .contentShape(Rectangle())
            }
            .disabled(!canGoForward)
        }
        .frame(height: 32)
        .contentShape(Rectangle())
    }

    private var canGoBack: Bool {
        guard !profiles.isEmpty else { return false }
        if selectedProfile == nil { return false }
        guard let index = currentIndex else { return false }
        return index > 0
    }

    private var canGoForward: Bool {
        guard !profiles.isEmpty else { return false }
        // If no profile selected, can go forward to select first
        if selectedProfile == nil { return true }
        guard let index = currentIndex else { return true }
        return index < profiles.count - 1
    }

    private func selectPreviousProfile() {
        guard !profiles.isEmpty else { return }

        if let index = currentIndex, index > 0 {
            let newProfile = profiles[index - 1]
            selectedProfile = newProfile
            onProfileChanged(newProfile)
        }
    }

    private func selectNextProfile() {
        guard !profiles.isEmpty else { return }

        if selectedProfile == nil {
            // Select first profile
            let firstProfile = profiles[0]
            selectedProfile = firstProfile
            onProfileChanged(firstProfile)
        } else if let index = currentIndex, index < profiles.count - 1 {
            let newProfile = profiles[index + 1]
            selectedProfile = newProfile
            onProfileChanged(newProfile)
        }
    }
}

// MARK: - Insufficient Credits Modal

struct InsufficientCreditsModal: View {
    weak var controller: KeyboardViewController?
    @Binding var showModal: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 16) {
            // Icon
            Image(systemName: "creditcard.fill")
                .font(.system(size: 32))
                .foregroundColor(.orange)

            // Message
            VStack(spacing: 8) {
                Text("Out of Credits")
                    .font(.headline)
                    .foregroundColor(.primary)

                Text("You've used all your free credits for today")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)

                Text("Free credits reset daily at midnight UTC")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            // CTA Button
            Button(action: {
                if let url = URL(string: "instarep://premium") {
                    openURL(url)
                }
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "cart.fill")
                    Text("Buy Credits")
                        .fontWeight(.semibold)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.blue)
                .cornerRadius(10)
            }
        }
        .padding(24)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)
    }
}

#Preview {
    KeyboardView(controller: nil)
        .frame(height: 300)
}
