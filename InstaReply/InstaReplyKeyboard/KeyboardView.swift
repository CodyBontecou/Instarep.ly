//
//  KeyboardView.swift
//  InstaReplyKeyboard
//
//  SwiftUI view for the custom keyboard
//

import SwiftUI
import UIKit
import os.log
import KeyboardKit

private let logger = Logger(subsystem: "com.isotech.InstaReply.keyboard", category: "Keyboard")

// MARK: - Haptic Feedback Helper

private func triggerHaptic(style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    let generator = UIImpactFeedbackGenerator(style: style)
    generator.impactOccurred()
}

struct InstaReplyKeyboardView: View {
    let controller: KeyboardInputViewController

    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var showSuccess = false
    @State private var profiles: [UserProfile] = []
    @State private var selectedProfile: UserProfile?
    @State private var isLoadingProfiles = false
    @State private var showProfilePicker = false

    // Cache management for profiles
    @State private var lastProfilesFetchTime: Date?
    private let profilesCacheValidityDuration: TimeInterval = 180 // 3 minutes
    @State private var isFetchingProfiles = false

    @Environment(\.openURL) private var openURL

    private let storage = AppGroupStorage.shared
    private let llmService = LLMService.shared

    var body: some View {
        VStack(spacing: 0) {
            CompactToolbarView(
                selectedProfile: selectedProfile,
                profiles: profiles,
                isLoadingProfiles: isLoadingProfiles,
                isGenerating: $isGenerating,
                showProfilePicker: $showProfilePicker,
                onGenerateTap: generateReplyFromClipboard
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.clear)

            KeyboardKit.KeyboardView(
                services: controller.services,
                buttonContent: { $0.view },
                buttonView: { $0.view },
                collapsedView: { $0.view },
                emojiKeyboard: { $0.view },
                toolbar: { _ in EmptyView() }
            )
            .keyboardButtonStyle(builder: keyboardButtonStyle)
        }
        .background(Color.clear)
        .overlay(keyboardOverlays)
        .task {
            await loadCachedProfiles()
            await loadProfilesAsync()
        }
    }

