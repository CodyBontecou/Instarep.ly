//
//  CSRFManager.swift
//  Instarep.ly
//
//  Manager for generating and validating CSRF tokens (state and nonce) for OAuth flows
//

import Foundation
import Security

class CSRFManager {
    /// Generates a cryptographically secure random state token for CSRF protection
    /// - Returns: Base64-encoded random string (32 bytes)
    static func generateState() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
    }

    /// Generates a cryptographically secure random nonce for replay attack prevention
    /// - Returns: Base64-encoded random string (32 bytes)
    static func generateNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
    }
}
