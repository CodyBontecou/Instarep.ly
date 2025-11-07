//
//  SettingsView.swift
//  Instarep.ly
//
//  Settings and configuration view
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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
    @State private var hasDataProcessingConsent = false

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared
    private let authService = AuthService.shared
    private let permissionsChecker = KeyboardPermissionsChecker.shared

    var onSignOut: (() -> Void)? = nil

    var body: some View {
        NavigationStack {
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

                // Keyboard Permissions Section - Always show status
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: shouldShowPermissionsPrompt ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundColor(shouldShowPermissionsPrompt ? .orange : .green)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(shouldShowPermissionsPrompt ? "Full Access Required" : "Full Access Enabled")
                                    .font(.subheadline)
                                    .fontWeight(.medium)

                                if shouldShowPermissionsPrompt {
                                    Text("Enable Full Access to unlock all features:")
                                        .font(.caption)
                                        .foregroundColor(.secondary)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 4) {
                                            Image(systemName: "sparkles")
                                                .font(.caption2)
                                            Text("AI reply generation")
                                                .font(.caption2)
                                        }
                                        HStack(spacing: 4) {
                                            Image(systemName: "doc.on.clipboard")
                                                .font(.caption2)
                                            Text("Clipboard access without prompts")
                                                .font(.caption2)
                                        }
                                        HStack(spacing: 4) {
                                            Image(systemName: "chart.bar")
                                                .font(.caption2)
                                            Text("Usage statistics")
                                                .font(.caption2)
                                        }
                                    }
                                    .foregroundColor(.secondary)
                                    .padding(.top, 4)
                                } else {
                                    Text("All keyboard features are unlocked and working.")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }

                        if shouldShowPermissionsPrompt {
                            Button(action: {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }) {
                                Label("Open Keyboard Settings", systemImage: "gear")
                                    .font(.caption)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.brandPrimary)
                                    .foregroundColor(.white)
                                    .cornerRadius(6)
                            }
                        }
                    }
                } header: {
                    Text("Keyboard Permissions")
                } footer: {
                    if shouldShowPermissionsPrompt {
                        Text("Go to Settings > Keyboard > Keyboards > InstaReply and enable \"Allow Full Access\" to unlock all features.")
                    } else {
                        Text("Full Access is enabled. Your privacy is protected - we never store keystrokes.")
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
                        }
                    }

                    // Include Emojis (Free)
                    Toggle("Include Emojis", isOn: $settings.includeEmojis)

                    // Max Length
                    Stepper(value: $settings.maxLength, in: 50...280, step: 10) {
                        VStack(alignment: .leading) {
                            Text("Max Length")
                            Text("\(settings.maxLength) characters")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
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

                // Custom Instructions Section
                Section {
                    TextEditor(text: Binding(
                        get: { settings.customPrompt ?? "" },
                        set: { settings.customPrompt = $0.isEmpty ? nil : $0 }
                    ))
                    .frame(minHeight: 100)
                } header: {
                    Text("Custom Instructions")
                } footer: {
                    Text("Add specific instructions about your brand voice, topics to avoid, or any other preferences.")
                }

                // Privacy & Data Section
                Section(header: Text("Privacy & Data")) {
                    Toggle(isOn: $hasDataProcessingConsent) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("AI Reply Generation")
                            Text("Allow comments to be processed by OpenAI")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .onChange(of: hasDataProcessingConsent) { newValue in
                        storage.saveDataProcessingConsent(newValue)
                    }

                    if let consentDate = storage.getConsentTimestamp() {
                        HStack {
                            Text("Consent given")
                            Spacer()
                            Text(consentDate, style: .date)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Link("OpenAI Privacy Policy", destination: URL(string: "https://openai.com/privacy")!)
                        .font(.caption)
                }

                // Legal Section
                Section(header: Text("Legal")) {
                    Link(destination: URL(string: "https://isolated.tech/instareply/privacy")!) {
                        HStack {
                            Text("Privacy Policy")
                            Spacer()
                            Image(systemName: "arrow.up.forward.square")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Link(destination: URL(string: "https://isolated.tech/instareply/terms")!) {
                        HStack {
                            Text("Terms of Service")
                            Spacer()
                            Image(systemName: "arrow.up.forward.square")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // About Section
                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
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
            .frame(maxWidth: horizontalSizeClass == .regular ? 600 : .infinity)
            .frame(maxWidth: .infinity)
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
                PaywallView(onPurchased: {
                    // Purchase completed
                })
            }
        }
    }

    private var presetPickerView: some View {
        List {
            ForEach(ReplyPreset.allCases, id: \.self) { preset in
                Button(action: {
                    settings.preset = preset
                    saveSettings() // Save immediately when preset changes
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
        hasDataProcessingConsent = storage.hasDataProcessingConsent()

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
