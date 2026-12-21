//
//  ProfilesView.swift
//  Instarep.ly
//
//  View for managing user profiles
//

import SwiftUI

struct ProfilesView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showCreateProfileOnAppear: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var profiles: [UserProfile] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showingCreateProfile = false
    @State private var editingProfile: UserProfile?

    // Cache management
    @State private var lastFetchTime: Date?
    private let cacheValidityDuration: TimeInterval = 180 // 3 minutes cache
    @State private var isFetchingProfiles = false // Request deduplication flag

    private let storage = AppGroupStorage.shared
    private let profileService = ProfileService.shared

    init(showCreateProfileOnAppear: Binding<Bool> = .constant(false)) {
        self._showCreateProfileOnAppear = showCreateProfileOnAppear
    }

    var body: some View {
        ZStack {
            if isLoading && profiles.isEmpty {
                skeletonLoader
            } else if profiles.isEmpty {
                emptyStateView
            } else {
                profilesList
            }
        }
        .navigationTitle("Profiles")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: { showingCreateProfile = true }) {
                    Image(systemName: "plus")
                        .font(.title3)
                        .foregroundColor(.primary)
                }
                .accessibilityLabel("Create profile")
                .accessibilityHint("Opens a form to create a new reply profile")
            }
        }
        .sheet(isPresented: $showingCreateProfile) {
            CreateProfileView(onProfileCreated: handleProfileCreated)
        }
        .sheet(item: $editingProfile) { profile in
            EditProfileView(profile: profile, onProfileUpdated: handleProfileUpdated)
        }
        .task {
            await loadProfiles(forceRefresh: false)

            // Check if we should show create profile on appear
            if showCreateProfileOnAppear {
                // Delay slightly to let the profiles load
                try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds
                await MainActor.run {
                    showingCreateProfile = true
                    showCreateProfileOnAppear = false
                }
            }
        }
        .onChange(of: showCreateProfileOnAppear) {
            if showCreateProfileOnAppear {
                showingCreateProfile = true
                // Reset the binding
                showCreateProfileOnAppear = false
            }
        }
    }

    private var skeletonLoader: some View {
        List {
            SkeletonList(count: 4) {
                ProfileSkeletonRow()
            }
        }
        .listStyle(.insetGrouped)
    }

    private var emptyStateView: some View {
        VStack(spacing: 20) {
            Image(systemName: "person.crop.rectangle.stack")
                .font(.system(.largeTitle))
                .foregroundColor(.secondary)

            Text("No Profiles Yet")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Create your first profile to get started")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Button(action: { showingCreateProfile = true }) {
                Label("Create Profile", systemImage: "plus")
                    .padding()
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
        }
        .padding()
    }

    private var profilesList: some View {
        List {
            ForEach(profiles) { profile in
                ProfileRowView(
                    profile: profile,
                    onSetDefault: { await setDefaultProfile(profile) },
                    onEdit: { editingProfile = profile },
                    onDelete: { await deleteProfile(profile) }
                )
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await loadProfiles(forceRefresh: true)
        }
        .overlay {
            if let errorMessage = errorMessage {
                VStack {
                    Spacer()
                    Text(errorMessage)
                        .foregroundColor(.white)
                        .padding()
                        .background(Color.red)
                        .cornerRadius(10)
                        .padding()
                        .motionTransition(.move(edge: .bottom), reduceMotion: reduceMotion)
                }
            }
        }
    }

    // MARK: - Actions

    private func loadProfiles(forceRefresh: Bool = false) async {
        // Check cache validity if not forced refresh
        if !forceRefresh, let lastFetch = lastFetchTime,
           Date().timeIntervalSince(lastFetch) < cacheValidityDuration,
           !profiles.isEmpty {
            #if DEBUG
            print("👥 ProfilesView: Using cached profiles (age: \(String(format: "%.1f", Date().timeIntervalSince(lastFetch)))s)")
            #endif
            return
        }

        // Request deduplication: avoid multiple concurrent fetches
        guard !isFetchingProfiles else {
            #if DEBUG
            print("👥 ProfilesView: Profile fetch already in progress, skipping...")
            #endif
            return
        }

        isFetchingProfiles = true
        isLoading = true
        errorMessage = nil

        do {
            let fetchedProfiles = try await profileService.fetchProfiles()
            await MainActor.run {
                profiles = fetchedProfiles
                storage.cacheProfiles(fetchedProfiles)
                lastFetchTime = Date()

                // If there's a default profile, save it as active
                if let defaultProfile = fetchedProfiles.first(where: { $0.isDefault }) {
                    storage.saveActiveProfileId(defaultProfile.id)
                }

                isLoading = false
                isFetchingProfiles = false
            }
        } catch {
            await MainActor.run {
                errorMessage = "Failed to load profiles: \(error.localizedDescription)"
                isLoading = false
                isFetchingProfiles = false
            }
        }
    }

    private func handleProfileCreated(_ profile: UserProfile) {
        Task {
            await loadProfiles(forceRefresh: true)
        }
        showingCreateProfile = false
    }

    private func handleProfileUpdated(_ profile: UserProfile) {
        Task {
            await loadProfiles(forceRefresh: true)
        }
        editingProfile = nil
    }

    private func setDefaultProfile(_ profile: UserProfile) async {
        do {
            let updatedProfile = try await profileService.setDefaultProfile(profileId: profile.id)
            await MainActor.run {
                // Update all profiles
                if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
                    // Set all as not default
                    for i in 0..<profiles.count {
                        profiles[i].isDefault = false
                    }
                    // Set this one as default
                    profiles[index] = updatedProfile
                }
                storage.saveActiveProfileId(profile.id)
                storage.cacheProfiles(profiles)
            }
        } catch {
            await MainActor.run {
                errorMessage = "Failed to set default profile: \(error.localizedDescription)"
            }
        }
    }

    private func deleteProfile(_ profile: UserProfile) async {
        do {
            try await profileService.deleteProfile(profileId: profile.id)
            await MainActor.run {
                profiles.removeAll { $0.id == profile.id }
                storage.cacheProfiles(profiles)

                // If deleted profile was active, clear it
                if storage.getActiveProfileId() == profile.id {
                    storage.clearActiveProfileId()
                    // Set another profile as active if available
                    if let newDefault = profiles.first(where: { $0.isDefault }) {
                        storage.saveActiveProfileId(newDefault.id)
                    } else if let firstProfile = profiles.first {
                        storage.saveActiveProfileId(firstProfile.id)
                    }
                }
            }
        } catch {
            await MainActor.run {
                errorMessage = (error as NSError).localizedDescription
            }
        }
    }
}

