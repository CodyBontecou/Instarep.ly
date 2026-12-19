//
//  AppGroupStorage.swift
//  Instarep.ly
//
//  Shared storage between app and keyboard extension using App Groups
//

import Foundation

class AppGroupStorage {
    static let shared = AppGroupStorage()

    private let appGroupID = "group.com.bontecou.InstaReply"

    private var userDefaults: UserDefaults? {
        guard let defaults = UserDefaults(suiteName: appGroupID) else {
            print("⚠️ Failed to initialize UserDefaults with App Group: \(appGroupID)")
            return nil
        }
        return defaults
    }

    private init() {
        if userDefaults == nil {
            print("❌ App Group '\(appGroupID)' is not accessible. Check entitlements.")
        }
    }

    // MARK: - Reply Settings Management

    func saveSettings(_ settings: ReplySettings) {
        if let encoded = try? JSONEncoder().encode(settings) {
            userDefaults?.set(encoded, forKey: "reply_settings")
        }
    }

    func getSettings() -> ReplySettings {
        guard let data = userDefaults?.data(forKey: "reply_settings"),
              var settings = try? JSONDecoder().decode(ReplySettings.self, from: data) else {
            return ReplySettings(
                preset: .friendlyConversational,
                maxLength: 100,
                includeEmojis: true,
                customPrompt: nil
            )
        }

        // Migration: If we have legacy tone/style but no preset, migrate to the preset system.
        if settings.tone != nil && settings.style != nil {
            settings.preset = migrateToPreset(tone: settings.tone!, style: settings.style!)
            settings.tone = nil
            settings.style = nil
            saveSettings(settings)
        }

        return settings
    }

    private func migrateToPreset(tone: ReplyTone, style: ReplyStyle) -> ReplyPreset {
        switch (tone, style) {
        case (.professional, .brief):
            return .professionalBrief
        case (.professional, .detailed), (.professional, .formal):
            return .professionalDetailed
        case (.professional, _):
            return .professionalBrief

        case (.friendly, .brief):
            return .friendlyBrief
        case (.friendly, .conversational), (.friendly, .casual):
            return .friendlyConversational
        case (.friendly, _):
            return .friendlyConversational

        case (.enthusiastic, .detailed):
            return .enthusiasticEngaging
        case (.enthusiastic, _):
            return .enthusiasticEngaging

        case (.witty, .brief), (.casual, .brief):
            return .casualBrief
        case (.witty, _):
            return .casualWitty
        case (.casual, _):
            return .casualWitty
        }
    }

    // MARK: - Usage Statistics

    func incrementUsageCount() {
        let current = userDefaults?.integer(forKey: "usage_count") ?? 0
        userDefaults?.set(current + 1, forKey: "usage_count")
    }

    func getUsageCount() -> Int {
        return userDefaults?.integer(forKey: "usage_count") ?? 0
    }

    // MARK: - Freemium Access Mirror

    func saveFreemiumAccessMirror(freeGenerationsUsed: Int, hasUnlockedUnlimited: Bool) {
        userDefaults?.set(freeGenerationsUsed, forKey: "freemium_free_generations_used")
        userDefaults?.set(hasUnlockedUnlimited, forKey: "freemium_has_unlocked_unlimited")
        userDefaults?.set(Date().timeIntervalSince1970, forKey: "freemium_last_updated")
        userDefaults?.synchronize()
    }

    func getFreemiumAccessMirror() -> (freeGenerationsUsed: Int, hasUnlockedUnlimited: Bool, lastUpdated: TimeInterval)? {
        guard let userDefaults,
              userDefaults.object(forKey: "freemium_free_generations_used") != nil else {
            return nil
        }

        return (
            userDefaults.integer(forKey: "freemium_free_generations_used"),
            userDefaults.bool(forKey: "freemium_has_unlocked_unlimited"),
            userDefaults.double(forKey: "freemium_last_updated")
        )
    }

    // MARK: - Last Generated Reply

    func saveLastReply(_ reply: String, for originalComment: String) {
        let lastReply: [String: String] = [
            "original": originalComment,
            "reply": reply,
            "timestamp": ISO8601DateFormatter().string(from: Date())
        ]
        if let encoded = try? JSONEncoder().encode(lastReply) {
            userDefaults?.set(encoded, forKey: "last_reply")
        }
    }

    func getLastReply() -> (original: String, reply: String, timestamp: String)? {
        guard let data = userDefaults?.data(forKey: "last_reply"),
              let lastReply = try? JSONDecoder().decode([String: String].self, from: data),
              let original = lastReply["original"],
              let reply = lastReply["reply"],
              let timestamp = lastReply["timestamp"] else {
            return nil
        }
        return (original, reply, timestamp)
    }

