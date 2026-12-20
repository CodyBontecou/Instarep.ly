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
    @ScaledMetric(relativeTo: .callout) private var badgeSize: CGFloat = 36
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let icon: String
    let iconColor: Color
    let title: String
    var subtitle: String? = nil
    var trailing: AnyView? = nil
    var showsChevron: Bool = false
    var action: (() -> Void)? = nil

    var body: some View {
        Group {
            if let action {
                Button(action: action) {
                    rowContent
                }
                .buttonStyle(.plain)
            } else {
                rowContent
            }
        }
    }

    private var rowContent: some View {
        // At accessibility sizes, stack the icon, text and accessory so the text keeps the full width.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconColor.opacity(0.15))
                    .frame(width: badgeSize, height: badgeSize)

                Image(systemName: icon)
                    .font(.system(.callout, weight: .semibold))
                    .foregroundColor(iconColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.callout, weight: .medium))
                    .foregroundColor(.primary)

                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.system(.footnote))
                        .foregroundColor(.secondary)
                }
            }

            if !dynamicTypeSize.isAccessibilitySize {
                Spacer()
            }

            if let trailing = trailing {
                trailing
            } else if showsChevron || action != nil {
                Image(systemName: "chevron.right")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundColor(Color(.secondaryLabel))
            }
        }
    }
}

// MARK: - Section Header
struct SettingsSectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(.caption, weight: .semibold))
            .foregroundColor(.secondary)
            .tracking(0.5)
            .padding(.horizontal, 4)
    }
}

// MARK: - Permission Banner
struct PermissionBanner: View {
    @ScaledMetric(relativeTo: .title3) private var badgeSize: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let isEnabled: Bool
    let onTap: () -> Void

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        return Button(action: onTap) {
            layout {
                ZStack {
                    Circle()
                        .fill(isEnabled ? Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                        .frame(width: badgeSize, height: badgeSize)

                    Image(systemName: isEnabled ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(.title3, weight: .semibold))
                        .foregroundColor(isEnabled ? .green : .orange)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(isEnabled ? "permissions.enabled".localized : "permissions.required".localized)
                        .font(.system(.callout, weight: .semibold))
                        .foregroundColor(.primary)

                    Text(isEnabled ? "permissions.all_unlocked".localized : "permissions.enable_message".localized)
                        .font(.system(.footnote))
                        .foregroundColor(.secondary)
                }

                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer()
                }

                if !isEnabled {
                    Text("Fix")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.brandPrimary)
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
        .allowsHitTesting(!isEnabled)
    }
}

// MARK: - Main Settings View
struct SettingsView: View {
    @Binding var showCreateProfileFromDeepLink: Bool
    @Binding var showProfilesFromDeepLink: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var localizationManager: LocalizationManager
    @EnvironmentObject private var purchaseManager: PurchaseManager

    @State private var settings: ReplySettings = ReplySettings(
        preset: .friendlyConversational,
        maxLength: 100,
        includeEmojis: true,
        customPrompt: nil
    )
    @State private var shouldShowPermissionsPrompt = true
    @State private var navigateToProfiles = false
    @State private var showLanguagePicker = false
    @State private var showingPaywall = false

