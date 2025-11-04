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

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared

    var body: some View {
        VStack(spacing: 0) {
            // Top Bar
            HStack {
                Text("Instarep.ly")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                Spacer()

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
                    controller: controller
                )
            }
        }
        .background(Color(.systemGray5))
    }
}

// MARK: - Main Keyboard View

struct MainKeyboardView: View {
    @Binding var commentText: String
    @Binding var isGenerating: Bool
    @Binding var errorMessage: String?
    @Binding var showSuccess: Bool

    weak var controller: KeyboardViewController?

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared

    var body: some View {
        VStack(spacing: 12) {
            // Comment Input Area
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Comment to Reply To:")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Spacer()

                    if !commentText.isEmpty {
                        Button(action: {
                            commentText = ""
                            errorMessage = nil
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
                    }

                // Paste Button
                Button(action: pasteFromClipboard) {
                    Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.blue.opacity(0.1))
                        .foregroundColor(.blue)
                        .cornerRadius(6)
                }

                // Full Access Help Text
                Text("Tip: Enable \"Allow Full Access\" in Settings → Keyboards → InstaReply to avoid repeated paste permissions")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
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
                    .background(commentText.isEmpty || isGenerating ? Color.gray : Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                }
                .disabled(commentText.isEmpty || isGenerating)

                // Clear Button
                Button(action: {
                    controller?.clearText()
                    showSuccess = false
                    errorMessage = nil
                }) {
                    Image(systemName: "trash")
                        .frame(width: 44, height: 44)
                        .background(Color(.systemGray4))
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }
            }
            .padding(.horizontal, 12)

            // Status Messages
            if showSuccess {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("Reply inserted!")
                        .font(.caption)
                        .foregroundColor(.green)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(Color.green.opacity(0.1))
                .cornerRadius(8)
                .padding(.horizontal, 12)
            }

            if let error = errorMessage {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(Color.red.opacity(0.1))
                .cornerRadius(8)
                .padding(.horizontal, 12)
            }

            Spacer(minLength: 8)
        }
    }

    private func pasteFromClipboard() {
        if let clipboardText = UIPasteboard.general.string {
            commentText = clipboardText
        }
    }

    private func generateReply() {
        guard !commentText.isEmpty else { return }

        errorMessage = nil
        showSuccess = false
        isGenerating = true

        Task {
            do {
                let reply = try await openAI.generateReply(for: commentText)

                await MainActor.run {
                    // Insert the reply into the text field
                    controller?.insertText(reply)

                    // Show success and reset
                    showSuccess = true
                    isGenerating = false

                    // Clear comment text after short delay
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        commentText = ""
                        showSuccess = false
                    }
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

// MARK: - No API Key View

struct NoAPIKeyView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "key.fill")
                .font(.system(size: 40))
                .foregroundColor(.orange)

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
