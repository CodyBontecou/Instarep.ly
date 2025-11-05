//
//  KeyboardPermissionsChecker.swift
//  InstaReply
//
//  Utility to check keyboard permissions status
//

import UIKit

class KeyboardPermissionsChecker {
    static let shared = KeyboardPermissionsChecker()

    private let storage = AppGroupStorage.shared

    private init() {}

    /// Updates the full access status from the keyboard extension
    /// This should be called from the keyboard extension when it loads
    func updateFullAccessStatus(hasAccess: Bool) {
        storage.updateKeyboardFullAccessStatus(hasAccess: hasAccess)
    }

    /// Checks if the keyboard has full access enabled
    /// Returns true if full access is granted, false otherwise
    /// This reads the status set by the keyboard extension
    func hasFullAccess() -> Bool {
        return storage.hasKeyboardFullAccess()
    }

    /// Checks if keyboard permissions are properly configured
    /// Returns false if we should show the permissions prompt
    func shouldShowPermissionsPrompt() -> Bool {
        return !hasFullAccess()
    }
}

