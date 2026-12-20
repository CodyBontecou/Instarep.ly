//
//  FreemiumAccessManager.swift
//  Instarep.ly
//
//  Shared freemium gating backed by Keychain so the free-generation
//  counter survives app uninstall/reinstall and is shared with the keyboard.
//

import Foundation
import os.log
import Security

enum MonetizationConstants {
    static let freeGenerationLimit = 20
    static let unlimitedProductID = "com.bontecou.InstaReply.unlimited"
    static let unlockDeepLinkURL = URL(string: "instarep://unlock")!
}

struct FreemiumAccessSnapshot: Equatable {
    let freeGenerationsUsed: Int
    let freeGenerationLimit: Int
    let hasUnlockedUnlimited: Bool
    let isPersistentStoreAvailable: Bool
    let persistentStoreError: String?

    var usedFreeGenerationsForDisplay: Int {
        min(max(freeGenerationsUsed, 0), freeGenerationLimit)
    }

    var remainingFreeGenerations: Int {
        hasUnlockedUnlimited ? Int.max : max(0, freeGenerationLimit - freeGenerationsUsed)
    }

    var canGenerate: Bool {
        isPersistentStoreAvailable && (hasUnlockedUnlimited || freeGenerationsUsed < freeGenerationLimit)
    }
}

/// What purchase and generation code needs from the quota store; faked in tests.
nonisolated protocol FreemiumAccessControlling: AnyObject {
    func snapshot() -> FreemiumAccessSnapshot
    func validateCanGenerate() throws
    @discardableResult func recordSuccessfulGeneration() throws -> FreemiumAccessSnapshot
    @discardableResult func unlockUnlimited() throws -> FreemiumAccessSnapshot
    @discardableResult func revokeUnlimitedUnlock() throws -> FreemiumAccessSnapshot
}

nonisolated final class FreemiumAccessManager: FreemiumAccessControlling {
    static let shared = FreemiumAccessManager()

    private let keychainStore = KeychainFreemiumStore()
    private let lock = NSLock()
    private let logger = Logger(subsystem: "com.isotech.InstaReply", category: "Freemium")

    private init() {}

    func snapshot() -> FreemiumAccessSnapshot {
        do {
            let state = try withLock {
                try loadStateMergingLegacyUsageLocked()
            }
            return snapshot(from: state, isPersistentStoreAvailable: true, persistentStoreError: nil)
        } catch {
            return FreemiumAccessSnapshot(
                freeGenerationsUsed: MonetizationConstants.freeGenerationLimit,
                freeGenerationLimit: MonetizationConstants.freeGenerationLimit,
                hasUnlockedUnlimited: false,
                isPersistentStoreAvailable: false,
                persistentStoreError: error.localizedDescription
            )
        }
    }

    func validateCanGenerate() throws {
        do {
            let state = try withLock {
                try loadStateMergingLegacyUsageLocked()
            }

            guard state.hasUnlockedUnlimited || state.freeGenerationsUsed < MonetizationConstants.freeGenerationLimit else {
                throw InstaReplyError.freeGenerationLimitReached(limit: MonetizationConstants.freeGenerationLimit)
            }
        } catch let error as InstaReplyError {
            throw error
        } catch {
            throw InstaReplyError.purchaseStateUnavailable("Instarep.ly couldn't verify your free reply counter. \(error.localizedDescription)")
        }
    }

    @discardableResult
    func recordSuccessfulGeneration() throws -> FreemiumAccessSnapshot {
        do {
            return try withLock {
                var state = try loadStateMergingLegacyUsageLocked()

                guard state.hasUnlockedUnlimited || state.freeGenerationsUsed < MonetizationConstants.freeGenerationLimit else {
                    throw InstaReplyError.freeGenerationLimitReached(limit: MonetizationConstants.freeGenerationLimit)
                }

                if !state.hasUnlockedUnlimited {
                    state.freeGenerationsUsed += 1
                }

                state.updatedAt = Date()
                try saveStateLocked(state)
                logger.info("Recorded successful generation. Free used: \(state.freeGenerationsUsed, privacy: .public)/\(MonetizationConstants.freeGenerationLimit, privacy: .public), unlocked: \(state.hasUnlockedUnlimited, privacy: .public)")
                return snapshot(from: state, isPersistentStoreAvailable: true, persistentStoreError: nil)
            }
        } catch let error as InstaReplyError {
            throw error
        } catch {
            throw InstaReplyError.purchaseStateUnavailable("Instarep.ly couldn't update your free reply counter. \(error.localizedDescription)")
        }
    }

    @discardableResult
    func unlockUnlimited() throws -> FreemiumAccessSnapshot {
        try withLock {
            var state = try loadStateMergingLegacyUsageLocked()

            state.hasUnlockedUnlimited = true
            state.updatedAt = Date()
            try saveStateLocked(state)
            logger.info("Unlimited replies unlocked")
            return snapshot(from: state, isPersistentStoreAvailable: true, persistentStoreError: nil)
        }
    }

    @discardableResult
    func revokeUnlimitedUnlock() throws -> FreemiumAccessSnapshot {
        try withLock {
            var state = try loadStateMergingLegacyUsageLocked()
            state.hasUnlockedUnlimited = false
            state.updatedAt = Date()
            try saveStateLocked(state)
            logger.info("Unlimited replies revoked")
            return snapshot(from: state, isPersistentStoreAvailable: true, persistentStoreError: nil)
        }
    }

    private func loadStateMergingLegacyUsageLocked() throws -> FreemiumAccessState {
        var state = try keychainStore.loadState() ?? FreemiumAccessState()
        var didChange = false

        // Migrate existing installs from the old App Group usage counter once.
        // Future enforcement is Keychain-backed so uninstall/reinstall cannot reset it.
        if !state.hasMigratedLegacyUsage {
            let legacyUsageCount = AppGroupStorage.shared.getUsageCount()
            if legacyUsageCount > state.freeGenerationsUsed, !state.hasUnlockedUnlimited {
                state.freeGenerationsUsed = legacyUsageCount
                logger.info("Migrated legacy free generation usage: \(legacyUsageCount, privacy: .public)")
                didChange = true
            }
            state.hasMigratedLegacyUsage = true
            didChange = true
        }

        if didChange {
            state.updatedAt = Date()
            try saveStateLocked(state)
        }

        return state
    }

    private func saveStateLocked(_ state: FreemiumAccessState) throws {
        try keychainStore.saveState(state)
        AppGroupStorage.shared.saveFreemiumAccessMirror(
            freeGenerationsUsed: state.freeGenerationsUsed,
            hasUnlockedUnlimited: state.hasUnlockedUnlimited
        )
    }

    private func snapshot(
        from state: FreemiumAccessState,
        isPersistentStoreAvailable: Bool,
        persistentStoreError: String?
    ) -> FreemiumAccessSnapshot {
        FreemiumAccessSnapshot(
            freeGenerationsUsed: state.freeGenerationsUsed,
            freeGenerationLimit: MonetizationConstants.freeGenerationLimit,
            hasUnlockedUnlimited: state.hasUnlockedUnlimited,
            isPersistentStoreAvailable: isPersistentStoreAvailable,
            persistentStoreError: persistentStoreError
        )
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }
}

