//
//  AppGroupStorage.swift
//  Instarep.ly
//
//  Shared storage between app and keyboard extension using App Groups
//

import Foundation

enum AuthProvider: String, Codable {
    case apple = "apple"
    case google = "google"
}

class AppGroupStorage {
    static let shared = AppGroupStorage()

    // IMPORTANT: Replace with your actual App Group identifier
    private let appGroupID = "group.com.bontecou.InstaReply"

    // In-memory cache for auth token to avoid repeated Keychain lookups
    private var cachedAuthToken: String?
    private var tokenCacheTime: Date?
    private let tokenCacheDuration: TimeInterval = 60 // Cache for 60 seconds

    // Thread safety for token cache access
    private let tokenCacheLock = NSLock()

    private var userDefaults: UserDefaults? {
        guard let defaults = UserDefaults(suiteName: appGroupID) else {
            print("⚠️ Failed to initialize UserDefaults with App Group: \(appGroupID)")
            return nil
        }
        return defaults
    }

    private init() {
        // Verify App Group is accessible
        if userDefaults == nil {
            print("❌ App Group '\(appGroupID)' is not accessible. Check entitlements.")
        }

        // Migrate auth token from UserDefaults to Keychain on first launch
        migrateAuthTokenToKeychain()
    }

    // MARK: - Migration

    /// Migrates authentication token from UserDefaults to Keychain
    private func migrateAuthTokenToKeychain() {
        _ = SecureStorage.migrateFromUserDefaults(
            userDefaults: userDefaults,
            userDefaultsKey: "auth_token",
            keychainKey: "auth_token"
        )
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
            // Return default settings
            return ReplySettings(
                preset: .friendlyConversational,
                maxLength: 100,
                includeEmojis: true,
                customPrompt: nil
            )
        }

        // Migration: If we have legacy tone/style but no preset, migrate to new system
        if settings.tone != nil && settings.style != nil {
            settings.preset = migrateToPreset(tone: settings.tone!, style: settings.style!)
            // Clear legacy fields
            settings.tone = nil
            settings.style = nil
            // Save migrated settings
            saveSettings(settings)
        }

