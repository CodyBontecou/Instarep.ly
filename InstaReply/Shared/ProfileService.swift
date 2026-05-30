//
//  ProfileService.swift
//  Instarep.ly
//
//  Local profile storage shared by the main app and keyboard extension
//

import Foundation

class ProfileService {
    static let shared = ProfileService()

    private let storage = AppGroupStorage.shared
    private let localUserId = "local-user"

    private init() {}

    // MARK: - Profile Management

    func fetchProfiles() async throws -> [UserProfile] {
        return try await fetchLocalProfiles()
    }

    func createProfile(
        name: String,
        preset: ReplyPreset,
        maxLength: Int = 100,
        includeEmojis: Bool = true,
        customPrompt: String? = nil,
        language: String? = "en",
        isDefault: Bool = false
    ) async throws -> UserProfile {
        return try await createLocalProfile(
            name: name,
            preset: preset,
            maxLength: maxLength,
            includeEmojis: includeEmojis,
            customPrompt: customPrompt,
            language: language,
            isDefault: isDefault
        )
    }

    func updateProfile(
        profileId: String,
        name: String? = nil,
        preset: ReplyPreset? = nil,
        maxLength: Int? = nil,
        includeEmojis: Bool? = nil,
        customPrompt: String? = nil,
        language: String? = nil,
        isDefault: Bool? = nil
    ) async throws -> UserProfile {
        return try await updateLocalProfile(
            profileId: profileId,
            name: name,
            preset: preset,
            maxLength: maxLength,
            includeEmojis: includeEmojis,
            customPrompt: customPrompt,
            language: language,
            isDefault: isDefault
        )
    }

    func deleteProfile(profileId: String) async throws {
        try await deleteLocalProfile(profileId: profileId)
    }

    /// Ensures a default profile always exists in local storage.
    func ensureDefaultProfileExists() async throws {
        _ = try await fetchLocalProfiles()
    }

    func setDefaultProfile(profileId: String) async throws -> UserProfile {
        return try await setLocalDefaultProfile(profileId: profileId)
    }

    // MARK: - Local Profile Store

    private func fetchLocalProfiles() async throws -> [UserProfile] {
        var profiles = await storage.getCachedProfiles(maxAge: .greatestFiniteMagnitude) ?? []

        if profiles.isEmpty || !profiles.contains(where: { $0.name == "Default" }) {
            let defaultProfile = UserProfile(
                userId: localUserId,
                name: "Default",
                isDefault: profiles.first(where: { $0.isDefault }) == nil,
                preset: .friendlyConversational,
                maxLength: 100,
                includeEmojis: false,
                customPrompt: nil,
                language: "en"
            )
            profiles.insert(defaultProfile, at: 0)
        }

        if !profiles.contains(where: { $0.isDefault }), let first = profiles.first {
            profiles = profiles.map { profile in
                var updated = profile
                updated.isDefault = profile.id == first.id
                return updated
            }
        }

        storage.cacheProfilesSynchronously(profiles)

        if storage.getActiveProfileId() == nil, let defaultProfile = profiles.first(where: { $0.isDefault }) {
            storage.saveActiveProfileId(defaultProfile.id)
        }

        return profiles
    }

    private func createLocalProfile(
        name: String,
        preset: ReplyPreset,
        maxLength: Int,
        includeEmojis: Bool,
        customPrompt: String?,
        language: String?,
        isDefault: Bool
    ) async throws -> UserProfile {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw NSError(domain: "ProfileService", code: 400, userInfo: [NSLocalizedDescriptionKey: "Profile name is required"])
        }

        var profiles = try await fetchLocalProfiles()
        guard !profiles.contains(where: { $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame }) else {
            throw NSError(domain: "ProfileService", code: 409, userInfo: [NSLocalizedDescriptionKey: "A profile with this name already exists"])
        }

        let shouldBeDefault = isDefault || profiles.isEmpty || !profiles.contains(where: { $0.isDefault })
        if shouldBeDefault {
            profiles = profiles.map { profile in
                var updated = profile
                updated.isDefault = false
                return updated
            }
        }