    @ViewBuilder
    private var keyboardOverlays: some View {
        Group {
            if showSuccess {
                KeyboardToast(
                    systemImage: "checkmark.circle.fill",
                    message: "Reply inserted!",
                    backgroundColor: .green
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let error = errorMessage {
                KeyboardToast(
                    systemImage: "exclamationmark.triangle.fill",
                    message: error,
                    backgroundColor: .red
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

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
        .animation(.spring(response: 0.3), value: showSuccess)
        .animation(.spring(response: 0.3), value: errorMessage)
        .animation(.easeInOut(duration: 0.2), value: showProfilePicker)
    }

    private func keyboardButtonStyle(_ params: Keyboard.ButtonStyleBuilderParams) -> Keyboard.ButtonStyle {
        var style = params.standardStyle()

        // Keep Instarep.ly's keyboard design rule: no separate special-key color.
        // Shift, delete, 123/ABC, emoji, return, and character keys all share this key color.
        style.background = .color(.keyboardLetterKey)
        style.backgroundColor = .keyboardLetterKey
        style.foregroundColor = .keyboardKeyText
        style.pressedOverlayColor = Color.keyboardKeyText.opacity(0.12)

        return style
    }

    private func generateReplyFromClipboard() {
        guard controller.hasFullAccess else {
            showError("Allow Full Access for Instarep.ly Keyboard to generate from your clipboard.")
            return
        }

        guard UIPasteboard.general.hasStrings,
              let clipboardText = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clipboardText.isEmpty else {
            showError("Clipboard is empty")
            return
        }

        do {
            try FreemiumAccessManager.shared.validateCanGenerate()
        } catch {
            let quotaState = FreemiumAccessManager.shared.snapshot().onboardingAnalyticsQuotaState
            if let instaReplyError = error as? InstaReplyError,
               case .freeGenerationLimitReached = instaReplyError {
                OnboardingAnalyticsClient.shared.trackGenerationBlockedByQuota(
                    surface: .keyboardExtension,
                    quotaState: quotaState
                )
            } else {
                OnboardingAnalyticsClient.shared.trackGenerationFailed(
                    surface: .keyboardExtension,
                    errorCategory: OnboardingAnalyticsErrorCategory(error: error),
                    quotaState: quotaState
                )
            }
            showError(error.localizedDescription)
            openUnlockIfNeeded(for: error)
            return
        }

        errorMessage = nil
        showSuccess = false
        isGenerating = true

        Task {
            do {
                logger.info("Generating reply from clipboard: \(clipboardText.prefix(50))...")
                let reply = try await llmService.generateReply(
                    for: clipboardText,
                    generationSurface: .keyboardExtension
                )

                await MainActor.run {
                    logger.info("Replacing current input text with generated reply")
                    replaceCurrentInput(with: reply)
                    showSuccess = true
                    isGenerating = false

                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        showSuccess = false
                    }
                }
            } catch {
                await MainActor.run {
                    showError(error.localizedDescription)
                    openUnlockIfNeeded(for: error)
                    isGenerating = false
                }
            }
        }
    }

    private func showError(_ message: String) {
        errorMessage = message

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if errorMessage == message {
                errorMessage = nil
            }
        }
    }

    private func openUnlockIfNeeded(for error: Error) {
        guard let instaReplyError = error as? InstaReplyError else { return }

        if case .freeGenerationLimitReached = instaReplyError {
            openURL(MonetizationConstants.unlockDeepLinkURL)
        }
    }

    private func replaceCurrentInput(with reply: String) {
        clearCurrentInput()
        controller.insertText(reply)
    }

    private func clearCurrentInput() {
        if let textAfter = controller.textDocumentProxy.documentContextAfterInput {
            for _ in textAfter {
                controller.adjustTextPosition(by: 1)
            }
        }

        var deletedCharacters = 0
        while controller.textDocumentProxy.documentContextBeforeInput?.isEmpty == false,
              deletedCharacters < 10_000 {
            controller.deleteBackward()
            deletedCharacters += 1
        }
    }

    @MainActor
    private func loadCachedProfiles() async {
        if let cachedProfiles = await storage.getCachedProfiles() {
            profiles = cachedProfiles
            logger.info("Loaded \(cachedProfiles.count) cached profiles")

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

    @MainActor
    private func loadProfilesAsync() async {
        if let lastFetch = lastProfilesFetchTime,
           Date().timeIntervalSince(lastFetch) < profilesCacheValidityDuration,
           !profiles.isEmpty {
            return
        }

        guard !isFetchingProfiles else { return }

        isFetchingProfiles = true
        if profiles.isEmpty {
            isLoadingProfiles = true
        }

        do {
            let fetchedProfiles = try await ProfileService.shared.fetchProfiles()
            logger.info("Loaded \(fetchedProfiles.count) local profiles")

            storage.cacheProfiles(fetchedProfiles)

            profiles = fetchedProfiles
            lastProfilesFetchTime = Date()
            isLoadingProfiles = false
            isFetchingProfiles = false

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
        } catch {
            logger.error("Failed to fetch profiles: \(error.localizedDescription)")
            isLoadingProfiles = false
            isFetchingProfiles = false
        }
    }

    private func selectProfile(_ profile: UserProfile?) {
        triggerHaptic(style: .medium)

        if let profile {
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

// MARK: - Toast

private struct KeyboardToast: View {
    let systemImage: String
    let message: String
    let backgroundColor: Color

    var body: some View {
        VStack {
            Spacer()
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundColor(.white)
                    .font(.caption)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.caption)
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .background(backgroundColor.opacity(0.95))
            .cornerRadius(20)
            .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 4)
            .padding(.bottom, 16)
            .padding(.horizontal, 16)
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
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showPicker = false
                    }
                }
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    NoProfilePickerRowView(
                        isSelected: selectedProfile == nil,
                        onTap: {
                            onProfileSelected(nil)
                        }
                    )

                    if !profiles.isEmpty {
                        Divider()
                            .padding(.horizontal, 12)
                    }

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

                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showPicker = false
                        }
                        onManageProfiles()
                    }) {
                        HStack {
                            Image(systemName: "gearshape")
                                .font(.system(size: 14))
                                .accessibilityHidden(true)
                            Text("Manage Profiles")
                                .font(.system(size: 14, weight: .medium))
                            Spacer()
                            Image(systemName: "arrow.up.forward")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .accessibilityHidden(true)
                        }
                        .foregroundColor(.primary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .accessibilityHint("Opens InstaReply to manage your profiles")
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
    }
}

struct NoProfilePickerRowView: View {
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.rectangle")
                    .font(.system(size: 14))
                    .foregroundColor(.keyboardKeyText)
                    .frame(width: 28, height: 28)
                    .background(Color(.systemGray5))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("No Profile")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)
                    Text("Use general reply settings")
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
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ProfilePickerRowView: View {
    let profile: UserProfile
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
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
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Compact Toolbar

struct CompactToolbarView: View {
    let selectedProfile: UserProfile?
    let profiles: [UserProfile]
    let isLoadingProfiles: Bool
    @Binding var isGenerating: Bool
    @Binding var showProfilePicker: Bool
    let onGenerateTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2) {
                Button(action: toggleProfilePicker) {
                    HStack(spacing: 6) {
                        profileIcon

                        if isLoadingProfiles && profiles.isEmpty {
                            ProgressView()
                                .scaleEffect(0.7)
                            Text("Loading")
                                .font(.system(size: 15, weight: .regular))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        } else {
                            Text(selectedProfile?.name ?? "No Profile")
                                .font(.system(size: 15, weight: .regular))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 84, alignment: .leading)
                        }
                    }
                    .padding(.leading, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selectedProfile?.name ?? "No Profile")
                .accessibilityValue(showProfilePicker ? "Expanded" : "Collapsed")
                .accessibilityHint("Shows the list of reply profiles")

                Button(action: toggleProfilePicker) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color.keyboardKeyText.opacity(0.55))
                        .frame(width: 24, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Choose profile")
                .accessibilityValue(showProfilePicker ? "Expanded" : "Collapsed")
                .accessibilityHint("Shows the list of reply profiles")
                .buttonStyle(.plain)
            }

            Spacer()

            Button(action: onGenerateTap) {
                Group {
                    if isGenerating {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(0.7)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
                .foregroundColor(.white)
                .frame(width: 36, height: 36)
                .background(isGenerating ? Color.gray : Color.brandPrimary)
                .clipShape(Circle())
            }
            .accessibilityLabel(isGenerating ? "Generating reply" : "Generate reply")
            .accessibilityHint("Generates a reply to the text on your clipboard and inserts it")
            .disabled(isGenerating)
            .buttonStyle(.plain)
        }
    }

    private func toggleProfilePicker() {
        triggerHaptic()
        withAnimation(.easeInOut(duration: 0.2)) {
            showProfilePicker.toggle()
        }
    }

    @ViewBuilder
    private var profileIcon: some View {
        if let profile = selectedProfile {
            Image(systemName: profile.preset.icon)
                .font(.system(size: 16))
                .foregroundColor(.keyboardKeyText)
                .frame(width: 24, height: 32)
        } else {
            Image(systemName: "person.crop.rectangle")
                .font(.system(size: 16))
                .foregroundColor(Color.keyboardKeyText.opacity(0.6))
                .frame(width: 24, height: 32)
        }
    }

}

// MARK: - Keyboard Colors

extension Color {
    // Native iOS keyboard colors - adaptive for light/dark mode.
    static let keyboardLetterKey = Color(UIColor { traitCollection in
        if traitCollection.userInterfaceStyle == .dark {
            return UIColor(red: 0.26, green: 0.26, blue: 0.28, alpha: 1.0)
        } else {
            return UIColor.white
        }
    })

    static let keyboardKeyText = Color(UIColor { traitCollection in
        if traitCollection.userInterfaceStyle == .dark {
            return UIColor.white
        } else {
            return UIColor.black
        }
    })
}