    private let storage = AppGroupStorage.shared
    private let permissionsChecker = KeyboardPermissionsChecker.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    PermissionBanner(
                        isEnabled: !shouldShowPermissionsPrompt,
                        onTap: {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    )
                    .padding(.top, 8)

                    monetizationSection
                    quickAccessSection
                    advancedSection
                    legalSection
                    appInfoSection
                    localDataSection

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
                openProfilesIfNeeded()
            }
            .onChange(of: showCreateProfileFromDeepLink) {
                if showCreateProfileFromDeepLink {
                    openProfilesIfNeeded()
                }
            }
            .onChange(of: showProfilesFromDeepLink) {
                if showProfilesFromDeepLink {
                    openProfilesIfNeeded()
                }
            }
            .navigationDestination(isPresented: $navigateToProfiles) {
                ProfilesView(showCreateProfileOnAppear: $showCreateProfileFromDeepLink)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                shouldShowPermissionsPrompt = permissionsChecker.shouldShowPermissionsPrompt()
            }
            .sheet(isPresented: $showLanguagePicker) {
                LanguagePickerSheet(selectedLanguage: $localizationManager.currentLanguage)
            }
            .sheet(isPresented: $showingPaywall) {
                PaywallView()
                    .environmentObject(purchaseManager)
            }
            .task {
                await purchaseManager.configure()
            }
        }
    }

    private var monetizationSection: some View {
        let access = purchaseManager.accessSnapshot

        return VStack(alignment: .leading, spacing: 12) {
            SettingsSectionHeader(title: "Unlimited")

            SettingsCard {
                SettingsRow(
                    icon: access.hasUnlockedUnlimited ? "checkmark.seal.fill" : "sparkles",
                    iconColor: access.hasUnlockedUnlimited ? .green : .brandPrimary,
                    title: access.hasUnlockedUnlimited ? "Unlimited Replies" : "20 Free Replies",
                    subtitle: monetizationSubtitle(for: access),
                    trailing: AnyView(monetizationTrailing(for: access)),
                    action: {
                        showingPaywall = true
                    }
                )
            }
        }
    }

    @ViewBuilder
    private func monetizationTrailing(for access: FreemiumAccessSnapshot) -> some View {
        if access.hasUnlockedUnlimited {
            Text("Unlocked")
                .font(.system(.caption, weight: .semibold))
                .foregroundColor(.green)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.green.opacity(0.12))
                .clipShape(Capsule())
        } else {
            Text("\(access.remainingFreeGenerations) left")
                .font(.system(.caption, weight: .semibold))
                .foregroundColor(.brandPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.brandPrimary.opacity(0.12))
                .clipShape(Capsule())
        }
    }

    private func monetizationSubtitle(for access: FreemiumAccessSnapshot) -> String {
        if access.hasUnlockedUnlimited {
            return "Unlocked forever"
        }

        if !access.isPersistentStoreAvailable {
            return "Counter unavailable — tap to check"
        }

        return "$9.99 one-time unlock after free replies"
    }

    private var quickAccessSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsSectionHeader(title: "Quick Access")

            SettingsCard {
                VStack(spacing: 0) {
                    Button {
                        navigateToProfiles = true
                    } label: {
                        SettingsRow(
                            icon: "person.crop.rectangle.stack.fill",
                            iconColor: .brandPrimary,
                            title: "Profiles",
                            subtitle: "Reply styles & preferences",
                            showsChevron: true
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
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsSectionHeader(title: "Advanced")

            SettingsCard {
                NavigationLink(destination: ModelSettingsView()) {
                    SettingsRow(
                        icon: "brain.head.profile",
                        iconColor: .purple,
                        title: "AI Model",
                        subtitle: "Apple Intelligence on device",
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                .foregroundColor(.primary)
            }
        }
    }

    private var legalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsSectionHeader(title: "legal.title".localized)

            SettingsCard {
                VStack(spacing: 0) {
                    Link(destination: URL(string: "https://isolated.tech/instareply/privacy")!) {
                        SettingsRow(
                            icon: "hand.raised.fill",
                            iconColor: .secondary,
                            title: "legal.privacy_policy".localized,
                            trailing: AnyView(
                                Image(systemName: "arrow.up.forward")
                                    .font(.system(.caption, weight: .semibold))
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
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundColor(Color(.tertiaryLabel))
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var appInfoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsSectionHeader(title: "about.title".localized)

            HStack(spacing: 24) {
                VStack(spacing: 4) {
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundColor(.primary)
                    Text("Version")
                        .font(.system(.caption2, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(spacing: 4) {
                    Text("\(storage.getUsageCount())")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundColor(.brandPrimary)
                    Text("Replies")
                        .font(.system(.caption2, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private var localDataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsSectionHeader(title: "Local Data")

            SettingsCard {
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
            }
        }
    }

    private func loadSettings() {
        settings = storage.getSettings()
        shouldShowPermissionsPrompt = permissionsChecker.shouldShowPermissionsPrompt()
    }

    private func saveSettings() {
        storage.saveSettings(settings)
    }

    private func openProfilesIfNeeded() {
        guard showCreateProfileFromDeepLink || showProfilesFromDeepLink else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            navigateToProfiles = true
            if showProfilesFromDeepLink {
                showProfilesFromDeepLink = false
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
                                .font(.system(.title))

                            Text(language.rawValue)
                                .font(.system(.body, weight: .medium))
                                .foregroundColor(.primary)

                            Spacer()

                            if selectedLanguage == language {
                                Image(systemName: "checkmark")
                                    .font(.system(.callout, weight: .semibold))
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
    .environmentObject(PurchaseManager.shared)
}
