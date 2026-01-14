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
    @State private var profiles: [UserProfile] = []
    @State private var selectedProfile: UserProfile?
    @State private var isLoadingProfiles = false
    @State private var showSubscriptionRequiredError = false
    @State private var showSyncRequiredError = false
    @State private var showSignInRequired = false
    @State private var showFullAccessRequired = false
    @State private var showProfilePicker = false
    @State private var currentSuggestions: [String] = []
    @State private var hasGenerated = false
    @State private var lastGeneratedReplyLength = 0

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
                hasGenerated: $hasGenerated,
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
                },
                onProfileSelected: { profile in
                    selectProfile(profile)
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

                // Subscription Required Modal
                if showSubscriptionRequiredError {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation {
                                    showSubscriptionRequiredError = false
                                }
                            }

                        SubscriptionRequiredModal(
                            controller: controller,
                            showModal: $showSubscriptionRequiredError
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: showSubscriptionRequiredError)
                }

                // Sync Required Modal (user has local subscription but backend doesn't know)
                if showSyncRequiredError {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation {
                                    showSyncRequiredError = false
                                }
                            }

                        SyncRequiredModal(
                            controller: controller,
                            showModal: $showSyncRequiredError
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: showSyncRequiredError)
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

                // Full Access Required Modal
                if showFullAccessRequired {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation {
                                    showFullAccessRequired = false
                                }
                            }

                        FullAccessRequiredModal(
                            showModal: $showFullAccessRequired
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: showFullAccessRequired)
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
                await loadProfilesAsync()
            }

            backgroundTasks.append(task1)
            backgroundTasks.append(task2)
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
        // Check full access first - without it we can't access shared storage or clipboard
        guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
            withAnimation {
                showFullAccessRequired = true
            }
            return
        }

        // Check authentication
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

        errorMessage = nil
        showSuccess = false
        showSubscriptionRequiredError = false
        showSyncRequiredError = false

        // If regenerating, delete the previous generated content first
        if hasGenerated && lastGeneratedReplyLength > 0 {
            for _ in 0..<lastGeneratedReplyLength {
                controller?.textDocumentProxy.deleteBackward()
            }
            hasGenerated = false
            lastGeneratedReplyLength = 0
        }

        isGenerating = true

        Task {
            do {
                logger.info("Generating reply from clipboard: \(clipboardText.prefix(50))...")
                let reply = try await openAI.generateReply(for: clipboardText)

                await MainActor.run {
                    // Insert the reply into the text field
                    controller?.insertText(reply)

                    // Track the generated reply length for potential regeneration
                    lastGeneratedReplyLength = reply.count
                    hasGenerated = true

                    // Show success
                    showSuccess = true
                    isGenerating = false

                    // Hide success message after 1.5 seconds
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        showSuccess = false
                    }
                }
            } catch {
                await MainActor.run {
                    // Check if this is a subscription required error
                    if let instaReplyError = error as? InstaReplyError,
                       case .subscriptionRequired = instaReplyError {
                        // Check if user has a local subscription that wasn't synced
                        if storage.hasActiveSubscription() {
                            // User has local subscription but backend doesn't know
                            // Ask them to open the main app to sync
                            showSyncRequiredError = true
                            showSubscriptionRequiredError = false
                            logger.warning("Backend subscription mismatch - user has local subscription but backend returned subscription_required")
                        } else {
                            showSubscriptionRequiredError = true
                            showSyncRequiredError = false
                        }
                        errorMessage = nil
                    } else {
                        errorMessage = error.localizedDescription
                        showSubscriptionRequiredError = false
                        showSyncRequiredError = false
                    }
                    isGenerating = false
                }
            }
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
                } else if let defaultProfile = cachedProfiles.first(where: { $0.name == "Default" }) {
                    // Fall back to "Default" named profile
                    selectedProfile = defaultProfile
                    storage.saveActiveProfileId(defaultProfile.id)
                    logger.info("Set Default profile as active")
                } else if let firstProfile = cachedProfiles.first {
                    // Fall back to first profile
                    selectedProfile = firstProfile
                    storage.saveActiveProfileId(firstProfile.id)
                    logger.info("Set first profile as active: \(firstProfile.name)")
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
                } else if let defaultProfile = fetchedProfiles.first(where: { $0.name == "Default" }) {
                    // Fall back to "Default" named profile
                    selectedProfile = defaultProfile
                    storage.saveActiveProfileId(defaultProfile.id)
                } else if let firstProfile = fetchedProfiles.first {
                    // Fall back to first profile
                    selectedProfile = firstProfile
                    storage.saveActiveProfileId(firstProfile.id)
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
                    Text(profile.name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)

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
    @Binding var hasGenerated: Bool
    @Binding var showProfilePicker: Bool
    let currentSuggestions: [String]
    weak var controller: KeyboardViewController?
    let isAuthenticated: Bool
    let onProfileTap: () -> Void
    let onGenerateTap: () -> Void
    let onSuggestionTap: (String) -> Void
    let onAuthRequired: () -> Void
    let onProfileSelected: (UserProfile) -> Void

    private var currentProfileIndex: Int? {
        guard let selected = selectedProfile else { return nil }
        return profiles.firstIndex(where: { $0.id == selected.id })
    }

    private var canGoBack: Bool {
        guard !profiles.isEmpty, selectedProfile != nil else { return false }
        guard let index = currentProfileIndex else { return false }
        return index > 0
    }

    private var canGoForward: Bool {
        guard !profiles.isEmpty else { return false }
        if selectedProfile == nil { return true }
        guard let index = currentProfileIndex else { return true }
        return index < profiles.count - 1
    }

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
                // Compact Arrow-based Profile Selector
                HStack(spacing: 0) {
                    // Arrow selector pill
                    HStack(spacing: 0) {
                        // Left arrow
                        Button(action: {
                            triggerHaptic()
                            guard isAuthenticated else {
                                onAuthRequired()
                                return
                            }
                            selectPreviousProfile()
                        }) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(canGoBack && isAuthenticated ? Color.keyboardKeyText.opacity(0.9) : Color.keyboardKeyText.opacity(0.3))
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .disabled(!canGoBack || !isAuthenticated)

                        // Profile icon
                        Group {
                            if let profile = selectedProfile {
                                Image(systemName: profile.preset.icon)
                                    .font(.system(size: 16))
                                    .foregroundColor(.keyboardKeyText)
                            } else {
                                Image(systemName: "person.crop.rectangle")
                                    .font(.system(size: 16))
                                    .foregroundColor(Color.keyboardKeyText.opacity(0.6))
                            }
                        }
                        .frame(width: 24, height: 32)

                        // Right arrow
                        Button(action: {
                            triggerHaptic()
                            guard isAuthenticated else {
                                onAuthRequired()
                                return
                            }
                            selectNextProfile()
                        }) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(canGoForward && isAuthenticated ? Color.keyboardKeyText.opacity(0.9) : Color.keyboardKeyText.opacity(0.3))
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .disabled(!canGoForward || !isAuthenticated)
                    }
                    .background(Color.keyboardLetterKey)
                    .cornerRadius(8)

                    // Profile name label
                    if let profile = selectedProfile {
                        Text(profile.name)
                            .font(.system(size: 15, weight: .regular))
                            .foregroundColor(.secondary)
                            .padding(.leading, 8)
                    }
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
                        Image(systemName: hasGenerated ? "arrow.trianglehead.2.clockwise" : "sparkles")
                            .font(.system(size: 14))
                    }
                    Text(isGenerating ? "Generating..." : (hasGenerated ? "Regenerate" : "Generate"))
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

    private func selectPreviousProfile() {
        guard !profiles.isEmpty else { return }

        if let index = currentProfileIndex, index > 0 {
            let newProfile = profiles[index - 1]
            onProfileSelected(newProfile)
        }
    }

    private func selectNextProfile() {
        guard !profiles.isEmpty else { return }

        if selectedProfile == nil {
            // Select first profile
            if let firstProfile = profiles.first {
                onProfileSelected(firstProfile)
            }
        } else if let index = currentProfileIndex, index < profiles.count - 1 {
            let newProfile = profiles[index + 1]
            onProfileSelected(newProfile)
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
    case emoji
}

// MARK: - Emoji Data

enum EmojiCategory: String, CaseIterable {
    case recent = "Recent"
    case smileys = "Smileys"
    case people = "People"
    case nature = "Nature"
    case food = "Food"
    case activities = "Activities"
    case travel = "Travel"
    case objects = "Objects"
    case symbols = "Symbols"
    case flags = "Flags"

    var icon: String {
        switch self {
        case .recent: return "clock"
        case .smileys: return "face.smiling"
        case .people: return "person.2"
        case .nature: return "leaf"
        case .food: return "fork.knife"
        case .activities: return "sportscourt"
        case .travel: return "car"
        case .objects: return "lightbulb"
        case .symbols: return "heart"
        case .flags: return "flag"
        }
    }
}

struct EmojiItem: Identifiable {
    let id = UUID()
    let emoji: String
    let keywords: [String]
}

struct EmojiData {
    static let smileys: [EmojiItem] = [
        EmojiItem(emoji: "😀", keywords: ["grinning", "happy", "smile"]),
        EmojiItem(emoji: "😃", keywords: ["grinning", "big eyes", "happy"]),
        EmojiItem(emoji: "😄", keywords: ["grinning", "squinting", "happy"]),
        EmojiItem(emoji: "😁", keywords: ["beaming", "grin", "happy"]),
        EmojiItem(emoji: "😆", keywords: ["laughing", "satisfied"]),
        EmojiItem(emoji: "😅", keywords: ["sweat", "grinning", "nervous"]),
        EmojiItem(emoji: "🤣", keywords: ["rofl", "laughing", "floor"]),
        EmojiItem(emoji: "😂", keywords: ["joy", "tears", "laughing"]),
        EmojiItem(emoji: "🙂", keywords: ["slightly smiling", "content"]),
        EmojiItem(emoji: "🙃", keywords: ["upside down", "sarcasm"]),
        EmojiItem(emoji: "😉", keywords: ["wink", "flirt"]),
        EmojiItem(emoji: "😊", keywords: ["blush", "smiling", "happy"]),
        EmojiItem(emoji: "😇", keywords: ["innocent", "halo", "angel"]),
        EmojiItem(emoji: "🥰", keywords: ["love", "hearts", "adore"]),
        EmojiItem(emoji: "😍", keywords: ["heart eyes", "love"]),
        EmojiItem(emoji: "🤩", keywords: ["star struck", "excited"]),
        EmojiItem(emoji: "😘", keywords: ["kiss", "love", "blow kiss"]),
        EmojiItem(emoji: "😗", keywords: ["kissing", "pucker"]),
        EmojiItem(emoji: "😚", keywords: ["kissing", "closed eyes"]),
        EmojiItem(emoji: "😙", keywords: ["kissing", "smiling"]),
        EmojiItem(emoji: "🥲", keywords: ["happy", "tear", "grateful"]),
        EmojiItem(emoji: "😋", keywords: ["yum", "delicious", "tongue"]),
        EmojiItem(emoji: "😛", keywords: ["tongue out", "playful"]),
        EmojiItem(emoji: "😜", keywords: ["wink", "tongue", "crazy"]),
        EmojiItem(emoji: "🤪", keywords: ["zany", "crazy", "wild"]),
        EmojiItem(emoji: "😝", keywords: ["tongue", "squinting"]),
        EmojiItem(emoji: "🤑", keywords: ["money", "rich", "dollar"]),
        EmojiItem(emoji: "🤗", keywords: ["hugging", "hug", "love"]),
        EmojiItem(emoji: "🤭", keywords: ["giggling", "shy", "cover"]),
        EmojiItem(emoji: "🤫", keywords: ["shush", "quiet", "secret"]),
        EmojiItem(emoji: "🤔", keywords: ["thinking", "hmm", "wonder"]),
        EmojiItem(emoji: "🤐", keywords: ["zipper", "quiet", "sealed"]),
        EmojiItem(emoji: "🤨", keywords: ["raised eyebrow", "skeptical"]),
        EmojiItem(emoji: "😐", keywords: ["neutral", "meh", "blank"]),
        EmojiItem(emoji: "😑", keywords: ["expressionless", "blank"]),
        EmojiItem(emoji: "😶", keywords: ["no mouth", "silent"]),
        EmojiItem(emoji: "😏", keywords: ["smirk", "smug", "sly"]),
        EmojiItem(emoji: "😒", keywords: ["unamused", "annoyed"]),
        EmojiItem(emoji: "🙄", keywords: ["eye roll", "whatever"]),
        EmojiItem(emoji: "😬", keywords: ["grimace", "awkward"]),
        EmojiItem(emoji: "🤥", keywords: ["lying", "pinocchio"]),
        EmojiItem(emoji: "😌", keywords: ["relieved", "peaceful"]),
        EmojiItem(emoji: "😔", keywords: ["pensive", "sad", "down"]),
        EmojiItem(emoji: "😪", keywords: ["sleepy", "tired"]),
        EmojiItem(emoji: "🤤", keywords: ["drooling", "want"]),
        EmojiItem(emoji: "😴", keywords: ["sleeping", "zzz"]),
        EmojiItem(emoji: "😷", keywords: ["mask", "sick", "ill"]),
        EmojiItem(emoji: "🤒", keywords: ["thermometer", "sick"]),
        EmojiItem(emoji: "🤕", keywords: ["bandage", "hurt"]),
        EmojiItem(emoji: "🤢", keywords: ["nauseated", "sick"]),
        EmojiItem(emoji: "🤮", keywords: ["vomit", "sick", "puke"]),
        EmojiItem(emoji: "🤧", keywords: ["sneeze", "cold"]),
        EmojiItem(emoji: "🥵", keywords: ["hot", "sweating"]),
        EmojiItem(emoji: "🥶", keywords: ["cold", "freezing"]),
        EmojiItem(emoji: "🥴", keywords: ["woozy", "drunk"]),
        EmojiItem(emoji: "😵", keywords: ["dizzy", "dead"]),
        EmojiItem(emoji: "🤯", keywords: ["exploding head", "mind blown"]),
        EmojiItem(emoji: "🤠", keywords: ["cowboy", "yeehaw"]),
        EmojiItem(emoji: "🥳", keywords: ["party", "celebrate"]),
        EmojiItem(emoji: "🥸", keywords: ["disguise", "glasses"]),
        EmojiItem(emoji: "😎", keywords: ["cool", "sunglasses"]),
        EmojiItem(emoji: "🤓", keywords: ["nerd", "glasses"]),
        EmojiItem(emoji: "🧐", keywords: ["monocle", "inspect"]),
        EmojiItem(emoji: "😕", keywords: ["confused", "unsure"]),
        EmojiItem(emoji: "😟", keywords: ["worried", "concerned"]),
        EmojiItem(emoji: "🙁", keywords: ["frown", "sad"]),
        EmojiItem(emoji: "😮", keywords: ["open mouth", "surprised"]),
        EmojiItem(emoji: "😯", keywords: ["hushed", "surprised"]),
        EmojiItem(emoji: "😲", keywords: ["astonished", "shocked"]),
        EmojiItem(emoji: "😳", keywords: ["flushed", "embarrassed"]),
        EmojiItem(emoji: "🥺", keywords: ["pleading", "puppy eyes"]),
        EmojiItem(emoji: "😦", keywords: ["frowning", "open mouth"]),
        EmojiItem(emoji: "😧", keywords: ["anguished", "worried"]),
        EmojiItem(emoji: "😨", keywords: ["fearful", "scared"]),
        EmojiItem(emoji: "😰", keywords: ["anxious", "sweat"]),
        EmojiItem(emoji: "😥", keywords: ["sad", "relieved"]),
        EmojiItem(emoji: "😢", keywords: ["crying", "sad", "tear"]),
        EmojiItem(emoji: "😭", keywords: ["sobbing", "crying"]),
        EmojiItem(emoji: "😱", keywords: ["screaming", "fear"]),
        EmojiItem(emoji: "😖", keywords: ["confounded", "frustrated"]),
        EmojiItem(emoji: "😣", keywords: ["persevering", "struggle"]),
        EmojiItem(emoji: "😞", keywords: ["disappointed", "sad"]),
        EmojiItem(emoji: "😓", keywords: ["downcast", "sweat"]),
        EmojiItem(emoji: "😩", keywords: ["weary", "tired"]),
        EmojiItem(emoji: "😫", keywords: ["tired", "exhausted"]),
        EmojiItem(emoji: "🥱", keywords: ["yawning", "tired"]),
        EmojiItem(emoji: "😤", keywords: ["huffing", "angry"]),
        EmojiItem(emoji: "😡", keywords: ["angry", "mad", "pouting"]),
        EmojiItem(emoji: "😠", keywords: ["angry", "mad"]),
        EmojiItem(emoji: "🤬", keywords: ["swearing", "cursing"]),
        EmojiItem(emoji: "😈", keywords: ["devil", "evil", "smile"]),
        EmojiItem(emoji: "👿", keywords: ["devil", "angry"]),
        EmojiItem(emoji: "💀", keywords: ["skull", "dead"]),
        EmojiItem(emoji: "☠️", keywords: ["skull", "crossbones"]),
        EmojiItem(emoji: "💩", keywords: ["poop", "pile"]),
        EmojiItem(emoji: "🤡", keywords: ["clown", "funny"]),
        EmojiItem(emoji: "👹", keywords: ["ogre", "monster"]),
        EmojiItem(emoji: "👺", keywords: ["goblin", "monster"]),
        EmojiItem(emoji: "👻", keywords: ["ghost", "boo"]),
        EmojiItem(emoji: "👽", keywords: ["alien", "ufo"]),
        EmojiItem(emoji: "👾", keywords: ["alien", "monster", "game"]),
        EmojiItem(emoji: "🤖", keywords: ["robot", "bot"]),
        EmojiItem(emoji: "😺", keywords: ["cat", "smile"]),
        EmojiItem(emoji: "😸", keywords: ["cat", "grin"]),
        EmojiItem(emoji: "😹", keywords: ["cat", "joy", "tears"]),
        EmojiItem(emoji: "😻", keywords: ["cat", "heart eyes"]),
        EmojiItem(emoji: "😼", keywords: ["cat", "smirk"]),
        EmojiItem(emoji: "😽", keywords: ["cat", "kiss"]),
        EmojiItem(emoji: "🙀", keywords: ["cat", "weary"]),
        EmojiItem(emoji: "😿", keywords: ["cat", "crying"]),
        EmojiItem(emoji: "😾", keywords: ["cat", "pouting"]),
        EmojiItem(emoji: "🙈", keywords: ["monkey", "see no evil"]),
        EmojiItem(emoji: "🙉", keywords: ["monkey", "hear no evil"]),
        EmojiItem(emoji: "🙊", keywords: ["monkey", "speak no evil"])
    ]

    static let people: [EmojiItem] = [
        EmojiItem(emoji: "👋", keywords: ["wave", "hello", "bye"]),
        EmojiItem(emoji: "🤚", keywords: ["raised back", "hand"]),
        EmojiItem(emoji: "🖐️", keywords: ["hand", "fingers"]),
        EmojiItem(emoji: "✋", keywords: ["raised hand", "stop"]),
        EmojiItem(emoji: "🖖", keywords: ["vulcan", "spock"]),
        EmojiItem(emoji: "👌", keywords: ["ok", "perfect"]),
        EmojiItem(emoji: "🤌", keywords: ["pinched", "italian"]),
        EmojiItem(emoji: "🤏", keywords: ["pinching", "small"]),
        EmojiItem(emoji: "✌️", keywords: ["peace", "victory"]),
        EmojiItem(emoji: "🤞", keywords: ["crossed fingers", "luck"]),
        EmojiItem(emoji: "🤟", keywords: ["love you", "rock"]),
        EmojiItem(emoji: "🤘", keywords: ["rock on", "horns"]),
        EmojiItem(emoji: "🤙", keywords: ["call me", "shaka"]),
        EmojiItem(emoji: "👈", keywords: ["pointing left"]),
        EmojiItem(emoji: "👉", keywords: ["pointing right"]),
        EmojiItem(emoji: "👆", keywords: ["pointing up"]),
        EmojiItem(emoji: "🖕", keywords: ["middle finger"]),
        EmojiItem(emoji: "👇", keywords: ["pointing down"]),
        EmojiItem(emoji: "☝️", keywords: ["index up"]),
        EmojiItem(emoji: "👍", keywords: ["thumbs up", "like", "yes"]),
        EmojiItem(emoji: "👎", keywords: ["thumbs down", "dislike"]),
        EmojiItem(emoji: "✊", keywords: ["fist", "punch"]),
        EmojiItem(emoji: "👊", keywords: ["fist bump", "punch"]),
        EmojiItem(emoji: "🤛", keywords: ["fist left"]),
        EmojiItem(emoji: "🤜", keywords: ["fist right"]),
        EmojiItem(emoji: "👏", keywords: ["clap", "applause"]),
        EmojiItem(emoji: "🙌", keywords: ["raised hands", "celebrate"]),
        EmojiItem(emoji: "👐", keywords: ["open hands"]),
        EmojiItem(emoji: "🤲", keywords: ["palms up"]),
        EmojiItem(emoji: "🤝", keywords: ["handshake", "deal"]),
        EmojiItem(emoji: "🙏", keywords: ["pray", "please", "thanks"]),
        EmojiItem(emoji: "✍️", keywords: ["writing"]),
        EmojiItem(emoji: "💅", keywords: ["nail polish"]),
        EmojiItem(emoji: "🤳", keywords: ["selfie"]),
        EmojiItem(emoji: "💪", keywords: ["muscle", "strong", "flex"]),
        EmojiItem(emoji: "🦵", keywords: ["leg"]),
        EmojiItem(emoji: "🦶", keywords: ["foot"]),
        EmojiItem(emoji: "👂", keywords: ["ear", "listen"]),
        EmojiItem(emoji: "👃", keywords: ["nose", "smell"]),
        EmojiItem(emoji: "🧠", keywords: ["brain", "think"]),
        EmojiItem(emoji: "👀", keywords: ["eyes", "look"]),
        EmojiItem(emoji: "👁️", keywords: ["eye"]),
        EmojiItem(emoji: "👅", keywords: ["tongue"]),
        EmojiItem(emoji: "👄", keywords: ["mouth", "lips"]),
        EmojiItem(emoji: "💋", keywords: ["kiss mark"]),
        EmojiItem(emoji: "❤️", keywords: ["red heart", "love"]),
        EmojiItem(emoji: "🧡", keywords: ["orange heart"]),
        EmojiItem(emoji: "💛", keywords: ["yellow heart"]),
        EmojiItem(emoji: "💚", keywords: ["green heart"]),
        EmojiItem(emoji: "💙", keywords: ["blue heart"]),
        EmojiItem(emoji: "💜", keywords: ["purple heart"]),
        EmojiItem(emoji: "🖤", keywords: ["black heart"]),
        EmojiItem(emoji: "🤍", keywords: ["white heart"]),
        EmojiItem(emoji: "🤎", keywords: ["brown heart"]),
        EmojiItem(emoji: "💔", keywords: ["broken heart"]),
        EmojiItem(emoji: "💕", keywords: ["two hearts"]),
        EmojiItem(emoji: "💞", keywords: ["revolving hearts"]),
        EmojiItem(emoji: "💓", keywords: ["beating heart"]),
        EmojiItem(emoji: "💗", keywords: ["growing heart"]),
        EmojiItem(emoji: "💖", keywords: ["sparkling heart"]),
        EmojiItem(emoji: "💘", keywords: ["heart arrow", "cupid"]),
        EmojiItem(emoji: "💝", keywords: ["heart ribbon", "gift"])
    ]

    static let nature: [EmojiItem] = [
        EmojiItem(emoji: "🐶", keywords: ["dog", "puppy"]),
        EmojiItem(emoji: "🐱", keywords: ["cat", "kitty"]),
        EmojiItem(emoji: "🐭", keywords: ["mouse"]),
        EmojiItem(emoji: "🐹", keywords: ["hamster"]),
        EmojiItem(emoji: "🐰", keywords: ["rabbit", "bunny"]),
        EmojiItem(emoji: "🦊", keywords: ["fox"]),
        EmojiItem(emoji: "🐻", keywords: ["bear"]),
        EmojiItem(emoji: "🐼", keywords: ["panda"]),
        EmojiItem(emoji: "🐨", keywords: ["koala"]),
        EmojiItem(emoji: "🐯", keywords: ["tiger"]),
        EmojiItem(emoji: "🦁", keywords: ["lion"]),
        EmojiItem(emoji: "🐮", keywords: ["cow"]),
        EmojiItem(emoji: "🐷", keywords: ["pig"]),
        EmojiItem(emoji: "🐸", keywords: ["frog"]),
        EmojiItem(emoji: "🐵", keywords: ["monkey"]),
        EmojiItem(emoji: "🐔", keywords: ["chicken"]),
        EmojiItem(emoji: "🐧", keywords: ["penguin"]),
        EmojiItem(emoji: "🐦", keywords: ["bird"]),
        EmojiItem(emoji: "🐤", keywords: ["chick"]),
        EmojiItem(emoji: "🦆", keywords: ["duck"]),
        EmojiItem(emoji: "🦅", keywords: ["eagle"]),
        EmojiItem(emoji: "🦉", keywords: ["owl"]),
        EmojiItem(emoji: "🦇", keywords: ["bat"]),
        EmojiItem(emoji: "🐺", keywords: ["wolf"]),
        EmojiItem(emoji: "🐗", keywords: ["boar"]),
        EmojiItem(emoji: "🐴", keywords: ["horse"]),
        EmojiItem(emoji: "🦄", keywords: ["unicorn"]),
        EmojiItem(emoji: "🐝", keywords: ["bee", "honeybee"]),
        EmojiItem(emoji: "🐛", keywords: ["bug", "caterpillar"]),
        EmojiItem(emoji: "🦋", keywords: ["butterfly"]),
        EmojiItem(emoji: "🐌", keywords: ["snail"]),
        EmojiItem(emoji: "🐞", keywords: ["ladybug"]),
        EmojiItem(emoji: "🐜", keywords: ["ant"]),
        EmojiItem(emoji: "🦟", keywords: ["mosquito"]),
        EmojiItem(emoji: "🐢", keywords: ["turtle"]),
        EmojiItem(emoji: "🐍", keywords: ["snake"]),
        EmojiItem(emoji: "🦎", keywords: ["lizard"]),
        EmojiItem(emoji: "🐙", keywords: ["octopus"]),
        EmojiItem(emoji: "🦑", keywords: ["squid"]),
        EmojiItem(emoji: "🦐", keywords: ["shrimp"]),
        EmojiItem(emoji: "🦀", keywords: ["crab"]),
        EmojiItem(emoji: "🐡", keywords: ["blowfish"]),
        EmojiItem(emoji: "🐠", keywords: ["fish"]),
        EmojiItem(emoji: "🐟", keywords: ["fish"]),
        EmojiItem(emoji: "🐬", keywords: ["dolphin"]),
        EmojiItem(emoji: "🐳", keywords: ["whale"]),
        EmojiItem(emoji: "🐋", keywords: ["whale"]),
        EmojiItem(emoji: "🦈", keywords: ["shark"]),
        EmojiItem(emoji: "🌸", keywords: ["cherry blossom", "flower"]),
        EmojiItem(emoji: "💐", keywords: ["bouquet", "flowers"]),
        EmojiItem(emoji: "🌹", keywords: ["rose", "flower"]),
        EmojiItem(emoji: "🌺", keywords: ["hibiscus", "flower"]),
        EmojiItem(emoji: "🌻", keywords: ["sunflower"]),
        EmojiItem(emoji: "🌼", keywords: ["blossom", "flower"]),
        EmojiItem(emoji: "🌷", keywords: ["tulip", "flower"]),
        EmojiItem(emoji: "🌱", keywords: ["seedling", "plant"]),
        EmojiItem(emoji: "🌲", keywords: ["evergreen", "tree"]),
        EmojiItem(emoji: "🌳", keywords: ["tree"]),
        EmojiItem(emoji: "🌴", keywords: ["palm tree"]),
        EmojiItem(emoji: "🌵", keywords: ["cactus"]),
        EmojiItem(emoji: "☀️", keywords: ["sun", "sunny"]),
        EmojiItem(emoji: "🌙", keywords: ["moon", "crescent"]),
        EmojiItem(emoji: "⭐", keywords: ["star"]),
        EmojiItem(emoji: "🌈", keywords: ["rainbow"]),
        EmojiItem(emoji: "☁️", keywords: ["cloud"]),
        EmojiItem(emoji: "⛈️", keywords: ["storm", "thunder"]),
        EmojiItem(emoji: "🌧️", keywords: ["rain"]),
        EmojiItem(emoji: "❄️", keywords: ["snowflake", "cold"]),
        EmojiItem(emoji: "🔥", keywords: ["fire", "hot", "lit"])
    ]

    static let food: [EmojiItem] = [
        EmojiItem(emoji: "🍎", keywords: ["apple", "red"]),
        EmojiItem(emoji: "🍐", keywords: ["pear"]),
        EmojiItem(emoji: "🍊", keywords: ["orange", "tangerine"]),
        EmojiItem(emoji: "🍋", keywords: ["lemon"]),
        EmojiItem(emoji: "🍌", keywords: ["banana"]),
        EmojiItem(emoji: "🍉", keywords: ["watermelon"]),
        EmojiItem(emoji: "🍇", keywords: ["grapes"]),
        EmojiItem(emoji: "🍓", keywords: ["strawberry"]),
        EmojiItem(emoji: "🍒", keywords: ["cherries"]),
        EmojiItem(emoji: "🍑", keywords: ["peach"]),
        EmojiItem(emoji: "🥭", keywords: ["mango"]),
        EmojiItem(emoji: "🍍", keywords: ["pineapple"]),
        EmojiItem(emoji: "🥥", keywords: ["coconut"]),
        EmojiItem(emoji: "🥝", keywords: ["kiwi"]),
        EmojiItem(emoji: "🍅", keywords: ["tomato"]),
        EmojiItem(emoji: "🥑", keywords: ["avocado"]),
        EmojiItem(emoji: "🥦", keywords: ["broccoli"]),
        EmojiItem(emoji: "🥬", keywords: ["lettuce", "leafy"]),
        EmojiItem(emoji: "🥒", keywords: ["cucumber"]),
        EmojiItem(emoji: "🌶️", keywords: ["pepper", "hot"]),
        EmojiItem(emoji: "🌽", keywords: ["corn"]),
        EmojiItem(emoji: "🥕", keywords: ["carrot"]),
        EmojiItem(emoji: "🥔", keywords: ["potato"]),
        EmojiItem(emoji: "🍞", keywords: ["bread"]),
        EmojiItem(emoji: "🥐", keywords: ["croissant"]),
        EmojiItem(emoji: "🥖", keywords: ["baguette", "bread"]),
        EmojiItem(emoji: "🧀", keywords: ["cheese"]),
        EmojiItem(emoji: "🥚", keywords: ["egg"]),
        EmojiItem(emoji: "🍳", keywords: ["cooking", "egg", "frying"]),
        EmojiItem(emoji: "🥓", keywords: ["bacon"]),
        EmojiItem(emoji: "🍔", keywords: ["burger", "hamburger"]),
        EmojiItem(emoji: "🍟", keywords: ["fries", "french fries"]),
        EmojiItem(emoji: "🍕", keywords: ["pizza"]),
        EmojiItem(emoji: "🌭", keywords: ["hot dog"]),
        EmojiItem(emoji: "🥪", keywords: ["sandwich"]),
        EmojiItem(emoji: "🌮", keywords: ["taco"]),
        EmojiItem(emoji: "🌯", keywords: ["burrito"]),
        EmojiItem(emoji: "🍜", keywords: ["ramen", "noodles"]),
        EmojiItem(emoji: "🍝", keywords: ["spaghetti", "pasta"]),
        EmojiItem(emoji: "🍣", keywords: ["sushi"]),
        EmojiItem(emoji: "🍱", keywords: ["bento"]),
        EmojiItem(emoji: "🍛", keywords: ["curry"]),
        EmojiItem(emoji: "🍚", keywords: ["rice"]),
        EmojiItem(emoji: "🍿", keywords: ["popcorn"]),
        EmojiItem(emoji: "🍩", keywords: ["donut", "doughnut"]),
        EmojiItem(emoji: "🍪", keywords: ["cookie"]),
        EmojiItem(emoji: "🎂", keywords: ["birthday", "cake"]),
        EmojiItem(emoji: "🍰", keywords: ["cake", "shortcake"]),
        EmojiItem(emoji: "🧁", keywords: ["cupcake"]),
        EmojiItem(emoji: "🍫", keywords: ["chocolate"]),
        EmojiItem(emoji: "🍬", keywords: ["candy"]),
        EmojiItem(emoji: "🍭", keywords: ["lollipop"]),
        EmojiItem(emoji: "🍦", keywords: ["ice cream"]),
        EmojiItem(emoji: "☕", keywords: ["coffee", "hot"]),
        EmojiItem(emoji: "🍵", keywords: ["tea"]),
        EmojiItem(emoji: "🥤", keywords: ["cup", "straw", "drink"]),
        EmojiItem(emoji: "🍺", keywords: ["beer"]),
        EmojiItem(emoji: "🍻", keywords: ["beers", "cheers"]),
        EmojiItem(emoji: "🍷", keywords: ["wine"]),
        EmojiItem(emoji: "🥂", keywords: ["champagne", "cheers"])
    ]

    static let activities: [EmojiItem] = [
        EmojiItem(emoji: "⚽", keywords: ["soccer", "football"]),
        EmojiItem(emoji: "🏀", keywords: ["basketball"]),
        EmojiItem(emoji: "🏈", keywords: ["football", "american"]),
        EmojiItem(emoji: "⚾", keywords: ["baseball"]),
        EmojiItem(emoji: "🥎", keywords: ["softball"]),
        EmojiItem(emoji: "🎾", keywords: ["tennis"]),
        EmojiItem(emoji: "🏐", keywords: ["volleyball"]),
        EmojiItem(emoji: "🏉", keywords: ["rugby"]),
        EmojiItem(emoji: "🎱", keywords: ["pool", "billiards"]),
        EmojiItem(emoji: "🏓", keywords: ["ping pong"]),
        EmojiItem(emoji: "🏸", keywords: ["badminton"]),
        EmojiItem(emoji: "🥊", keywords: ["boxing"]),
        EmojiItem(emoji: "🎯", keywords: ["darts", "target"]),
        EmojiItem(emoji: "⛳", keywords: ["golf"]),
        EmojiItem(emoji: "🎣", keywords: ["fishing"]),
        EmojiItem(emoji: "🎿", keywords: ["skiing"]),
        EmojiItem(emoji: "🛷", keywords: ["sled"]),
        EmojiItem(emoji: "🏂", keywords: ["snowboard"]),
        EmojiItem(emoji: "🏋️", keywords: ["weightlifting", "gym"]),
        EmojiItem(emoji: "🚴", keywords: ["cycling", "bike"]),
        EmojiItem(emoji: "🏊", keywords: ["swimming"]),
        EmojiItem(emoji: "🧘", keywords: ["yoga", "meditation"]),
        EmojiItem(emoji: "🎮", keywords: ["gaming", "video game"]),
        EmojiItem(emoji: "🕹️", keywords: ["joystick", "arcade"]),
        EmojiItem(emoji: "🎲", keywords: ["dice", "game"]),
        EmojiItem(emoji: "♠️", keywords: ["spade", "cards"]),
        EmojiItem(emoji: "♥️", keywords: ["heart", "cards"]),
        EmojiItem(emoji: "♦️", keywords: ["diamond", "cards"]),
        EmojiItem(emoji: "♣️", keywords: ["club", "cards"]),
        EmojiItem(emoji: "🎭", keywords: ["theater", "drama"]),
        EmojiItem(emoji: "🎨", keywords: ["art", "painting"]),
        EmojiItem(emoji: "🎬", keywords: ["movie", "film"]),
        EmojiItem(emoji: "🎤", keywords: ["microphone", "karaoke"]),
        EmojiItem(emoji: "🎧", keywords: ["headphones", "music"]),
        EmojiItem(emoji: "🎼", keywords: ["music", "score"]),
        EmojiItem(emoji: "🎹", keywords: ["piano", "keyboard"]),
        EmojiItem(emoji: "🎸", keywords: ["guitar"]),
        EmojiItem(emoji: "🎺", keywords: ["trumpet"]),
        EmojiItem(emoji: "🎷", keywords: ["saxophone"]),
        EmojiItem(emoji: "🥁", keywords: ["drum"]),
        EmojiItem(emoji: "🎉", keywords: ["party", "celebrate"]),
        EmojiItem(emoji: "🎊", keywords: ["confetti"]),
        EmojiItem(emoji: "🎁", keywords: ["gift", "present"]),
        EmojiItem(emoji: "🎀", keywords: ["ribbon", "bow"]),
        EmojiItem(emoji: "🏆", keywords: ["trophy", "winner"]),
        EmojiItem(emoji: "🥇", keywords: ["gold medal", "first"]),
        EmojiItem(emoji: "🥈", keywords: ["silver medal", "second"]),
        EmojiItem(emoji: "🥉", keywords: ["bronze medal", "third"])
    ]

    static let travel: [EmojiItem] = [
        EmojiItem(emoji: "🚗", keywords: ["car"]),
        EmojiItem(emoji: "🚕", keywords: ["taxi"]),
        EmojiItem(emoji: "🚙", keywords: ["suv", "car"]),
        EmojiItem(emoji: "🚌", keywords: ["bus"]),
        EmojiItem(emoji: "🚎", keywords: ["trolleybus"]),
        EmojiItem(emoji: "🏎️", keywords: ["race car"]),
        EmojiItem(emoji: "🚓", keywords: ["police car"]),
        EmojiItem(emoji: "🚑", keywords: ["ambulance"]),
        EmojiItem(emoji: "🚒", keywords: ["fire truck"]),
        EmojiItem(emoji: "🚐", keywords: ["minibus", "van"]),
        EmojiItem(emoji: "🛻", keywords: ["pickup truck"]),
        EmojiItem(emoji: "🚚", keywords: ["truck"]),
        EmojiItem(emoji: "🚲", keywords: ["bicycle", "bike"]),
        EmojiItem(emoji: "🛵", keywords: ["scooter"]),
        EmojiItem(emoji: "🏍️", keywords: ["motorcycle"]),
        EmojiItem(emoji: "✈️", keywords: ["airplane", "plane"]),
        EmojiItem(emoji: "🛫", keywords: ["takeoff", "departure"]),
        EmojiItem(emoji: "🛬", keywords: ["landing", "arrival"]),
        EmojiItem(emoji: "🚀", keywords: ["rocket"]),
        EmojiItem(emoji: "🛸", keywords: ["ufo"]),
        EmojiItem(emoji: "🚁", keywords: ["helicopter"]),
        EmojiItem(emoji: "🛶", keywords: ["canoe"]),
        EmojiItem(emoji: "⛵", keywords: ["sailboat"]),
        EmojiItem(emoji: "🚤", keywords: ["speedboat"]),
        EmojiItem(emoji: "🛥️", keywords: ["boat"]),
        EmojiItem(emoji: "🚢", keywords: ["ship"]),
        EmojiItem(emoji: "🚂", keywords: ["train", "locomotive"]),
        EmojiItem(emoji: "🚃", keywords: ["railway car"]),
        EmojiItem(emoji: "🚄", keywords: ["high speed train"]),
        EmojiItem(emoji: "🚅", keywords: ["bullet train"]),
        EmojiItem(emoji: "🚆", keywords: ["train"]),
        EmojiItem(emoji: "🚇", keywords: ["metro", "subway"]),
        EmojiItem(emoji: "🚈", keywords: ["light rail"]),
        EmojiItem(emoji: "🚉", keywords: ["station"]),
        EmojiItem(emoji: "🏠", keywords: ["house", "home"]),
        EmojiItem(emoji: "🏡", keywords: ["house", "garden"]),
        EmojiItem(emoji: "🏢", keywords: ["office", "building"]),
        EmojiItem(emoji: "🏣", keywords: ["post office"]),
        EmojiItem(emoji: "🏥", keywords: ["hospital"]),
        EmojiItem(emoji: "🏦", keywords: ["bank"]),
        EmojiItem(emoji: "🏨", keywords: ["hotel"]),
        EmojiItem(emoji: "🏩", keywords: ["love hotel"]),
        EmojiItem(emoji: "🏪", keywords: ["convenience store"]),
        EmojiItem(emoji: "🏫", keywords: ["school"]),
        EmojiItem(emoji: "🏬", keywords: ["department store"]),
        EmojiItem(emoji: "🏭", keywords: ["factory"]),
        EmojiItem(emoji: "🏯", keywords: ["castle", "japanese"]),
        EmojiItem(emoji: "🏰", keywords: ["castle", "european"]),
        EmojiItem(emoji: "💒", keywords: ["wedding", "chapel"]),
        EmojiItem(emoji: "🗼", keywords: ["tokyo tower"]),
        EmojiItem(emoji: "🗽", keywords: ["statue of liberty"]),
        EmojiItem(emoji: "⛪", keywords: ["church"]),
        EmojiItem(emoji: "🕌", keywords: ["mosque"]),
        EmojiItem(emoji: "🗻", keywords: ["mount fuji", "mountain"]),
        EmojiItem(emoji: "🏝️", keywords: ["island", "beach"]),
        EmojiItem(emoji: "🏖️", keywords: ["beach"])
    ]

    static let objects: [EmojiItem] = [
        EmojiItem(emoji: "⌚", keywords: ["watch", "time"]),
        EmojiItem(emoji: "📱", keywords: ["phone", "mobile"]),
        EmojiItem(emoji: "💻", keywords: ["laptop", "computer"]),
        EmojiItem(emoji: "⌨️", keywords: ["keyboard"]),
        EmojiItem(emoji: "🖥️", keywords: ["desktop", "computer"]),
        EmojiItem(emoji: "🖨️", keywords: ["printer"]),
        EmojiItem(emoji: "🖱️", keywords: ["mouse", "computer"]),
        EmojiItem(emoji: "💽", keywords: ["disc"]),
        EmojiItem(emoji: "💾", keywords: ["floppy", "save"]),
        EmojiItem(emoji: "💿", keywords: ["cd"]),
        EmojiItem(emoji: "📀", keywords: ["dvd"]),
        EmojiItem(emoji: "📷", keywords: ["camera"]),
        EmojiItem(emoji: "📸", keywords: ["camera", "flash"]),
        EmojiItem(emoji: "📹", keywords: ["video camera"]),
        EmojiItem(emoji: "🎥", keywords: ["movie camera"]),
        EmojiItem(emoji: "📺", keywords: ["tv", "television"]),
        EmojiItem(emoji: "📻", keywords: ["radio"]),
        EmojiItem(emoji: "🎙️", keywords: ["microphone", "studio"]),
        EmojiItem(emoji: "⏰", keywords: ["alarm", "clock"]),
        EmojiItem(emoji: "⏱️", keywords: ["stopwatch"]),
        EmojiItem(emoji: "⏲️", keywords: ["timer"]),
        EmojiItem(emoji: "🕰️", keywords: ["clock", "mantel"]),
        EmojiItem(emoji: "💡", keywords: ["lightbulb", "idea"]),
        EmojiItem(emoji: "🔦", keywords: ["flashlight"]),
        EmojiItem(emoji: "🔌", keywords: ["plug", "electric"]),
        EmojiItem(emoji: "🔋", keywords: ["battery"]),
        EmojiItem(emoji: "💰", keywords: ["money", "bag"]),
        EmojiItem(emoji: "💵", keywords: ["dollar", "money"]),
        EmojiItem(emoji: "💴", keywords: ["yen", "money"]),
        EmojiItem(emoji: "💶", keywords: ["euro", "money"]),
        EmojiItem(emoji: "💷", keywords: ["pound", "money"]),
        EmojiItem(emoji: "💳", keywords: ["credit card"]),
        EmojiItem(emoji: "💎", keywords: ["gem", "diamond"]),
        EmojiItem(emoji: "🔑", keywords: ["key"]),
        EmojiItem(emoji: "🗝️", keywords: ["old key"]),
        EmojiItem(emoji: "🔒", keywords: ["lock", "locked"]),
        EmojiItem(emoji: "🔓", keywords: ["unlock", "unlocked"]),
        EmojiItem(emoji: "📦", keywords: ["package", "box"]),
        EmojiItem(emoji: "📫", keywords: ["mailbox"]),
        EmojiItem(emoji: "📬", keywords: ["mailbox", "mail"]),
        EmojiItem(emoji: "📧", keywords: ["email"]),
        EmojiItem(emoji: "📝", keywords: ["memo", "note"]),
        EmojiItem(emoji: "📁", keywords: ["folder"]),
        EmojiItem(emoji: "📂", keywords: ["folder", "open"]),
        EmojiItem(emoji: "📅", keywords: ["calendar"]),
        EmojiItem(emoji: "📆", keywords: ["calendar"]),
        EmojiItem(emoji: "📌", keywords: ["pushpin"]),
        EmojiItem(emoji: "📍", keywords: ["pin", "location"]),
        EmojiItem(emoji: "✂️", keywords: ["scissors", "cut"]),
        EmojiItem(emoji: "📎", keywords: ["paperclip"]),
        EmojiItem(emoji: "📏", keywords: ["ruler"]),
        EmojiItem(emoji: "📐", keywords: ["triangular ruler"]),
        EmojiItem(emoji: "✏️", keywords: ["pencil"]),
        EmojiItem(emoji: "🖊️", keywords: ["pen"]),
        EmojiItem(emoji: "🖋️", keywords: ["fountain pen"]),
        EmojiItem(emoji: "📚", keywords: ["books"]),
        EmojiItem(emoji: "📖", keywords: ["book", "open"]),
        EmojiItem(emoji: "🔖", keywords: ["bookmark"]),
        EmojiItem(emoji: "🏷️", keywords: ["label", "tag"])
    ]

    static let symbolsEmoji: [EmojiItem] = [
        EmojiItem(emoji: "❤️", keywords: ["heart", "love", "red"]),
        EmojiItem(emoji: "💔", keywords: ["broken heart"]),
        EmojiItem(emoji: "💯", keywords: ["hundred", "perfect"]),
        EmojiItem(emoji: "💢", keywords: ["anger", "angry"]),
        EmojiItem(emoji: "💥", keywords: ["boom", "explosion"]),
        EmojiItem(emoji: "💫", keywords: ["dizzy", "star"]),
        EmojiItem(emoji: "💦", keywords: ["sweat", "water"]),
        EmojiItem(emoji: "💨", keywords: ["dash", "wind"]),
        EmojiItem(emoji: "🕳️", keywords: ["hole"]),
        EmojiItem(emoji: "💬", keywords: ["speech", "bubble"]),
        EmojiItem(emoji: "💭", keywords: ["thought", "bubble"]),
        EmojiItem(emoji: "💤", keywords: ["zzz", "sleep"]),
        EmojiItem(emoji: "✅", keywords: ["check", "done"]),
        EmojiItem(emoji: "❌", keywords: ["x", "cross", "no"]),
        EmojiItem(emoji: "❓", keywords: ["question"]),
        EmojiItem(emoji: "❗", keywords: ["exclamation"]),
        EmojiItem(emoji: "‼️", keywords: ["double exclamation"]),
        EmojiItem(emoji: "⭕", keywords: ["circle", "o"]),
        EmojiItem(emoji: "🔴", keywords: ["red circle"]),
        EmojiItem(emoji: "🟠", keywords: ["orange circle"]),
        EmojiItem(emoji: "🟡", keywords: ["yellow circle"]),
        EmojiItem(emoji: "🟢", keywords: ["green circle"]),
        EmojiItem(emoji: "🔵", keywords: ["blue circle"]),
        EmojiItem(emoji: "🟣", keywords: ["purple circle"]),
        EmojiItem(emoji: "⚫", keywords: ["black circle"]),
        EmojiItem(emoji: "⚪", keywords: ["white circle"]),
        EmojiItem(emoji: "🟤", keywords: ["brown circle"]),
        EmojiItem(emoji: "🔺", keywords: ["red triangle up"]),
        EmojiItem(emoji: "🔻", keywords: ["red triangle down"]),
        EmojiItem(emoji: "🔶", keywords: ["orange diamond"]),
        EmojiItem(emoji: "🔷", keywords: ["blue diamond"]),
        EmojiItem(emoji: "▶️", keywords: ["play"]),
        EmojiItem(emoji: "⏸️", keywords: ["pause"]),
        EmojiItem(emoji: "⏹️", keywords: ["stop"]),
        EmojiItem(emoji: "⏭️", keywords: ["next", "skip"]),
        EmojiItem(emoji: "⏮️", keywords: ["previous"]),
        EmojiItem(emoji: "🔀", keywords: ["shuffle"]),
        EmojiItem(emoji: "🔁", keywords: ["repeat"]),
        EmojiItem(emoji: "🔂", keywords: ["repeat one"]),
        EmojiItem(emoji: "➕", keywords: ["plus", "add"]),
        EmojiItem(emoji: "➖", keywords: ["minus", "subtract"]),
        EmojiItem(emoji: "➗", keywords: ["divide"]),
        EmojiItem(emoji: "✖️", keywords: ["multiply"]),
        EmojiItem(emoji: "♾️", keywords: ["infinity"]),
        EmojiItem(emoji: "💲", keywords: ["dollar", "money"]),
        EmojiItem(emoji: "©️", keywords: ["copyright"]),
        EmojiItem(emoji: "®️", keywords: ["registered"]),
        EmojiItem(emoji: "™️", keywords: ["trademark"]),
        EmojiItem(emoji: "🔙", keywords: ["back"]),
        EmojiItem(emoji: "🔚", keywords: ["end"]),
        EmojiItem(emoji: "🔛", keywords: ["on"]),
        EmojiItem(emoji: "🔜", keywords: ["soon"]),
        EmojiItem(emoji: "🔝", keywords: ["top"]),
        EmojiItem(emoji: "⬆️", keywords: ["up arrow"]),
        EmojiItem(emoji: "⬇️", keywords: ["down arrow"]),
        EmojiItem(emoji: "⬅️", keywords: ["left arrow"]),
        EmojiItem(emoji: "➡️", keywords: ["right arrow"]),
        EmojiItem(emoji: "↗️", keywords: ["up right arrow"]),
        EmojiItem(emoji: "↘️", keywords: ["down right arrow"]),
        EmojiItem(emoji: "↙️", keywords: ["down left arrow"]),
        EmojiItem(emoji: "↖️", keywords: ["up left arrow"])
    ]

    static let flags: [EmojiItem] = [
        EmojiItem(emoji: "🏳️", keywords: ["white flag"]),
        EmojiItem(emoji: "🏴", keywords: ["black flag"]),
        EmojiItem(emoji: "🏁", keywords: ["checkered flag", "racing"]),
        EmojiItem(emoji: "🚩", keywords: ["red flag"]),
        EmojiItem(emoji: "🏳️‍🌈", keywords: ["rainbow flag", "pride"]),
        EmojiItem(emoji: "🇺🇸", keywords: ["usa", "america", "united states"]),
        EmojiItem(emoji: "🇬🇧", keywords: ["uk", "britain", "england"]),
        EmojiItem(emoji: "🇨🇦", keywords: ["canada"]),
        EmojiItem(emoji: "🇦🇺", keywords: ["australia"]),
        EmojiItem(emoji: "🇯🇵", keywords: ["japan"]),
        EmojiItem(emoji: "🇰🇷", keywords: ["korea", "south korea"]),
        EmojiItem(emoji: "🇨🇳", keywords: ["china"]),
        EmojiItem(emoji: "🇫🇷", keywords: ["france"]),
        EmojiItem(emoji: "🇩🇪", keywords: ["germany"]),
        EmojiItem(emoji: "🇮🇹", keywords: ["italy"]),
        EmojiItem(emoji: "🇪🇸", keywords: ["spain"]),
        EmojiItem(emoji: "🇧🇷", keywords: ["brazil"]),
        EmojiItem(emoji: "🇲🇽", keywords: ["mexico"]),
        EmojiItem(emoji: "🇮🇳", keywords: ["india"]),
        EmojiItem(emoji: "🇷🇺", keywords: ["russia"])
    ]

    static func emojis(for category: EmojiCategory) -> [EmojiItem] {
        switch category {
        case .recent: return []
        case .smileys: return smileys
        case .people: return people
        case .nature: return nature
        case .food: return food
        case .activities: return activities
        case .travel: return travel
        case .objects: return objects
        case .symbols: return symbolsEmoji
        case .flags: return flags
        }
    }

    static func search(_ query: String) -> [EmojiItem] {
        guard !query.isEmpty else { return [] }
        let lowercased = query.lowercased()
        var results: [EmojiItem] = []
        for category in EmojiCategory.allCases where category != .recent {
            results.append(contentsOf: emojis(for: category).filter { item in
                item.keywords.contains { $0.contains(lowercased) }
            })
        }
        return results
    }
}

// MARK: - Emoji Picker View

struct EmojiPickerView: View {
    weak var controller: KeyboardViewController?
    @Binding var keyboardMode: KeyboardMode
    @State private var searchText = ""
    @State private var selectedCategory: EmojiCategory = .smileys

    // Grid configuration for horizontal scrolling pages
    private let columnsPerPage = 8
    private let rowsPerPage = 5

    private var emojisPerPage: Int { columnsPerPage * rowsPerPage }

    var body: some View {
        VStack(spacing: 0) {
            // Search bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                    TextField("Describe an Emoji", text: $searchText)
                        .font(.system(size: 15))
                        .foregroundColor(.primary)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.systemGray5))
                .cornerRadius(10)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)

            // Emoji grid with horizontal paging
            GeometryReader { geometry in
                let emojis = searchText.isEmpty ? EmojiData.emojis(for: selectedCategory) : EmojiData.search(searchText)
                let pageWidth = geometry.size.width
                let pages = emojiPages(from: emojis)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(0..<pages.count, id: \.self) { pageIndex in
                            emojiPageView(emojis: pages[pageIndex], pageWidth: pageWidth, pageHeight: geometry.size.height)
                                .frame(width: pageWidth, height: geometry.size.height)
                        }
                    }
                }
                .scrollTargetBehavior(.paging)
                .id(selectedCategory.rawValue + searchText)
            }

            // Category tabs and bottom row
            HStack(spacing: 0) {
                // ABC button to return to letters
                Button(action: {
                    triggerHaptic()
                    keyboardMode = .letters
                }) {
                    Text("ABC")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.keyboardKeyText)
                        .frame(width: 44, height: 36)
                }
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))

                // Category buttons
                HStack(spacing: 0) {
                    ForEach(EmojiCategory.allCases.filter { $0 != .recent }, id: \.self) { category in
                        Button {
                            triggerHaptic()
                            selectedCategory = category
                            searchText = ""
                        } label: {
                            Image(systemName: category.icon)
                                .font(.system(size: 18))
                                .foregroundColor(selectedCategory == category ? .keyboardKeyText : .keyboardKeyText.opacity(0.5))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(selectedCategory == category ? Color(.systemGray4) : Color.clear)
                        .cornerRadius(6)
                        .contentShape(Rectangle())
                    }
                }

            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
        .background(Color.clear)
    }

    private func emojiPages(from emojis: [EmojiItem]) -> [[EmojiItem]] {
        stride(from: 0, to: emojis.count, by: emojisPerPage).map {
            Array(emojis[$0..<min($0 + emojisPerPage, emojis.count)])
        }
    }

    private func emojiPageView(emojis: [EmojiItem], pageWidth: CGFloat, pageHeight: CGFloat) -> some View {
        let cellWidth = (pageWidth - 16) / CGFloat(columnsPerPage)
        let cellHeight = pageHeight / CGFloat(rowsPerPage)

        return VStack(spacing: 0) {
            ForEach(0..<rowsPerPage, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<columnsPerPage, id: \.self) { col in
                        let index = row * columnsPerPage + col
                        if index < emojis.count {
                            emojiButton(emojis[index].emoji, cellWidth: cellWidth, cellHeight: cellHeight)
                        } else {
                            Color.clear
                                .frame(width: cellWidth, height: cellHeight)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
    }

    private func emojiButton(_ emoji: String, cellWidth: CGFloat, cellHeight: CGFloat) -> some View {
        Button(action: {
            triggerHaptic()
            controller?.insertText(emoji)
        }) {
            Text(emoji)
                .font(.system(size: min(cellWidth, cellHeight) * 0.7))
                .frame(width: cellWidth, height: cellHeight)
        }
    }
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
                case .emoji:
                    EmojiPickerView(controller: controller, keyboardMode: $keyboardMode)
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
        VStack(spacing: 11) {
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
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))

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
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))
            }
            .padding(.horizontal, 3)

            // Row 4 - Bottom row
            bottomRow(modeKeyLabel: "123", targetMode: .numbers)
        }
    }

    // MARK: - Numbers Keyboard Layout

    private var numbersKeyboard: some View {
        VStack(spacing: 11) {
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
                .frame(height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))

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
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))
            }
            .padding(.horizontal, 3)

            // Row 4 - Bottom row
            bottomRow(modeKeyLabel: "ABC", targetMode: .letters)
        }
    }

    // MARK: - Symbols Keyboard Layout

    private var symbolsKeyboard: some View {
        VStack(spacing: 11) {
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
                .frame(height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))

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
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))
            }
            .padding(.horizontal, 3)

            // Row 4 - Bottom row
            bottomRow(modeKeyLabel: "ABC", targetMode: .letters)
        }
    }

    // MARK: - Shared Bottom Row

    private func bottomRow(modeKeyLabel: String, targetMode: KeyboardMode) -> some View {
        GeometryReader { geometry in
            let totalWidth = geometry.size.width - 6 // Account for padding
            let spacing: CGFloat = 6
            let numSpaces: CGFloat = 3 // 3 gaps between 4 buttons
            let availableWidth = totalWidth - (spacing * numSpaces)

            // Native iOS proportions (approximate):
            // 123: ~11%, Emoji: ~11%, Space: ~55%, Return: ~23%
            let modeKeyWidth = availableWidth * 0.11
            let emojiWidth = availableWidth * 0.11
            let returnWidth = availableWidth * 0.23
            let spaceWidth = availableWidth - modeKeyWidth - emojiWidth - returnWidth

            HStack(spacing: spacing) {
                // Mode Key (123/ABC) - narrow like native
                Button(action: {
                    triggerHaptic()
                    keyboardMode = targetMode
                    currentSuggestions = []
                }) {
                    Text(modeKeyLabel)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: modeKeyWidth, height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))

                // Emoji Key - opens emoji picker
                Button(action: {
                    triggerHaptic()
                    keyboardMode = .emoji
                    currentSuggestions = []
                }) {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: emojiWidth, height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))

                // Space Bar - wide like native, no text label
                Button(action: {
                    triggerHaptic()
                    controller?.insertText(" ")
                    currentSuggestions = []
                }) {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: spaceWidth, height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))

                // Return Key - narrow like native
                Button(action: {
                    triggerHaptic(style: .medium)
                    controller?.insertText("\n")
                    currentSuggestions = []
                }) {
                    Image(systemName: "return")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(.keyboardKeyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: returnWidth, height: 46)
                .buttonStyle(KeyPressButtonStyle(backgroundColor: Color.keyboardLetterKey))
            }
            .padding(.horizontal, 3)
        }
        .frame(height: 46)
    }
}