        let profile = UserProfile(
            userId: localUserId,
            name: trimmedName,
            isDefault: shouldBeDefault,
            preset: preset,
            maxLength: maxLength,
            includeEmojis: includeEmojis,
            customPrompt: customPrompt,
            language: language ?? "en"
        )

        profiles.append(profile)
        storage.cacheProfilesSynchronously(profiles)

        if shouldBeDefault || storage.getActiveProfileId() == nil {
            storage.saveActiveProfileId(profile.id)
        }

        return profile
    }

    private func updateLocalProfile(
        profileId: String,
        name: String?,
        preset: ReplyPreset?,
        maxLength: Int?,
        includeEmojis: Bool?,
        customPrompt: String?,
        language: String?,
        isDefault: Bool?
    ) async throws -> UserProfile {
        var profiles = try await fetchLocalProfiles()
        guard let index = profiles.firstIndex(where: { $0.id == profileId }) else {
            throw NSError(domain: "ProfileService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Profile not found"])
        }

        let existing = profiles[index]
        let trimmedName = (name ?? existing.name).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw NSError(domain: "ProfileService", code: 400, userInfo: [NSLocalizedDescriptionKey: "Profile name is required"])
        }

        guard !profiles.contains(where: { $0.id != profileId && $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame }) else {
            throw NSError(domain: "ProfileService", code: 409, userInfo: [NSLocalizedDescriptionKey: "A profile with this name already exists"])
        }

        let shouldBeDefault = isDefault ?? existing.isDefault
        if shouldBeDefault {
            profiles = profiles.map { profile in
                var updated = profile
                updated.isDefault = false
                return updated
            }
        }

        let updatedProfile = UserProfile(
            id: existing.id,
            userId: existing.userId,
            name: existing.name == "Default" ? "Default" : trimmedName,
            isDefault: shouldBeDefault,
            preset: preset ?? existing.preset,
            maxLength: maxLength ?? existing.maxLength,
            includeEmojis: includeEmojis ?? existing.includeEmojis,
            customPrompt: customPrompt,
            language: language ?? existing.language,
            createdAt: existing.createdAt,
            updatedAt: Date()
        )

        profiles[index] = updatedProfile
        storage.cacheProfilesSynchronously(profiles)

        if updatedProfile.isDefault {
            storage.saveActiveProfileId(updatedProfile.id)
        }

        return updatedProfile
    }

    private func deleteLocalProfile(profileId: String) async throws {
        var profiles = try await fetchLocalProfiles()

        guard let index = profiles.firstIndex(where: { $0.id == profileId }) else {
            throw NSError(domain: "ProfileService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Profile not found"])
        }

        guard profiles.count > 1 else {
            throw NSError(domain: "ProfileService", code: 400, userInfo: [NSLocalizedDescriptionKey: "Cannot delete the last profile"])
        }

        let removed = profiles.remove(at: index)

        if removed.isDefault, !profiles.isEmpty {
            profiles[0].isDefault = true
        }

        storage.cacheProfilesSynchronously(profiles)

        if storage.getActiveProfileId() == profileId {
            if let defaultProfile = profiles.first(where: { $0.isDefault }) {
                storage.saveActiveProfileId(defaultProfile.id)
            } else if let firstProfile = profiles.first {
                storage.saveActiveProfileId(firstProfile.id)
            } else {
                storage.clearActiveProfileId()
            }
        }
    }

    private func setLocalDefaultProfile(profileId: String) async throws -> UserProfile {
        var profiles = try await fetchLocalProfiles()
        guard profiles.contains(where: { $0.id == profileId }) else {
            throw NSError(domain: "ProfileService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Profile not found"])
        }

        var updatedDefault: UserProfile?
        profiles = profiles.map { profile in
            var updated = profile
            updated.isDefault = profile.id == profileId
            if updated.isDefault {
                updatedDefault = updated
            }
            return updated
        }

        guard let updatedDefault else {
            throw NSError(domain: "ProfileService", code: 404, userInfo: [NSLocalizedDescriptionKey: "Profile not found"])
        }

        storage.cacheProfilesSynchronously(profiles)
        storage.saveActiveProfileId(profileId)
        return updatedDefault
    }
}
