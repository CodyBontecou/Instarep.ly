//
//  SecureStorage.swift
//  Instarep.ly
//
//  Secure storage for authentication tokens using iOS Keychain
//

import Foundation
import Security

class SecureStorage {

    // IMPORTANT: App Group identifier for sharing keychain between app and keyboard extension
    private static let appGroupID = "group.com.bontecou.InstaReply"
    private static let accessGroup = "group.com.bontecou.InstaReply"

    // MARK: - Save Token to Keychain

    /// Saves a token securely to the iOS Keychain
    /// - Parameters:
    ///   - token: The token string to save
    ///   - key: The identifier key for the token
    /// - Returns: True if saved successfully, false otherwise
    static func saveToken(_ token: String, forKey key: String) -> Bool {
        guard let data = token.data(using: .utf8) else {
            print("❌ SecureStorage: Failed to encode token as UTF-8")
            return false
        }

        print("🔐 SecureStorage: Attempting to save token for key '\(key)'")
        print("   App Group: \(appGroupID)")
        print("   Access Group: \(accessGroup)")
        print("   Token length: \(token.count) chars")

        // Build query for keychain item
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: appGroupID,
            kSecAttrAccessGroup as String: accessGroup,
            kSecValueData as String: data,
            // Only accessible when device is unlocked, data won't be backed up
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        // Delete any existing item first
        let deleteStatus = SecItemDelete(query as CFDictionary)
        if deleteStatus == errSecSuccess {
            print("🗑️  SecureStorage: Deleted existing token for key '\(key)'")
        } else if deleteStatus != errSecItemNotFound {
            print("⚠️  SecureStorage: Delete status: \(deleteStatus) for key '\(key)'")
        }

        // Add new item
        let status = SecItemAdd(query as CFDictionary, nil)

        if status == errSecSuccess {
            print("✅ SecureStorage: Successfully saved token for key '\(key)' to App Group '\(accessGroup)'")
            return true
        } else {
            print("❌ SecureStorage: Failed to save token for key '\(key)'. Status: \(status)")
            if status == errSecMissingEntitlement {
                print("   Error: Missing entitlement! Check App Group configuration.")
            }
            return false
        }
    }

    // MARK: - Get Token from Keychain

    /// Retrieves a token from the iOS Keychain
    /// - Parameter key: The identifier key for the token
    /// - Returns: The token string if found, nil otherwise
    static func getToken(forKey key: String) -> String? {
        print("🔍 SecureStorage: Attempting to retrieve token for key '\(key)'")
        print("   App Group: \(appGroupID)")
        print("   Access Group: \(accessGroup)")

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: appGroupID,
            kSecAttrAccessGroup as String: accessGroup,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else {
            if status == errSecItemNotFound {
                print("⚠️  SecureStorage: Token not found for key '\(key)'")
            } else {
                print("❌ SecureStorage: Failed to retrieve token for key '\(key)'. Status: \(status)")
                if status == errSecMissingEntitlement {
                    print("   Error: Missing entitlement! Check App Group configuration.")
                }
            }
            return nil
        }

        print("✅ SecureStorage: Successfully retrieved token for key '\(key)' (length: \(token.count) chars)")
        return token
    }

    // MARK: - Delete Token from Keychain

    /// Deletes a token from the iOS Keychain
    /// - Parameter key: The identifier key for the token to delete
    /// - Returns: True if deleted successfully or item doesn't exist, false otherwise
    @discardableResult
    static func deleteToken(forKey key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: appGroupID,
            kSecAttrAccessGroup as String: accessGroup
        ]

        let status = SecItemDelete(query as CFDictionary)

        // Both success and item-not-found are considered successful deletion
        if status == errSecSuccess || status == errSecItemNotFound {
            print("✅ SecureStorage: Successfully deleted token for key '\(key)'")
            return true
        } else {
            print("❌ SecureStorage: Failed to delete token for key '\(key)'. Status: \(status)")
            return false
        }
    }

    // MARK: - Migration Helper

    /// Migrates a token from UserDefaults to Keychain
    /// - Parameters:
    ///   - userDefaults: The UserDefaults instance to migrate from
    ///   - userDefaultsKey: The key in UserDefaults
    ///   - keychainKey: The key to use in Keychain
    /// - Returns: True if migration was successful or no migration was needed
    static func migrateFromUserDefaults(
        userDefaults: UserDefaults?,
        userDefaultsKey: String,
        keychainKey: String
    ) -> Bool {
        // Check if token already exists in Keychain
        if getToken(forKey: keychainKey) != nil {
            print("ℹ️ SecureStorage: Token already exists in Keychain for key '\(keychainKey)', skipping migration")
            // Clean up UserDefaults anyway
            userDefaults?.removeObject(forKey: userDefaultsKey)
            return true
        }

        // Check if there's a token in UserDefaults to migrate
        guard let token = userDefaults?.string(forKey: userDefaultsKey), !token.isEmpty else {
            print("ℹ️ SecureStorage: No token found in UserDefaults for key '\(userDefaultsKey)', nothing to migrate")
            return true
        }

        print("🔄 SecureStorage: Migrating token from UserDefaults to Keychain")

        // Save to Keychain
        let success = saveToken(token, forKey: keychainKey)

        if success {
            // Delete from UserDefaults after successful migration
            userDefaults?.removeObject(forKey: userDefaultsKey)
            print("✅ SecureStorage: Migration completed successfully")
        } else {
            print("❌ SecureStorage: Migration failed, keeping token in UserDefaults")
        }

        return success
    }
}