// MARK: - Profile Row View

struct ProfileRowView: View {
    let profile: UserProfile
    let onSetDefault: () async -> Void
    let onEdit: () -> Void
    let onDelete: () async -> Void

    @State private var showingDeleteConfirmation = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(profile.name)
                        .font(.headline)
                    if profile.isDefault {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.caption)
                    }
                }

                HStack {
                    Text(profile.preset.rawValue)
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    if let langCode = profile.language {
                        let language = AppLanguage.fromSystemCode(langCode)
                        Text("• \(language.flag) \(language.rawValue)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }

                if let customPrompt = profile.customPrompt, !customPrompt.isEmpty {
                    Text("Custom prompt: \(customPrompt.prefix(50))...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Menu {
                if !profile.isDefault {
                    Button(action: { Task { await onSetDefault() } }) {
                        Label("Set as Default", systemImage: "checkmark.circle")
                    }
                }

                Button(action: onEdit) {
                    Label("Edit", systemImage: "pencil")
                }

                // Don't allow deletion of the "Default" profile
                if profile.name != "Default" {
                    Divider()

                    Button(role: .destructive, action: { showingDeleteConfirmation = true }) {
                        Label("Delete", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundColor(.secondary)
                    .accessibilityLabel("More actions for \(profile.name)")
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            onEdit()
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Double tap to edit this profile")
        .alert("Delete Profile", isPresented: $showingDeleteConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task { await onDelete() }
            }
        } message: {
            Text("Are you sure you want to delete '\(profile.name)'? This action cannot be undone.")
        }
    }
}

// MARK: - Create Profile View

struct CreateProfileView: View {
    @Environment(\.dismiss) private var dismiss
    let onProfileCreated: (UserProfile) -> Void

    @State private var name = ""
    @State private var selectedPreset: ReplyPreset = .friendlyConversational
    @State private var maxLength = 100
    @State private var includeEmojis = false
    @State private var customPrompt = ""
    @State private var selectedLanguage: AppLanguage = .english
    @State private var setAsDefault = false
    @State private var isCreating = false
    @State private var errorMessage: String?

    private let profileService = ProfileService.shared

    var body: some View {
        NavigationView {
            Form {
                Section("Profile Details") {
                    TextField("Profile Name", text: $name)
                        .autocorrectionDisabled()
                }

                Section("Reply Settings") {
                    Picker("Preset", selection: $selectedPreset) {
                        ForEach(ReplyPreset.allCases, id: \.self) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }

                    Picker("Language", selection: $selectedLanguage) {
                        ForEach(AppLanguage.allCases) { language in
                            HStack {
                                Text(language.flag)
                                Text(language.rawValue)
                            }
                            .tag(language)
                        }
                    }

                    Stepper("Max Length: \(maxLength)", value: $maxLength, in: 50...2000, step: 50)

                    Toggle("Include Emojis", isOn: $includeEmojis)
                }

                Section("Custom Prompt (Optional)") {
                    TextEditor(text: $customPrompt)
                        .frame(minHeight: 100)
                }

                Section {
                    Toggle("Set as Default Profile", isOn: $setAsDefault)
                }

                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundColor(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("Create Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Create") {
                        Task { await createProfile() }
                    }
                    .disabled(name.isEmpty || isCreating)
                }
            }
        }
    }

    private func createProfile() async {
        isCreating = true
        errorMessage = nil

        // Prevent creating a profile named "Default" (reserved name)
        if name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "default" {
            await MainActor.run {
                errorMessage = "The name 'Default' is reserved. Please choose a different name."
                isCreating = false
            }
            return
        }

        do {
            let profile = try await profileService.createProfile(
                name: name,
                preset: selectedPreset,
                maxLength: maxLength,
                includeEmojis: includeEmojis,
                customPrompt: customPrompt.isEmpty ? nil : customPrompt,
                language: selectedLanguage.code,
                isDefault: setAsDefault
            )

            await MainActor.run {
                onProfileCreated(profile)
                dismiss()
            }
        } catch {
            await MainActor.run {
                errorMessage = (error as NSError).localizedDescription
                isCreating = false
            }
        }
    }
}

// MARK: - Edit Profile View

struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss
    let profile: UserProfile
    let onProfileUpdated: (UserProfile) -> Void

    @State private var name: String
    @State private var selectedPreset: ReplyPreset
    @State private var maxLength: Int
    @State private var includeEmojis: Bool
    @State private var customPrompt: String
    @State private var selectedLanguage: AppLanguage
    @State private var isUpdating = false
    @State private var errorMessage: String?

    private let profileService = ProfileService.shared

    init(profile: UserProfile, onProfileUpdated: @escaping (UserProfile) -> Void) {
        self.profile = profile
        self.onProfileUpdated = onProfileUpdated
        _name = State(initialValue: profile.name)
        _selectedPreset = State(initialValue: profile.preset)
        _maxLength = State(initialValue: profile.maxLength)
        _includeEmojis = State(initialValue: profile.includeEmojis)
        _customPrompt = State(initialValue: profile.customPrompt ?? "")

        // Initialize language from profile, default to English if not set
        if let langCode = profile.language {
            _selectedLanguage = State(initialValue: AppLanguage.fromSystemCode(langCode))
        } else {
            _selectedLanguage = State(initialValue: .english)
        }
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Profile Details") {
                    if profile.name == "Default" {
                        // Don't allow renaming the Default profile
                        HStack {
                            Text("Profile Name")
                                .foregroundColor(.secondary)
                            Spacer()
                            Text("Default")
                        }
                    } else {
                        TextField("Profile Name", text: $name)
                            .autocorrectionDisabled()
                    }
                }

                Section("Reply Settings") {
                    Picker("Preset", selection: $selectedPreset) {
                        ForEach(ReplyPreset.allCases, id: \.self) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }

                    Picker("Language", selection: $selectedLanguage) {
                        ForEach(AppLanguage.allCases) { language in
                            HStack {
                                Text(language.flag)
                                Text(language.rawValue)
                            }
                            .tag(language)
                        }
                    }

                    Stepper("Max Length: \(maxLength)", value: $maxLength, in: 50...2000, step: 50)

                    Toggle("Include Emojis", isOn: $includeEmojis)
                }

                Section("Custom Prompt (Optional)") {
                    TextEditor(text: $customPrompt)
                        .frame(minHeight: 100)
                }

                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundColor(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        Task { await updateProfile() }
                    }
                    .disabled(name.isEmpty || isUpdating)
                }
            }
        }
    }

    private func updateProfile() async {
        isUpdating = true
        errorMessage = nil

        // Prevent renaming to "Default" (reserved name) unless this is already the Default profile
        if profile.name != "Default" && name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "default" {
            await MainActor.run {
                errorMessage = "The name 'Default' is reserved. Please choose a different name."
                isUpdating = false
            }
            return
        }

        do {
            let updatedProfile = try await profileService.updateProfile(
                profileId: profile.id,
                name: name,
                preset: selectedPreset,
                maxLength: maxLength,
                includeEmojis: includeEmojis,
                customPrompt: customPrompt.isEmpty ? nil : customPrompt,
                language: selectedLanguage.code
            )

            await MainActor.run {
                onProfileUpdated(updatedProfile)
                dismiss()
            }
        } catch {
            await MainActor.run {
                errorMessage = (error as NSError).localizedDescription
                isUpdating = false
            }
        }
    }
}

// MARK: - Preview

#Preview {
    ProfilesView()
}
