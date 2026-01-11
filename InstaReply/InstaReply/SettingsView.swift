//
//  SettingsView.swift
//  Instarep.ly
//
//  Settings and configuration view
//

import SwiftUI

// MARK: - Settings Card Style
struct SettingsCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Settings Row
struct SettingsRow: View {
    let icon: String
    let iconColor: Color
    let title: String
    var subtitle: String? = nil
    var trailing: AnyView? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        Button(action: { action?() }) {
            HStack(spacing: 14) {
                // Icon container
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(iconColor.opacity(0.15))
                        .frame(width: 36, height: 36)

                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(iconColor)
                }

                // Text content
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.primary)

                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                // Trailing content
                if let trailing = trailing {
                    trailing
                } else if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color(.tertiaryLabel))
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }
}

// MARK: - Section Header
struct SettingsSectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.secondary)
            .tracking(0.5)
            .padding(.horizontal, 4)
    }
}

// MARK: - Permission Banner
struct PermissionBanner: View {
    let isEnabled: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(isEnabled ? Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                        .frame(width: 44, height: 44)

                    Image(systemName: isEnabled ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(isEnabled ? .green : .orange)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(isEnabled ? "permissions.enabled".localized : "permissions.required".localized)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)

                    Text(isEnabled ? "permissions.all_unlocked".localized : "permissions.enable_message".localized)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                Spacer()

                if !isEnabled {
                    Text("Fix")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.brandPrimary)
                        .clipShape(Capsule())
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isEnabled ? Color.green.opacity(0.08) : Color.orange.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isEnabled ? Color.green.opacity(0.2) : Color.orange.opacity(0.2), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(isEnabled)
    }
}

// MARK: - Toggle Row
struct SettingsToggleRow: View {
    let icon: String
    let iconColor: Color
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconColor.opacity(0.15))
                    .frame(width: 36, height: 36)

                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(iconColor)
            }

            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.primary)

            Spacer()

            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(.brandPrimary)
        }
    }
}

// MARK: - Main Settings View
struct SettingsView: View {
    @Binding var showCreateProfileFromDeepLink: Bool
    @Binding var showProfilesFromDeepLink: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var storeKitService = StoreKitService.shared
    @EnvironmentObject private var localizationManager: LocalizationManager

    @State private var settings: ReplySettings = ReplySettings(
        preset: .friendlyConversational,
        maxLength: 100,
        includeEmojis: true,
        customPrompt: nil,
        autoGenerateOnPaste: true,
        replaceEntireInputOnRegenerate: true
    )
    @State private var showingPaywall = false
    @State private var shouldShowPermissionsPrompt = true
    @State private var showingDeleteAccountAlert = false
    @State private var showingDeleteAccountConfirmation = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @State private var navigateToProfiles = false
    @State private var showingFeedback = false
    @State private var showLanguagePicker = false

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared
    private let authService = AuthService.shared
    private let permissionsChecker = KeyboardPermissionsChecker.shared

    var onSignOut: (() -> Void)? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Permission Banner (only when needed)
                    PermissionBanner(
                        isEnabled: !shouldShowPermissionsPrompt,
                        onTap: {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    )
                    .padding(.top, 8)

                    // Quick Actions
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsSectionHeader(title: "Quick Access")

                        SettingsCard {
                            VStack(spacing: 0) {
                                NavigationLink(
                                    destination: ProfilesView(showCreateProfileOnAppear: $showCreateProfileFromDeepLink),
                                    isActive: $navigateToProfiles
                                ) {
                                    SettingsRow(
                                        icon: "person.crop.rectangle.stack.fill",
                                        iconColor: .brandPrimary,
                                        title: "Profiles",
                                        subtitle: "Reply styles & preferences"
                                    )
                                }
                                .buttonStyle(.plain)
                                .foregroundColor(.primary)

                                Divider()
                                    .padding(.leading, 50)
                                    .padding(.vertical, 12)

                                SettingsRow(
                                    icon: "globe",
                                    iconColor: .brandPrimary,
                                    title: "language.title".localized,
                                    subtitle: localizationManager.currentLanguage.flag + " " + localizationManager.currentLanguage.rawValue,
                                    action: { showLanguagePicker = true }
                                )
                            }
                        }
                    }

                    // Keyboard Behavior
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsSectionHeader(title: "keyboard.title".localized)

