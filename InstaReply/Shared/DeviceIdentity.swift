import Foundation
import Security

/// Manages a persistent device identifier stored in the Keychain.
/// The device ID persists across app reinstalls since it's stored in the Keychain.
class DeviceIdentity {
    static let shared = DeviceIdentity()

    private let keychainKey = "com.isotech.InstaReply.deviceId"
    private let keychainService = "com.isotech.InstaReply"

    // Cache the device ID to avoid repeated keychain queries
    private var cachedDeviceId: String?
    private let lock = NSLock()

    private init() {}

    /// Returns the persistent device identifier.
    /// If no device ID exists, generates a new UUID and stores it in the Keychain.
    var deviceId: String {
        lock.lock()
        defer { lock.unlock() }

        // Return cached value if available
        if let cached = cachedDeviceId {
            return cached
        }

        // Try to read from Keychain
        if let existingId = readFromKeychain() {
            cachedDeviceId = existingId
            return existingId
        }

        // Generate and store new UUID
        let newId = UUID().uuidString
        if saveToKeychain(newId) {
            cachedDeviceId = newId
            print("[DeviceIdentity] Generated new device ID: \(newId)")
            return newId
        }

        // Fallback to memory-only ID if keychain fails
        print("[DeviceIdentity] Warning: Keychain save failed, using temporary ID")
        cachedDeviceId = newId
        return newId
    }

    // MARK: - Keychain Operations

    private func readFromKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainKey,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let deviceId = String(data: data, encoding: .utf8) else {
            return nil
        }

        return deviceId
    }

    private func saveToKeychain(_ deviceId: String) -> Bool {
        guard let data = deviceId.data(using: .utf8) else {
            return false
        }

        // Delete any existing item first
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainKey
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        // Add the new item
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainKey,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    /// Clears the cached device ID (for testing purposes)
    func clearCache() {
        lock.lock()
        cachedDeviceId = nil
        lock.unlock()
    }

    /// Deletes the device ID from the Keychain (for testing/reset purposes)
    func deleteDeviceId() {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainKey
        ]

        SecItemDelete(query as CFDictionary)
        cachedDeviceId = nil
    }
}
