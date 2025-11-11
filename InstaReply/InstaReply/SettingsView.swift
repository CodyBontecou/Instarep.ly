//
//  SettingsView.swift
//  Instarep.ly
//
//  Settings and configuration view
//

import SwiftUI

struct SettingsView: View {
    @Binding var showCreateProfileFromDeepLink: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var storeKitService = StoreKitService.shared
    @EnvironmentObject private var localizationManager: LocalizationManager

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
    @State private var showingDeleteAccountAlert = false
    @State private var showingDeleteAccountConfirmation = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @State private var navigateToProfiles = false
    @State private var showingFeedback = false

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared
    private let authService = AuthService.shared
    private let permissionsChecker = KeyboardPermissionsChecker.shared

    var onSignOut: (() -> Void)? = nil

    var body: some View {
        NavigationStack {
            Form {
                // Language Selection Section
                Section {
                    Picker("", selection: $localizationManager.currentLanguage) {
                        ForEach(AppLanguage.allCases) { language in
                            HStack {
                                Text(language.flag)
                                Text(language.rawValue)
                            }
                            .tag(language)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    .labelsHidden()
                } header: {
                    Text("language.title".localized)
                } footer: {
                    Text("language.footer".localized)
                }

                // Profiles Section
                Section {
                    NavigationLink(
                        destination: ProfilesView(showCreateProfileOnAppear: $showCreateProfileFromDeepLink),
                        isActive: $navigateToProfiles
                    ) {
                        Label("Profiles", systemImage: "person.crop.rectangle.stack")
                    }
                } header: {
                    Text("Profiles")
                } footer: {
                    Text("Manage multiple profiles with different styles and custom prompts")
                }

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
                                Text("api_key.validate".localized)
                            }
                        }
                    }
                    .disabled(apiKey.isEmpty || isValidating)

                    if let message = validationMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundColor(message.contains("Success") ? .green : .red)
                    }

                    Link("api_key.get_key".localized, destination: URL(string: "https://platform.openai.com/api-keys")!)
                        .font(.caption)
                } header: {
                    Text("api_key.title".localized)
                } footer: {
                    Text("api_key.footer".localized)
                }
                }

                // Keyboard Permissions Section - Always show status
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: shouldShowPermissionsPrompt ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundColor(shouldShowPermissionsPrompt ? .orange : .green)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(shouldShowPermissionsPrompt ? "permissions.required".localized : "permissions.enabled".localized)
                                    .font(.subheadline)
                                    .fontWeight(.medium)

                                if shouldShowPermissionsPrompt {
                                    Text("permissions.enable_message".localized)
                                        .font(.caption)
                                        .foregroundColor(.secondary)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 4) {
                                            Image(systemName: "sparkles")
                                                .font(.caption2)
                                            Text("permissions.feature.ai".localized)
                                                .font(.caption2)
                                        }
                                        HStack(spacing: 4) {
                                            Image(systemName: "doc.on.clipboard")
                                                .font(.caption2)
                                            Text("permissions.feature.clipboard".localized)
                                                .font(.caption2)
                                        }
                                        HStack(spacing: 4) {
                                            Image(systemName: "chart.bar")
                                                .font(.caption2)
                                            Text("permissions.feature.stats".localized)
                                                .font(.caption2)
                                        }
                                    }
                                    .foregroundColor(.secondary)
                                    .padding(.top, 4)
                                } else {
                                    Text("permissions.all_unlocked".localized)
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
                                Label("permissions.open_settings".localized, systemImage: "gear")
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
                    Text("permissions.title".localized)
                } footer: {
                    if shouldShowPermissionsPrompt {
                        Text("permissions.footer_prompt".localized)
                    } else {
                        Text("permissions.footer_enabled".localized)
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
                    Toggle("reply_style.include_emojis".localized, isOn: $settings.includeEmojis)

                    // Max Length
                    Stepper(value: $settings.maxLength, in: 50...280, step: 10) {
                        VStack(alignment: .leading) {
                            Text("reply_style.max_length".localized)
                            Text("reply_style.characters".localized(settings.maxLength))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                } header: {
                    Text("reply_style.title".localized)
                } footer: {
                    Text("reply_style.footer".localized)
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("keyboard.auto_generate".localized, isOn: $settings.autoGenerateOnPaste)
                        Text("keyboard.auto_generate.desc".localized)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, 0)
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("keyboard.replace_on_regenerate".localized, isOn: $settings.replaceEntireInputOnRegenerate)
                        Text("keyboard.replace_on_regenerate.desc".localized)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, 0)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("keyboard.title".localized)
                }

                // Custom Instructions Section
                Section {
                    TextEditor(text: Binding(
                        get: { settings.customPrompt ?? "" },
                        set: { settings.customPrompt = $0.isEmpty ? nil : $0 }
                    ))
                    .frame(minHeight: 100)
                } header: {
                    Text("custom_instructions.title".localized)
                } footer: {
                    Text("custom_instructions.footer".localized)
                }

                // Privacy & Data Section
                Section(header: Text("privacy.title".localized)) {
                    Toggle(isOn: $hasDataProcessingConsent) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("privacy.ai_generation".localized)
                            Text("privacy.ai_generation.desc".localized)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .onChange(of: hasDataProcessingConsent) { newValue in
                        storage.saveDataProcessingConsent(newValue)
                    }

                    if let consentDate = storage.getConsentTimestamp() {
                        HStack {
                            Text("privacy.consent_given".localized)
                            Spacer()
                            Text(consentDate, style: .date)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Link("privacy.openai_policy".localized, destination: URL(string: "https://openai.com/privacy")!)
                        .font(.caption)
                }

                // Legal Section
                Section(header: Text("legal.title".localized)) {
                    Link(destination: URL(string: "https://isolated.tech/instareply/privacy")!) {
                        HStack {
                            Text("legal.privacy_policy".localized)
                            Spacer()
                            Image(systemName: "arrow.up.forward.square")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Link(destination: URL(string: "https://isolated.tech/instareply/terms")!) {
                        HStack {
                            Text("legal.terms_of_service".localized)
                            Spacer()
                            Image(systemName: "arrow.up.forward.square")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // Feedback Section
                Section {   
                    Button {
                        showingFeedback = true
                    } label: {
                        HStack {
                            Label("Give Feedback", systemImage: "bubble.left.and.bubble.right")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .foregroundColor(.primary)
                } header: {
                    Text("Feedback")
                } footer: {
                    Text("Share your ideas and vote on features")
                }

                // About Section
                Section("about.title".localized) {
                    HStack {
                        Text("about.version".localized)
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("about.replies_generated".localized)
                        Spacer()
                        Text("\(storage.getUsageCount())")
                            .foregroundColor(.secondary)
                    }

                    Button("about.reset_settings".localized, role: .destructive) {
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
                        Button("about.log_out".localized, role: .destructive) {
                            authService.signOut()
                            onSignOut?()
                            dismiss()
                        }

                        Button("account.delete_account".localized, role: .destructive) {
                            showingDeleteAccountAlert = true
                        }
                        .disabled(isDeletingAccount)
                    }
                }
            }
            .frame(maxWidth: horizontalSizeClass == .regular ? 600 : .infinity)
            .frame(maxWidth: .infinity)
            .navigationTitle("settings.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("settings.cancel".localized) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("settings.save".localized) {
                        saveSettings()
                        dismiss()
                    }
                }
            }
            .onAppear {
                loadSettings()

                // Check if we should navigate to profiles on appear
                if showCreateProfileFromDeepLink {
                    // Delay slightly to let the view hierarchy settle
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        navigateToProfiles = true
                    }
                }
            }
            .onChange(of: showCreateProfileFromDeepLink) { newValue in
                if newValue {
                    // Navigate to profiles when deep link triggers it
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        navigateToProfiles = true
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                // Refresh permissions status when user returns from Settings
                shouldShowPermissionsPrompt = permissionsChecker.shouldShowPermissionsPrompt()
            }
            .sheet(isPresented: $showingPaywall) {
                PaywallView(onPurchased: {
                    // Purchase completed - notify ContentView to refresh stats
                    NotificationCenter.default.post(name: NSNotification.Name("CreditPurchaseCompleted"), object: nil)
                })
            }
            .sheet(isPresented: $showingFeedback) {
                UserJotFeedbackView()
            }
            .alert("account.delete_warning.title".localized, isPresented: $showingDeleteAccountAlert) {
                Button("common.cancel".localized, role: .cancel) { }
                Button("account.delete_warning.continue".localized, role: .destructive) {
                    showingDeleteAccountConfirmation = true
                }
            } message: {
                Text("account.delete_warning.message".localized)
            }
            .alert("account.delete_confirm.title".localized, isPresented: $showingDeleteAccountConfirmation) {
                Button("common.cancel".localized, role: .cancel) { }
                Button("account.delete_confirm.button".localized, role: .destructive) {
                    deleteAccount()
                }
            } message: {
                Text("account.delete_confirm.message".localized)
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
        .navigationTitle("reply_style.title".localized)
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
                        validationMessage = "api_key.success".localized
                    }
                    isValidating = false
                }
            } catch {
                await MainActor.run {
                    validationMessage = "common.error".localized + ": \(error.localizedDescription)"
                    isValidating = false
                }
            }
        }
    }

    private func deleteAccount() {
        isDeletingAccount = true
        deleteAccountError = nil

        Task {
            do {
                try await authService.deleteAccount()
                await MainActor.run {
                    // Account deleted successfully - the signOut() call in deleteAccount() handles cleanup
                    onSignOut?()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isDeletingAccount = false
                    deleteAccountError = error.localizedDescription
                    // Show error to user
                    print("Failed to delete account: \(error.localizedDescription)")
                }
            }
        }
    }
}

#Preview {
    SettingsView(showCreateProfileFromDeepLink: .constant(false))
        .environmentObject(LocalizationManager.shared)
}