        return settings
    }

    // MARK: - Migration Helper

    private func migrateToPreset(tone: ReplyTone, style: ReplyStyle) -> ReplyPreset {
        // Map old tone/style combinations to new presets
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

    // MARK: - Usage Statistics (Optional)

    func incrementUsageCount() {
        let current = userDefaults?.integer(forKey: "usage_count") ?? 0
        userDefaults?.set(current + 1, forKey: "usage_count")
    }

    func getUsageCount() -> Int {
        return userDefaults?.integer(forKey: "usage_count") ?? 0
    }

    // MARK: - Device ID Management (Keychain-backed for persistence)

    private let deviceIdKeychainKey = "device_id"

    /// Returns a persistent device identifier stored in Keychain.
    /// Falls back to UserDefaults if Keychain is unavailable, and migrates if needed.
    func getDeviceID() -> String {
        // First, check Keychain (most persistent)
        if let keychainId = SecureStorage.getToken(forKey: deviceIdKeychainKey), !keychainId.isEmpty {
            return keychainId
        }

        // Check UserDefaults (migrate from old storage if present)
        if let existingID = userDefaults?.string(forKey: "device_id"), !existingID.isEmpty {
            // Migrate to Keychain for better persistence
            _ = SecureStorage.saveToken(existingID, forKey: deviceIdKeychainKey)
            return existingID
        }

        // Generate a new UUID for this device
        let newID = UUID().uuidString

        // Save to both Keychain (primary) and UserDefaults (fallback)
        _ = SecureStorage.saveToken(newID, forKey: deviceIdKeychainKey)
        userDefaults?.set(newID, forKey: "device_id")

        return newID
    }

    // MARK: - Authentication Token Management (Secure Keychain Storage)

    func saveAuthToken(_ token: String) {
        _ = SecureStorage.saveToken(token, forKey: "auth_token")
        // Update cache with thread safety
        tokenCacheLock.lock()
        defer { tokenCacheLock.unlock() }
        cachedAuthToken = token
        tokenCacheTime = Date()
    }

    func getAuthToken() -> String? {
        tokenCacheLock.lock()
        defer { tokenCacheLock.unlock() }

        // Check if cache is valid
        if let cached = cachedAuthToken,
           let cacheTime = tokenCacheTime,
           Date().timeIntervalSince(cacheTime) < tokenCacheDuration {
            return cached
        }

        // Cache miss or expired - fetch from Keychain
        let token = SecureStorage.getToken(forKey: "auth_token")

        // Update cache
        cachedAuthToken = token
        tokenCacheTime = Date()

        return token
    }

    func deleteAuthToken() {
        SecureStorage.deleteToken(forKey: "auth_token")
        // Clear cache with thread safety
        tokenCacheLock.lock()
        defer { tokenCacheLock.unlock() }
        cachedAuthToken = nil
        tokenCacheTime = nil
    }

    func hasAuthToken() -> Bool {
        guard let token = getAuthToken() else {
            return false
        }
        return !token.isEmpty
    }

    // MARK: - Refresh Token Management (Secure Keychain Storage)

    func saveRefreshToken(_ token: String) {
        _ = SecureStorage.saveToken(token, forKey: "refresh_token")
    }

    func getRefreshToken() -> String? {
        return SecureStorage.getToken(forKey: "refresh_token")
    }

    func deleteRefreshToken() {
        SecureStorage.deleteToken(forKey: "refresh_token")
    }

    func hasRefreshToken() -> Bool {
        guard let token = getRefreshToken() else {
            return false
        }
        return !token.isEmpty
    }

    // MARK: - Token Expiration Management

    func saveTokenExpiration(_ date: Date) {
        userDefaults?.set(date.timeIntervalSince1970, forKey: "token_expiration")
    }

    func getTokenExpiration() -> Date? {
        guard let timestamp = userDefaults?.double(forKey: "token_expiration"), timestamp > 0 else {
            return nil
        }
        return Date(timeIntervalSince1970: timestamp)
    }

    func deleteTokenExpiration() {
        userDefaults?.removeObject(forKey: "token_expiration")
    }

    // MARK: - Authentication Provider Management

    func saveAuthProvider(_ provider: AuthProvider) {
        userDefaults?.set(provider.rawValue, forKey: "auth_provider")
    }

    func getAuthProvider() -> AuthProvider? {
        guard let providerString = userDefaults?.string(forKey: "auth_provider") else {
            return nil
        }
        return AuthProvider(rawValue: providerString)
    }

    func deleteAuthProvider() {
        userDefaults?.removeObject(forKey: "auth_provider")
    }

    // MARK: - Last Generated Reply (for history/undo)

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
        // Check if we have a recent status update from the keyboard
        guard let lastCheck = userDefaults?.double(forKey: "keyboard_last_access_check"), lastCheck > 0 else {
            // No status recorded yet - assume not configured
            return false
        }

        // If the last check is older than 7 days, consider it stale
        let timeSinceLastCheck = Date().timeIntervalSince1970 - lastCheck
        if timeSinceLastCheck > 604800 { // 7 days
            // Status is stale - assume not configured to be safe
            return false
        }

        return userDefaults?.bool(forKey: "keyboard_has_full_access") ?? false
    }

    // MARK: - Data Processing Consent Management

    func saveDataProcessingConsent(_ hasConsented: Bool) {
        userDefaults?.set(hasConsented, forKey: "data_processing_consent")
        userDefaults?.set(Date().timeIntervalSince1970, forKey: "consent_timestamp")
        userDefaults?.synchronize()
    }

    func hasDataProcessingConsent() -> Bool {
        return userDefaults?.bool(forKey: "data_processing_consent") ?? false
    }

    func getConsentTimestamp() -> Date? {
        guard let timestamp = userDefaults?.double(forKey: "consent_timestamp") else {
            return nil
        }
        return Date(timeIntervalSince1970: timestamp)
    }

    // MARK: - Language Selection Management

    func saveSelectedLanguage(_ language: String) {
        userDefaults?.set(language, forKey: "selected_language")
        userDefaults?.synchronize()
        print("✅ AppGroupStorage: Saved selected language: \(language)")
    }

    func getSelectedLanguage() -> String? {
        let language = userDefaults?.string(forKey: "selected_language")
        print("🔍 AppGroupStorage: Retrieved selected language: \(language ?? "nil")")
        return language
    }

    // MARK: - Profile Management

    /// Save the active profile ID (currently selected profile)
    func saveActiveProfileId(_ profileId: String) {
        userDefaults?.set(profileId, forKey: "active_profile_id")
        userDefaults?.synchronize()
        print("✅ AppGroupStorage: Saved active profile ID: \(profileId)")
    }

    /// Get the active profile ID
    func getActiveProfileId() -> String? {
        let profileId = userDefaults?.string(forKey: "active_profile_id")
        print("🔍 AppGroupStorage: Retrieved active profile ID: \(profileId ?? "nil")")
        return profileId
    }

    /// Clear the active profile ID (marks as explicitly deselected)
    func clearActiveProfileId() {
        // Use a sentinel value to indicate explicit deselection
        // This prevents auto-selecting backend default on next load
        userDefaults?.set("NONE", forKey: "active_profile_id")
        userDefaults?.synchronize()
        print("🗑️ AppGroupStorage: Cleared active profile ID (set to NONE)")
    }

    /// Cache profiles list for quick access (especially in keyboard)
    func cacheProfiles(_ profiles: [UserProfile]) {
        // Move JSON encoding to background thread to avoid blocking
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            if let encoded = try? JSONEncoder().encode(profiles) {
                self.userDefaults?.set(encoded, forKey: "cached_profiles")
                self.userDefaults?.set(Date().timeIntervalSince1970, forKey: "profiles_cache_timestamp")
                self.userDefaults?.synchronize()
                print("✅ AppGroupStorage: Cached \(profiles.count) profiles")
            }
        }
    }

    /// Get cached profiles (returns nil if cache is stale or empty)
    /// This method is now async to perform JSON decoding off the main thread
    func getCachedProfiles(maxAge: TimeInterval = 300) async -> [UserProfile]? {
        // Check cache timestamp (lightweight, can stay on current thread)
        guard let timestamp = userDefaults?.double(forKey: "profiles_cache_timestamp"),
              timestamp > 0 else {
            print("⚠️ AppGroupStorage: No profiles cache timestamp")
            return nil
        }

        // Check if cache is stale
        let age = Date().timeIntervalSince1970 - timestamp
        if age > maxAge {
            print("⚠️ AppGroupStorage: Profiles cache is stale (age: \(Int(age))s)")
            return nil
        }

        // Get data (fast)
        guard let data = userDefaults?.data(forKey: "cached_profiles") else {
            print("⚠️ AppGroupStorage: No cached profiles data")
            return nil
        }

        // Decode on background thread to avoid blocking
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

    /// Clear cached profiles
    func clearProfilesCache() {
        userDefaults?.removeObject(forKey: "cached_profiles")
        userDefaults?.removeObject(forKey: "profiles_cache_timestamp")
        print("🗑️ AppGroupStorage: Cleared profiles cache")
    }

    // MARK: - Subscription Status Management

    /// Save subscription status locally (for keyboard fallback when backend sync fails)
    func saveSubscriptionStatus(isActive: Bool, expiresAt: Date?) {
        userDefaults?.set(isActive, forKey: "subscription_is_active")
        if let expiresAt = expiresAt {
            userDefaults?.set(expiresAt.timeIntervalSince1970, forKey: "subscription_expires_at")
        } else {
            userDefaults?.removeObject(forKey: "subscription_expires_at")
        }
        userDefaults?.set(Date().timeIntervalSince1970, forKey: "subscription_status_timestamp")
        userDefaults?.synchronize()
        print("✅ AppGroupStorage: Saved subscription status - active: \(isActive), expires: \(expiresAt?.description ?? "nil")")
    }

    /// Get locally cached subscription status
    /// Returns nil if no status is cached or if it's stale (older than 24 hours)
    func getSubscriptionStatus() -> (isActive: Bool, expiresAt: Date?)? {
        // Check if we have a status timestamp
        guard let timestamp = userDefaults?.double(forKey: "subscription_status_timestamp"),
              timestamp > 0 else {
            print("⚠️ AppGroupStorage: No subscription status cached")
            return nil
        }

        // Check if status is stale (older than 24 hours)
        let age = Date().timeIntervalSince1970 - timestamp
        if age > 86400 { // 24 hours
            print("⚠️ AppGroupStorage: Subscription status is stale (age: \(Int(age))s)")
            return nil
        }

        let isActive = userDefaults?.bool(forKey: "subscription_is_active") ?? false

        // Check expiration
        var expiresAt: Date? = nil
        if let expiresTimestamp = userDefaults?.double(forKey: "subscription_expires_at"),
           expiresTimestamp > 0 {
            expiresAt = Date(timeIntervalSince1970: expiresTimestamp)

            // If expired, return inactive
            if expiresAt! < Date() {
                print("⚠️ AppGroupStorage: Cached subscription has expired")
                return (isActive: false, expiresAt: expiresAt)
            }
        }

        print("✅ AppGroupStorage: Retrieved subscription status - active: \(isActive), expires: \(expiresAt?.description ?? "nil")")
        return (isActive: isActive, expiresAt: expiresAt)
    }

    /// Check if user has an active subscription based on local cache
    func hasActiveSubscription() -> Bool {
        guard let status = getSubscriptionStatus() else {
            return false
        }

        // Double-check expiration
        if let expiresAt = status.expiresAt, expiresAt < Date() {
            return false
        }

        return status.isActive
    }

    /// Clear subscription status cache
    func clearSubscriptionStatus() {
        userDefaults?.removeObject(forKey: "subscription_is_active")
        userDefaults?.removeObject(forKey: "subscription_expires_at")
        userDefaults?.removeObject(forKey: "subscription_status_timestamp")
        print("🗑️ AppGroupStorage: Cleared subscription status")
    }
}
