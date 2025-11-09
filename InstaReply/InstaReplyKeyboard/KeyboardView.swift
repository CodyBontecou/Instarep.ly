//
//  KeyboardView.swift
//  InstaReplyKeyboard
//
//  SwiftUI view for the custom keyboard
//

import SwiftUI
import UIKit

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

    @Environment(\.openURL) private var openURL

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared

    var body: some View {
        VStack(spacing: 0) {
            // Top Bar
            HStack(spacing: 8) {
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)

                Text("Instarep.ly")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                Spacer()

                // Usage Stats Display
                if let stats = userStats {
                    HStack(spacing: 4) {
                        // Show crown for users without purchased credits
                        if stats.creditBalance == 0 {
                            Button(action: {
                                if let url = URL(string: "instarep://premium") {
                                    openURL(url)
                                }
                            }) {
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
                            }
                        }

                        Text("\(stats.totalCreditsAvailable)")
                            .font(.system(size: 11))
                            .foregroundColor(stats.creditBalance > 0 ? .brandPrimary : .secondary)
                            .monospacedDigit()
                    }
                }

                // Language Selector Button
                Button(action: {
                    showLanguagePicker.toggle()
                }) {
                    Image(systemName: "globe")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Button(action: {
                    controller?.switchToNextKeyboard()
                }) {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.systemGray6))

            Divider()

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
                    controller: controller,
                    onStatsChanged: fetchUserStats
                )
                .onAppear {
                    print("✅ Keyboard: Authenticated - showing MainKeyboardView")
                    print("   isAPIKeyRequired: \(openAI.isAPIKeyRequired)")
                    print("   hasAuthToken: \(storage.hasAuthToken())")
                }
            }
        }
        .background(Color(.systemGray5))
        .overlay(
            // Language Picker Overlay
            Group {
                if showLanguagePicker {
                    ZStack {
                        // Dimmed background
                        Color.black.opacity(0.3)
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
                }
            }
        )
        .id(languageRefreshID) // Force view refresh when language changes
        .onAppear {
            fetchUserStats()
            loadSelectedLanguage()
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

    private func fetchUserStats() {
        // Only fetch stats if using backend mode and authenticated
        guard !openAI.isAPIKeyRequired, storage.hasAuthToken() else {
            return
        }

        // CHECK FULL ACCESS FIRST!
        // iOS keyboard extensions cannot make network requests without Full Access enabled
        guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
            print("[Stats] Cannot fetch: Full Access not enabled")
            userStats = nil
            return
        }

        Task {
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
                    return
                }

                // The API returns {"usage": {...}}
                struct UserStatsResponse: Codable {
                    let usage: UserUsageStats
                }

                let statsResponse = try JSONDecoder().decode(UserStatsResponse.self, from: data)
                await MainActor.run {
                    userStats = statsResponse.usage
                }
            } catch {
                print("Failed to fetch user stats in keyboard: \(error)")
                // Don't show error to user, just silently fail
            }
        }
    }
}

// MARK: - Main Keyboard View

struct MainKeyboardView: View {
    @Binding var commentText: String
    @Binding var isGenerating: Bool
    @Binding var errorMessage: String?
    @Binding var showSuccess: Bool
    @State private var showInsufficientCreditsError = false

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
                .cornerRadius(6)
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }

            // Comment Input Area
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("keyboard.comment_label".localized)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .onLongPressGesture(minimumDuration: 1.5) {
                            // Long press to toggle debug mode
                            showDebug.toggle()
                            debugStatus = "Debug toggled"
                        }

                    Spacer()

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
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(.systemGray4), lineWidth: 1)
                    )
                    .onChange(of: commentText) { _ in
                        errorMessage = nil
                        showSuccess = false
                        hasGeneratedReply = false
                        showInsufficientCreditsError = false
                    }

                // Paste Button
                Button(action: pasteFromClipboard) {
                    Label("keyboard.paste_button".localized, systemImage: "doc.on.clipboard")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.brandLight.opacity(0.2))
                        .foregroundColor(.brandPrimary)
                        .cornerRadius(6)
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
                    .cornerRadius(8)
                }
                .disabled(commentText.isEmpty || isGenerating)

                // Regenerate Button
                Button(action: regenerateReply) {
                    Image(systemName: "arrow.circlepath")
                        .frame(width: 44, height: 44)
                        .background(hasGeneratedReply && !isGenerating ? Color.brandPrimary : Color.gray)
                        .foregroundColor(.white)
                        .cornerRadius(8)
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
                        .cornerRadius(8)
                }
            }
            .padding(.horizontal, 12)

            // Status Messages
            if showSuccess {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.brandMedium)
                    Text("keyboard.success_message".localized)
                        .font(.caption)
                        .foregroundColor(.brandMedium)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(Color.brandMedium.opacity(0.1))
                .cornerRadius(8)
                .padding(.horizontal, 12)
            }

            if let error = errorMessage {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.brandError)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.brandError)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(Color.brandError.opacity(0.1))
                .cornerRadius(8)
                .padding(.horizontal, 12)
            }

            Spacer(minLength: 8)
        }
        .overlay(
            // Insufficient Credits Modal Overlay
            Group {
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
                        VStack {
                            InsufficientCreditsModal(
                                controller: controller,
                                showModal: $showInsufficientCreditsError
                            )
                            .padding(.horizontal, 12)
                            .padding(.top, 50) // Position similar to language picker

                            Spacer()
                        }
                    }
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: showInsufficientCreditsError)
                }
            }
        )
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                generateReply()
            }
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
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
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
            .cornerRadius(8)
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
        .background(Color(.systemGray5))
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
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)

                Spacer()

                Button(action: {
                    showPicker = false
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.systemGray6))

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
            let horizontalPadding: CGFloat = min(16, geometry.size.width * 0.04)
            let iconSize: CGFloat = min(40, geometry.size.width * 0.1)
            let buttonPadding: CGFloat = min(12, geometry.size.width * 0.03)

            VStack(spacing: 0) {
                // Header with close button
                HStack {
                    Text("Out of Credits")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.primary)
                        .minimumScaleFactor(0.8)
                        .lineLimit(1)

                    Spacer()

                    Button(action: {
                        showModal = false
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 10)
                .background(Color(.systemGray6))

                Divider()

                // Content
                VStack(spacing: 12) {
                    // Icon
                    Image(systemName: "creditcard.fill")
                        .font(.system(size: iconSize))
                        .foregroundColor(.orange)
                        .padding(.top, 8)

                    // Message
                    VStack(spacing: 6) {
                        Text("You've used all your free credits for today")
                            .font(.callout)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.8)
                            .lineLimit(2)

                        Text("Free credits reset daily at midnight UTC")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.8)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, horizontalPadding)

                    // CTA Button
                    Button(action: openPaywall) {
                        HStack(spacing: 6) {
                            Image(systemName: "cart.fill")
                                .font(.system(size: 14))
                            Text("Buy Credits")
                                .fontWeight(.semibold)
                                .font(.callout)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, buttonPadding)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.84, blue: 0.0),
                                    Color(red: 1.0, green: 0.75, blue: 0.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .foregroundColor(.white)
                        .cornerRadius(8)
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.bottom, 12)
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

#Preview {
    KeyboardView(controller: nil)
        .frame(height: 300)
}