    // MARK: - Keyboard Ready Toast Tracking

    func hasShownKeyboardReadyToast() -> Bool {
        return userDefaults?.bool(forKey: "has_shown_keyboard_ready_toast") ?? false
    }

    func markKeyboardReadyToastAsShown() {
        userDefaults?.set(true, forKey: "has_shown_keyboard_ready_toast")
    }

    // MARK: - Keyboard Permissions Status

    func updateKeyboardFullAccessStatus(hasAccess: Bool) {
        userDefaults?.set(hasAccess, forKey: "keyboard_has_full_access")
        userDefaults?.set(Date().timeIntervalSince1970, forKey: "keyboard_last_access_check")
    }

    func hasKeyboardFullAccess() -> Bool {
        guard let lastCheck = userDefaults?.double(forKey: "keyboard_last_access_check"), lastCheck > 0 else {
            return false
        }

        let timeSinceLastCheck = Date().timeIntervalSince1970 - lastCheck
        if timeSinceLastCheck > 604800 { // 7 days
            return false
        }

        return userDefaults?.bool(forKey: "keyboard_has_full_access") ?? false
    }

    // MARK: - Language Selection

    func saveSelectedLanguage(_ language: String) {
        userDefaults?.set(language, forKey: "selected_language")
        userDefaults?.synchronize()
        print("✅ AppGroupStorage: Saved selected language: \(language)")
    }

    func clearSelectedLanguage() {
        userDefaults?.removeObject(forKey: "selected_language")
        userDefaults?.synchronize()
    }

    func getSelectedLanguage() -> String? {
        let language = userDefaults?.string(forKey: "selected_language")
        print("🔍 AppGroupStorage: Retrieved selected language: \(language ?? "nil")")
        return language
    }

    // MARK: - Profile Management

    func saveActiveProfileId(_ profileId: String) {
        userDefaults?.set(profileId, forKey: "active_profile_id")
        userDefaults?.synchronize()
        print("✅ AppGroupStorage: Saved active profile ID: \(profileId)")
    }

    func getActiveProfileId() -> String? {
        let profileId = userDefaults?.string(forKey: "active_profile_id")
        print("🔍 AppGroupStorage: Retrieved active profile ID: \(profileId ?? "nil")")
        return profileId
    }

    /// Clear the active profile ID by storing a sentinel for explicit deselection.
    func clearActiveProfileId() {
        userDefaults?.set("NONE", forKey: "active_profile_id")
        userDefaults?.synchronize()
        print("🗑️ AppGroupStorage: Cleared active profile ID (set to NONE)")
    }

    func cacheProfiles(_ profiles: [UserProfile]) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.cacheProfilesSynchronously(profiles)
        }
    }

    func cacheProfilesSynchronously(_ profiles: [UserProfile]) {
        if let encoded = try? JSONEncoder().encode(profiles) {
            userDefaults?.set(encoded, forKey: "cached_profiles")
            userDefaults?.set(Date().timeIntervalSince1970, forKey: "profiles_cache_timestamp")
            userDefaults?.synchronize()
            print("✅ AppGroupStorage: Cached \(profiles.count) profiles")
        }
    }

    func getCachedProfiles(maxAge: TimeInterval = 300) async -> [UserProfile]? {
        guard let timestamp = userDefaults?.double(forKey: "profiles_cache_timestamp"),
              timestamp > 0 else {
            print("⚠️ AppGroupStorage: No profiles cache timestamp")
            return nil
        }

        let age = Date().timeIntervalSince1970 - timestamp
        if age > maxAge {
            print("⚠️ AppGroupStorage: Profiles cache is stale (age: \(Int(age))s)")
            return nil
        }

        guard let data = userDefaults?.data(forKey: "cached_profiles") else {
            print("⚠️ AppGroupStorage: No cached profiles data")
            return nil
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                if let profiles = try? JSONDecoder().decode([UserProfile].self, from: data) {
                    print("✅ AppGroupStorage: Retrieved \(profiles.count) cached profiles")
                    continuation.resume(returning: profiles)
                } else {
                    print("⚠️ AppGroupStorage: Failed to decode cached profiles")
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    func clearProfilesCache() {
        userDefaults?.removeObject(forKey: "cached_profiles")
        userDefaults?.removeObject(forKey: "profiles_cache_timestamp")
        print("🗑️ AppGroupStorage: Cleared profiles cache")
    }
}
