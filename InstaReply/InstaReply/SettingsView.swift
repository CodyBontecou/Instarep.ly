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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var localizationManager: LocalizationManager

    @State private var settings: ReplySettings = ReplySettings(
        preset: .friendlyConversational,
        maxLength: 100,
        includeEmojis: true,
        customPrompt: nil
    )
    @State private var showingPaywall = false
    @State private var showingDeleteAccountAlert = false
    @State private var showingDeleteAccountConfirmation = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @State private var showingFeedback = false
    @State private var showLanguagePicker = false
    @State private var isSyncing = false
    @State private var syncStatusMessage: String?

    private let storage = AppGroupStorage.shared
    private let authService = AuthService.shared
    @ObservedObject private var subscription = SubscriptionService.shared

    var onSignOut: (() -> Void)? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Subscription Status Section
                    subscriptionSection
                        .padding(.top, 8)

                    // Preferences
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsSectionHeader(title: "Preferences")

                        SettingsCard {
                            SettingsRow(
                                icon: "globe",
                                iconColor: .brandPrimary,
                                title: "language.title".localized,
                                subtitle: localizationManager.currentLanguage.flag + " " + localizationManager.currentLanguage.rawValue,
                                action: { showLanguagePicker = true }
                            )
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
                                            customPrompt: nil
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
            }
            .task {
                // Check subscription entitlements on appear
                await subscription.checkEntitlements()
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

    // MARK: - Subscription Section

    private var subscriptionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsSectionHeader(title: "Subscription")

            SettingsCard {
                VStack(spacing: 16) {
                    if subscription.isSubscribed {
                        // Subscribed state
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(Color.green.opacity(0.15))
                                    .frame(width: 48, height: 48)

                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundColor(.green)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text("Premium Active")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.primary)

                                Text("Unlimited AI replies")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }

                            Spacer()
                        }

                        HStack(spacing: 12) {
                            Button(action: {
                                if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                                    openURL(url)
                                }
                            }) {
                                HStack {
                                    Image(systemName: "arrow.up.forward.square")
                                        .font(.system(size: 14, weight: .semibold))
                                    Text("Manage")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color(.tertiarySystemFill))
                                .foregroundColor(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button(action: {
                                Task {
                                    isSyncing = true
                                    await subscription.forceSyncEntitlements()
                                    isSyncing = false
                                    syncStatusMessage = subscription.lastSyncSuccessful ? "Synced!" : "Sync failed"
                                    // Clear message after 3 seconds
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                                        syncStatusMessage = nil
                                    }
                                }
                            }) {
                                HStack {
                                    if isSyncing {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                            .font(.system(size: 14, weight: .semibold))
                                    }
                                    Text(syncStatusMessage ?? "Sync")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(subscription.lastSyncSuccessful ? Color.green.opacity(0.15) : Color(.tertiarySystemFill))
                                .foregroundColor(subscription.lastSyncSuccessful ? .green : .primary)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(isSyncing)
                        }
                    } else {
                        // Not subscribed state
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.brandPrimary.opacity(0.2), Color.brandMedium.opacity(0.1)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 48, height: 48)

                                Image(systemName: "sparkles")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundColor(.brandPrimary)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text("Start Free Trial")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.primary)

                                Text("7 days free, then unlimited replies")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }

                            Spacer()
                        }

                        Button(action: { showingPaywall = true }) {
                            HStack {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("Start 7-Day Free Trial")
                                    .font(.system(size: 14, weight: .bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.brandPrimary)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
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
