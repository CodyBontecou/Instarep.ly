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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        // The keyboard extension has a fixed height, so cap scaling to keep the toolbar and picker usable.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .overlay(keyboardOverlays)
        .task {
            await loadCachedProfiles()
            await loadProfilesAsync()
        }
    }

    private var keyboardOverlays: some View {
        KeyboardOverlays(
            showSuccess: showSuccess,
            errorMessage: errorMessage,
            profiles: profiles,
            selectedProfile: selectedProfile,
            showProfilePicker: $showProfilePicker,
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

        withMotionAnimation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion) {
            showProfilePicker = false
        }
    }
}