private struct FreemiumAccessState: Codable {
    var freeGenerationsUsed: Int = 0
    var hasUnlockedUnlimited: Bool = false
    var hasMigratedLegacyUsage: Bool = false
    var updatedAt: Date = Date()
}

private enum KeychainFreemiumStoreError: LocalizedError {
    case missingSharedAccessGroup
    case unexpectedData
    case readFailed(OSStatus)
    case writeFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .missingSharedAccessGroup:
            return "The shared Keychain access group is not configured."
        case .unexpectedData:
            return "The saved reply counter could not be read."
        case .readFailed(let status):
            return "The saved reply counter could not be opened. Keychain status: \(status)."
        case .writeFailed(let status):
            return "The saved reply counter could not be updated. Keychain status: \(status)."
        }
    }
}

private final class KeychainFreemiumStore {
    private let service = "com.bontecou.InstaReply.freemium"
    private let account = "generation-access"
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private lazy var accessGroup: String? = Self.sharedKeychainAccessGroup()

    func loadState() throws -> FreemiumAccessState? {
        var query = try baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw KeychainFreemiumStoreError.unexpectedData
            }
            return try decoder.decode(FreemiumAccessState.self, from: data)
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainFreemiumStoreError.readFailed(status)
        }
    }

    func saveState(_ state: FreemiumAccessState) throws {
        let data = try encoder.encode(state)
        var addQuery = try baseQuery()
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess { return }

        if addStatus == errSecDuplicateItem {
            let updateStatus = SecItemUpdate(
                try baseQuery() as CFDictionary,
                [kSecValueData as String: data] as CFDictionary
            )
            guard updateStatus == errSecSuccess else {
                throw KeychainFreemiumStoreError.writeFailed(updateStatus)
            }
            return
        }

        throw KeychainFreemiumStoreError.writeFailed(addStatus)
    }

    private func baseQuery() throws -> [String: Any] {
        guard let accessGroup else {
            throw KeychainFreemiumStoreError.missingSharedAccessGroup
        }

        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: accessGroup
        ]
    }

    private static func sharedKeychainAccessGroup() -> String? {
        guard let accessGroup = Bundle.main.object(forInfoDictionaryKey: "IRKeychainAccessGroup") as? String,
              !accessGroup.isEmpty else {
            return nil
        }

        return accessGroup
    }
}
