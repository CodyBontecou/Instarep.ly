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
            } else if openAI.isAPIKeyRequired && !storage.hasAPIKey() {
                // Direct mode requires API key
                NoAPIKeyView()
            } else {
                MainKeyboardView(
                    commentText: $commentText,
                    isGenerating: $isGenerating,
                    errorMessage: $errorMessage,
                    showSuccess: $showSuccess,
                    controller: controller,
                    onStatsChanged: fetchUserStats
                )
            }
        }
        .background(Color(.systemGray5))
        .onAppear {
            fetchUserStats()
        }
    }

    private func fetchUserStats() {
        // Only fetch stats if using backend mode and authenticated
        guard !openAI.isAPIKeyRequired, let token = storage.getAuthToken() else {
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
                    Text("Comment to Reply To:")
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
                    }

                // Paste Button
                Button(action: pasteFromClipboard) {
                    Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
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
                        Text(isGenerating ? "Generating..." : "Generate Reply")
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
                    Text("Reply inserted!")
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
                // Make consent errors tappable to open settings
                if error.contains("consent") || error.contains("Privacy") {
                    Button(action: {
                        if let url = URL(string: "instarep://privacy-settings") {
                            openURL(url)
                        }
                    }) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.brandError)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(error)
                                    .font(.caption)
                                    .foregroundColor(.brandError)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("Tap to open Settings")
                                    .font(.caption2)
                                    .foregroundColor(.brandPrimary)
                                    .fontWeight(.medium)
                            }
                            Spacer()
                            Image(systemName: "arrow.right.circle.fill")
                                .foregroundColor(.brandPrimary)
                                .font(.caption)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity)
                        .background(Color.brandError.opacity(0.1))
                        .cornerRadius(8)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .padding(.horizontal, 12)
                } else {
                    // Non-consent errors remain as static text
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
            }

            Spacer(minLength: 8)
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
            errorMessage = "AI generation requires consent. Please enable in Settings > Privacy & Data."
            return
        }

        debugStatus = "🚀 Generating reply..."
        errorMessage = nil
        showSuccess = false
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
                    errorMessage = error.localizedDescription
                    isGenerating = false
                    debugStatus = "❌ Error: \(error.localizedDescription)"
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
                    Text("Full Access Required")
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    Text("Enable in Settings > Keyboard to unlock:")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Image(systemName: "chart.bar")
                                .font(.caption2)
                            Text("Usage statistics")
                                .font(.caption2)
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.caption2)
                            Text("AI reply generation")
                                .font(.caption2)
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.caption2)
                            Text("Clipboard access")
                                .font(.caption2)
                        }
                    }
                    .foregroundColor(.secondary)
                    .padding(.top, 2)

                    Text("Go to: Settings > Keyboard > Keyboards > InstaReply")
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
                Text("API Key Required")
                    .font(.headline)

                Text("Please open the Instarep.ly app and add your OpenAI API key in Settings.")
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

#Preview {
    KeyboardView(controller: nil)
        .frame(height: 300)
}
