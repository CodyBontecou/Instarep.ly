//
//  SettingsView.swift
//  Instarep.ly
//
//  Settings and configuration view
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var storeKitService = StoreKitService.shared

    @State private var apiKey: String = ""
    @State private var settings: ReplySettings = ReplySettings(
        preset: .friendlyConversational,
        maxLength: 100,
        includeEmojis: true,
        customPrompt: nil,
        autoGenerateOnPaste: true,
        replaceEntireInputOnRegenerate: true
    )
    @State private var isValidating = false
    @State private var validationMessage: String?
    @State private var showingAPIKey = false
    @State private var showingPaywall = false
    @State private var shouldShowPermissionsPrompt = true

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared
    private let authService = AuthService.shared
    private let permissionsChecker = KeyboardPermissionsChecker.shared

    var onSignOut: (() -> Void)? = nil

    var body: some View {
        NavigationView {
            Form {
                // API Key Section (only shown when using direct OpenAI mode)
                if openAI.isAPIKeyRequired {
                    Section {
                    HStack {
                        if showingAPIKey {
                            TextField("sk-...", text: $apiKey)
                                .autocapitalization(.none)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("sk-...", text: $apiKey)
                                .autocapitalization(.none)
                                .autocorrectionDisabled()
                        }

                        Button(action: { showingAPIKey.toggle() }) {
                            Image(systemName: showingAPIKey ? "eye.slash.fill" : "eye.fill")
                                .foregroundColor(.secondary)
                        }
                    }

                    Button(action: validateAndSaveAPIKey) {
                        HStack {
                            if isValidating {
                                ProgressView()
                            } else {
                                Text("Validate & Save API Key")
                            }
                        }
                    }
                    .disabled(apiKey.isEmpty || isValidating)

                    if let message = validationMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundColor(message.contains("Success") ? .green : .red)
                    }

                    Link("Get API Key from OpenAI", destination: URL(string: "https://platform.openai.com/api-keys")!)
                        .font(.caption)
                } header: {
                    Text("OpenAI API Key")
                } footer: {
                    Text("Your API key is stored securely and only used for generating replies. Never shared with anyone.")
                }
                }

                // Keyboard Permissions Section (only shown when not configured)
                if shouldShowPermissionsPrompt {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundColor(.blue)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Clipboard Access")
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text("iOS will ask for paste permission each time you paste a comment unless \"Allow Full Access\" is enabled for the keyboard.")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }

                            Button(action: {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }) {
                                Label("Open Keyboard Settings", systemImage: "gear")
                                    .font(.caption)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.blue.opacity(0.1))
                                    .foregroundColor(.blue)
                                    .cornerRadius(6)
                            }
                        }
                    } header: {
                        Text("Keyboard Permissions")
                    } footer: {
                        Text("Full Access is required for network requests to generate replies and to avoid repeated paste permission prompts.")
                    }
                }

                // Reply Settings Section
                Section {
                    // Reply Style Preset (Premium)
                    NavigationLink(destination: presetPickerView) {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(settings.preset.rawValue)
                                        .font(.body)
                                    Text(settings.preset.description)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            } icon: {
                                Image(systemName: settings.preset.icon)
                                    .foregroundColor(.blue)
                            }

                            Spacer()

                            if !storeKitService.isSubscribed {
                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                    .foregroundColor(.orange)
                            }
                        }
                    }
                    .opacity(storeKitService.isSubscribed ? 1.0 : 0.6)

                    // Include Emojis (Free)
                    Toggle("Include Emojis", isOn: $settings.includeEmojis)

                    // Max Length (Premium)
                    if storeKitService.isSubscribed {
                        Stepper(value: $settings.maxLength, in: 50...280, step: 10) {
                            VStack(alignment: .leading) {
                                Text("Max Length")
                                Text("\(settings.maxLength) characters")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    } else {
                        Button(action: {
                            showingPaywall = true
                        }) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("Max Length")
                                        .foregroundColor(.primary)
                                    Text("\(settings.maxLength) characters")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }

                                Spacer()

                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                    .foregroundColor(.orange)
                            }
                        }
                        .opacity(0.6)
                    }
                } header: {
                    Text("Reply Style")
                } footer: {
                    Text("Choose how your replies will sound and feel. Each style has a unique personality.")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Auto-Generate on Paste", isOn: $settings.autoGenerateOnPaste)
                        Text("Automatically generate replies when pasting a comment.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, 0)
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Replace Input on Regenerate", isOn: $settings.replaceEntireInputOnRegenerate)
                        Text("Clear the entire text field when regenerating a reply.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, 0)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Keyboard Behavior")
                }

                // Custom Instructions Section (Premium)
                Section {
                    if storeKitService.isSubscribed {
                        TextEditor(text: Binding(
                            get: { settings.customPrompt ?? "" },
                            set: { settings.customPrompt = $0.isEmpty ? nil : $0 }
                        ))
                        .frame(minHeight: 100)
                    } else {
                        Button(action: {
                            showingPaywall = true
                        }) {
                            HStack {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Custom Instructions")
                                        .font(.subheadline)
                                        .foregroundColor(.primary)
                                    Text("Add specific instructions about your brand voice, topics to avoid, or any other preferences.")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer()

                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                    .foregroundColor(.orange)
                            }
                            .padding(.vertical, 8)
                        }
                        .opacity(0.6)
                    }
                } header: {
                    HStack {
                        Text("Custom Instructions")
                        if !storeKitService.isSubscribed {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }
                    }
                } footer: {
                    if !storeKitService.isSubscribed {
                        Text("Upgrade to Premium to personalize AI behavior to match your voice.")
                    } else {
                        Text("Add specific instructions about your brand voice, topics to avoid, or any other preferences.")
                    }
                }

                // About Section
                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("Replies Generated")
                        Spacer()
                        Text("\(storage.getUsageCount())")
                            .foregroundColor(.secondary)
                    }

                    Button("Reset Settings", role: .destructive) {
                        settings = ReplySettings(
                            preset: .friendlyConversational,
                            maxLength: 100,
                            includeEmojis: true,
                            customPrompt: nil,
                            autoGenerateOnPaste: true,
                            replaceEntireInputOnRegenerate: true
                        )
                        saveSettings()
                    }

                    if !openAI.isAPIKeyRequired {
                        Button("Log out", role: .destructive) {
                            authService.signOut()
                            onSignOut?()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        saveSettings()
                        dismiss()
                    }
                }
            }
            .onAppear {
                loadSettings()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                // Refresh permissions status when user returns from Settings
                shouldShowPermissionsPrompt = permissionsChecker.shouldShowPermissionsPrompt()
            }
            .sheet(isPresented: $showingPaywall) {
                PaywallView(onSubscribed: {
                    // Refresh subscription status after successful purchase
                    Task {
                        await storeKitService.updateSubscriptionStatus()
                    }
                })
            }
        }
    }

    private var presetPickerView: some View {
        List {
            ForEach(ReplyPreset.allCases, id: \.self) { preset in
                Button(action: {
                    // If user is not subscribed and trying to select a non-default preset, show paywall
                    if !storeKitService.isSubscribed && preset != .friendlyConversational {
                        showingPaywall = true
                    } else {
                        // Free users can select default, subscribers can select any
                        settings.preset = preset
                        saveSettings() // Save immediately when preset changes
                    }
                }) {
                    HStack {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(preset.rawValue)
                                    .font(.body)
                                    .foregroundColor(.primary)
                                Text(preset.description)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: preset.icon)
                                .foregroundColor(.blue)
                        }

                        Spacer()

                        // Show lock icon for non-default presets if not subscribed
                        if !storeKitService.isSubscribed && preset != .friendlyConversational {
                            Image(systemName: "lock.fill")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }

                        if settings.preset == preset {
                            Image(systemName: "checkmark")
                                .foregroundColor(.blue)
                        }
                    }
                }
            }
        }
        .navigationTitle("Reply Style")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func loadSettings() {
        if let savedKey = storage.getAPIKey() {
            apiKey = savedKey
        }
        settings = storage.getSettings()

        // Check if we should show the permissions prompt
        shouldShowPermissionsPrompt = permissionsChecker.shouldShowPermissionsPrompt()
    }

    private func saveSettings() {
        storage.saveSettings(settings)
    }

    private func validateAndSaveAPIKey() {
        guard !apiKey.isEmpty else { return }

        isValidating = true
        validationMessage = nil

        Task {
            do {
                let isValid = try await openAI.validateAPIKey(apiKey)
                await MainActor.run {
                    if isValid {
                        storage.saveAPIKey(apiKey)
                        validationMessage = "Success! API key is valid and saved."
                    }
                    isValidating = false
                }
            } catch {
                await MainActor.run {
                    validationMessage = "Error: \(error.localizedDescription)"
                    isValidating = false
                }
            }
        }
    }
}

#Preview {
    SettingsView()
}