                        SettingsCard {
                            VStack(spacing: 16) {
                                SettingsToggleRow(
                                    icon: "sparkles",
                                    iconColor: .brandPrimary,
                                    title: "keyboard.auto_generate".localized,
                                    isOn: $settings.autoGenerateOnPaste
                                )

                                Divider()
                                    .padding(.leading, 50)

                                SettingsToggleRow(
                                    icon: "arrow.triangle.2.circlepath",
                                    iconColor: .brandPrimary,
                                    title: "keyboard.replace_on_regenerate".localized,
                                    isOn: $settings.replaceEntireInputOnRegenerate
                                )
                            }
                        }
                    }

                    // Support & Feedback
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsSectionHeader(title: "Support")

                        SettingsCard {
                            SettingsRow(
                                icon: "bubble.left.and.bubble.right.fill",
                                iconColor: .brandPrimary,
                                title: "Give Feedback",
                                subtitle: "Ideas, bugs & feature requests",
                                action: { showingFeedback = true }
                            )
                        }
                    }

                    // Legal Links
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsSectionHeader(title: "legal.title".localized)

                        SettingsCard {
                            VStack(spacing: 0) {
                                Link(destination: URL(string: "https://openai.com/privacy")!) {
                                    SettingsRow(
                                        icon: "brain",
                                        iconColor: .secondary,
                                        title: "privacy.openai_policy".localized,
                                        trailing: AnyView(
                                            Image(systemName: "arrow.up.forward")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(Color(.tertiaryLabel))
                                        )
                                    )
                                }
                                .buttonStyle(.plain)

                                Divider()
                                    .padding(.leading, 50)
                                    .padding(.vertical, 12)

                                Link(destination: URL(string: "https://isolated.tech/instareply/privacy")!) {
                                    SettingsRow(
                                        icon: "hand.raised.fill",
                                        iconColor: .secondary,
                                        title: "legal.privacy_policy".localized,
                                        trailing: AnyView(
                                            Image(systemName: "arrow.up.forward")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(Color(.tertiaryLabel))
                                        )
                                    )
                                }
                                .buttonStyle(.plain)

                                Divider()
                                    .padding(.leading, 50)
                                    .padding(.vertical, 12)

                                Link(destination: URL(string: "https://isolated.tech/instareply/terms")!) {
                                    SettingsRow(
                                        icon: "doc.text.fill",
                                        iconColor: .secondary,
                                        title: "legal.terms_of_service".localized,
                                        trailing: AnyView(
                                            Image(systemName: "arrow.up.forward")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(Color(.tertiaryLabel))
                                        )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // App Info
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsSectionHeader(title: "about.title".localized)

                        HStack(spacing: 24) {
                            // Version pill
                            VStack(spacing: 4) {
                                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundColor(.primary)
                                Text("Version")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                            // Replies count pill
                            VStack(spacing: 4) {
                                Text("\(storage.getUsageCount())")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundColor(.brandPrimary)
                                Text("Replies")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }

                    // Account Actions
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsSectionHeader(title: "Account")

                        SettingsCard {
                            VStack(spacing: 0) {
                                SettingsRow(
                                    icon: "arrow.counterclockwise",
                                    iconColor: .secondary,
                                    title: "about.reset_settings".localized,
                                    action: {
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
                                )

                                Divider()
                                    .padding(.leading, 50)
                                    .padding(.vertical, 12)

                                SettingsRow(
                                    icon: "rectangle.portrait.and.arrow.right",
                                    iconColor: .red,
                                    title: "about.log_out".localized,
                                    action: {
                                        authService.signOut()
                                        onSignOut?()
                                        dismiss()
                                    }
                                )

                                Divider()
                                    .padding(.leading, 50)
                                    .padding(.vertical, 12)

                                SettingsRow(
                                    icon: "trash.fill",
                                    iconColor: .red,
                                    title: "account.delete_account".localized,
                                    action: { showingDeleteAccountAlert = true }
                                )
                                .disabled(isDeletingAccount)
                            }
                        }
                    }

                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .background(Color(.systemGroupedBackground))
            .frame(maxWidth: horizontalSizeClass == .regular ? 600 : .infinity)
            .frame(maxWidth: .infinity)
            .navigationTitle("settings.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("settings.cancel".localized) {
                        dismiss()
                    }
                    .foregroundColor(.primary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("settings.save".localized) {
                        saveSettings()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                }
            }
            .onAppear {
                loadSettings()

                // Check if we should navigate to profiles on appear
                if showCreateProfileFromDeepLink || showProfilesFromDeepLink {
                    // Delay slightly to let the view hierarchy settle
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        navigateToProfiles = true
                        // Reset the showProfilesFromDeepLink flag (showCreateProfileFromDeepLink is handled by ProfilesView)
                        if showProfilesFromDeepLink {
                            showProfilesFromDeepLink = false
                        }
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
            .onChange(of: showProfilesFromDeepLink) { newValue in
                if newValue {
                    // Navigate to profiles when deep link triggers it
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        navigateToProfiles = true
                        showProfilesFromDeepLink = false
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
            .sheet(isPresented: $showLanguagePicker) {
                LanguagePickerSheet(selectedLanguage: $localizationManager.currentLanguage)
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

    private func loadSettings() {
        settings = storage.getSettings()

        // Check if we should show the permissions prompt
        shouldShowPermissionsPrompt = permissionsChecker.shouldShowPermissionsPrompt()
    }

    private func saveSettings() {
        storage.saveSettings(settings)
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

// MARK: - Language Picker Sheet
struct LanguagePickerSheet: View {
    @Binding var selectedLanguage: AppLanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(AppLanguage.allCases) { language in
                    Button {
                        selectedLanguage = language
                        dismiss()
                    } label: {
                        HStack(spacing: 14) {
                            Text(language.flag)
                                .font(.system(size: 28))

                            Text(language.rawValue)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(.primary)

                            Spacer()

                            if selectedLanguage == language {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.primary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("language.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

#Preview {
    SettingsView(
        showCreateProfileFromDeepLink: .constant(false),
        showProfilesFromDeepLink: .constant(false)
    )
    .environmentObject(LocalizationManager.shared)
}
