//
//  SettingsView.swift
//  Instarep.ly
//
//  Settings and configuration view
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var apiKey: String = ""
    @State private var settings: ReplySettings = ReplySettings(
        preset: .friendlyConversational,
        maxLength: 100,
        includeEmojis: true,
        customPrompt: nil,
        autoGenerateOnPaste: true
    )
    @State private var isValidating = false
    @State private var validationMessage: String?
    @State private var showingAPIKey = false

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared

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

                // Keyboard Permissions Section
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

                // Reply Settings Section
                Section {
                    NavigationLink(destination: presetPickerView) {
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
                    }

                    Toggle("Include Emojis", isOn: $settings.includeEmojis)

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
                    Toggle("Auto-Generate on Paste", isOn: $settings.autoGenerateOnPaste)
                } header: {
                    Text("Keyboard Behavior")
                } footer: {
                    Text("When enabled, replies will be automatically generated when you paste a comment into the keyboard.")
                }

                Section {
                    TextEditor(text: Binding(
                        get: { settings.customPrompt ?? "" },
                        set: { settings.customPrompt = $0.isEmpty ? nil : $0 }
                    ))
                    .frame(minHeight: 100)
                } header: {
                    Text("Custom Instructions (Optional)")
                } footer: {
                    Text("Add specific instructions about your brand voice, topics to avoid, or any other preferences.")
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
                            autoGenerateOnPaste: true
                        )
                        saveSettings()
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