// MARK: - Key Press Button Style

struct KeyPressButtonStyle: ButtonStyle {
    let backgroundColor: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.keyboardSpecialKey : backgroundColor)
            .cornerRadius(5)
            .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.05), value: configuration.isPressed)
    }
}

struct ReturnKeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                LinearGradient(
                    colors: configuration.isPressed
                        ? [Color(red: 0.0, green: 0.35, blue: 0.85), Color(red: 0.0, green: 0.30, blue: 0.78)]
                        : [Color(red: 0.0, green: 0.48, blue: 1.0), Color(red: 0.0, green: 0.42, blue: 0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .cornerRadius(5)
            .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.05), value: configuration.isPressed)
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
                .font(.system(size: 22, weight: .regular))
                .foregroundColor(.keyboardKeyText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 46)
        .buttonStyle(KeyPressButtonStyle(backgroundColor: isSpecialKey ? Color.keyboardSpecialKey : Color.keyboardLetterKey))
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

// MARK: - Full Access Required Modal

struct FullAccessRequiredModal: View {
    @Binding var showModal: Bool

    var body: some View {
        VStack(spacing: 16) {
            // Message
            VStack(spacing: 8) {
                Text("Full Access Required")
                    .font(.headline)
                    .foregroundColor(.primary)

                Text("Enable Full Access to use AI replies and access your clipboard.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            // Instructions box
            VStack(alignment: .leading, spacing: 6) {
                Text("How to enable:")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)

                HStack(alignment: .top, spacing: 8) {
                    Text("1.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Open Settings app")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                HStack(alignment: .top, spacing: 8) {
                    Text("2.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("General → Keyboard → Keyboards")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                HStack(alignment: .top, spacing: 8) {
                    Text("3.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Tap InstaReply")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                HStack(alignment: .top, spacing: 8) {
                    Text("4.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Enable \"Allow Full Access\"")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(8)

            // Dismiss Button
            Button(action: {
                withAnimation {
                    showModal = false
                }
            }) {
                Text("Got It")
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.brandPrimary)
                    .cornerRadius(10)
            }
        }
        .padding(24)
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)
    }
}

// MARK: - Subscription Required Modal

struct SubscriptionRequiredModal: View {
    weak var controller: KeyboardViewController?
    @Binding var showModal: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 16) {
            // Icon
            Image(systemName: "star.circle.fill")
                .font(.system(size: 32))
                .foregroundColor(.blue)

            // Message
            VStack(spacing: 8) {
                Text("Subscription Required")
                    .font(.headline)
                    .foregroundColor(.primary)

                Text("Subscribe to unlock unlimited reply generation")
                    .font(.caption)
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
                    Image(systemName: "star.fill")
                    Text("Subscribe Now")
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

// MARK: - Sync Required Modal

struct SyncRequiredModal: View {
    weak var controller: KeyboardViewController?
    @Binding var showModal: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 16) {
            // Icon
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 32))
                .foregroundColor(.orange)

            // Message
            VStack(spacing: 8) {
                Text("Sync Required")
                    .font(.headline)
                    .foregroundColor(.primary)

                Text("Your subscription needs to sync with the server. Please open the main app briefly.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            // CTA Button
            Button(action: {
                if let url = URL(string: "instarep://settings") {
                    openURL(url)
                }
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.right.circle.fill")
                    Text("Open App to Sync")
                        .fontWeight(.semibold)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.orange)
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
