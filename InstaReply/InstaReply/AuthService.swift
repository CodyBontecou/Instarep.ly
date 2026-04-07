//
//  AuthService.swift
//  Instarep.ly
//
//  Authentication service for handling Sign in with Apple and backend communication
//

import Foundation
import AuthenticationServices
import Combine
import GoogleSignIn

@MainActor
class AuthService: ObservableObject {
    static let shared = AuthService()

    @Published private(set) var isAuthenticated = false
    @Published private(set) var currentUser: AuthUser?
    @Published private(set) var authToken: String?

    private let keychain = KeychainHelper()
    private let storage = AppGroupStorage.shared

    private init() {
        loadAuthToken()
    }
    
    // MARK: - Public Methods
    
    func authenticateWithBackend(identityToken: String, provider: String = "apple") async throws -> AuthResponse {
        let url = APIConfig.endpoint("/api/auth")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let requestBody: [String: String] = [
            "identityToken": identityToken,
            "provider": provider
        ]
        request.httpBody = try JSONEncoder().encode(requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.networkError("Invalid response")
        }

        if httpResponse.statusCode != 200 {
            if let errorData = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw InstaReplyError.networkError(errorData.message ?? errorData.error)
            } else {
                throw InstaReplyError.networkError("Authentication failed")
            }
        }

        let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

        // Save authentication state
        self.authToken = authResponse.token
        self.currentUser = authResponse.user
        self.isAuthenticated = true

        // Store tokens in keychain for security and in app group storage for keyboard extension
        keychain.store(key: "auth_token", value: authResponse.token)
        storage.saveAuthToken(authResponse.token)

        // Store refresh token if available
        if let refreshToken = authResponse.refreshToken {
            keychain.store(key: "refresh_token", value: refreshToken)
            storage.saveRefreshToken(refreshToken)
        }

        // Store token expiry if available
        if let expiryDate = authResponse.expirationDate {
            let expiryTimestamp = expiryDate.timeIntervalSince1970
            keychain.store(key: "token_expiry", value: String(expiryTimestamp))
            storage.saveTokenExpiration(expiryDate)
        }

        return authResponse
    }

    // MARK: - Google Sign-In

    func signInWithGoogle(presentingViewController: UIViewController, completion: @escaping (Result<AuthResponse, Error>) -> Void) {
        guard let clientID = getGoogleClientID() else {
            completion(.failure(InstaReplyError.networkError("Google Sign-In is not configured")))
            return
        }

        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config

        GIDSignIn.sharedInstance.signIn(withPresenting: presentingViewController) { [weak self] result, error in
            guard let self = self else { return }

            if let error = error {
                completion(.failure(error))
                return
            }

            guard let user = result?.user,
                  let idToken = user.idToken?.tokenString else {
                completion(.failure(InstaReplyError.networkError("Failed to get Google credential")))
                return
            }

            // Authenticate with backend
            Task {
                do {
                    let authResponse = try await self.authenticateWithBackend(identityToken: idToken, provider: "google")
                    await MainActor.run {
                        completion(.success(authResponse))
                    }
                } catch {
                    await MainActor.run {
                        completion(.failure(error))
                    }
                }
            }
        }
    }

    private func getGoogleClientID() -> String? {
        // Read from Info.plist
        if let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String {
            return clientID
        }

        // Fallback: Try to read from GoogleService-Info.plist
        if let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let plist = NSDictionary(contentsOfFile: path),
           let clientID = plist["CLIENT_ID"] as? String {
            return clientID
        }

        return nil
    }

    // MARK: - Email/Password Authentication

    func signUpWithEmail(email: String, password: String) async throws -> AuthResponse {
        let url = APIConfig.endpoint("/api/auth")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let requestBody: [String: Any] = [
            "provider": "email",
            "email": email,
            "password": password,
            "action": "signup"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.networkError("Invalid response")
        }

        if httpResponse.statusCode != 200 {
            if let errorData = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw InstaReplyError.networkError(errorData.message ?? errorData.error)
            } else {
                throw InstaReplyError.networkError("Sign up failed")
            }
        }

        // Check if email verification is required
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let requiresVerification = json["requiresEmailVerification"] as? Bool,
           requiresVerification == true,
           let message = json["message"] as? String {
            // Don't authenticate yet - throw error with verification message
            throw InstaReplyError.emailVerificationRequired(message)
        }

        let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

        // Save authentication state
        self.authToken = authResponse.token
        self.currentUser = authResponse.user
        self.isAuthenticated = true

        // Store tokens in keychain and app group storage
        keychain.store(key: "auth_token", value: authResponse.token)
        storage.saveAuthToken(authResponse.token)

        // Store refresh token if available
        if let refreshToken = authResponse.refreshToken {
            keychain.store(key: "refresh_token", value: refreshToken)
            storage.saveRefreshToken(refreshToken)
        }

        // Store token expiry if available
        if let expiryDate = authResponse.expirationDate {
            let expiryTimestamp = expiryDate.timeIntervalSince1970
            keychain.store(key: "token_expiry", value: String(expiryTimestamp))
            storage.saveTokenExpiration(expiryDate)
        }

        return authResponse
    }

    func signInWithEmail(email: String, password: String) async throws -> AuthResponse {
        let url = APIConfig.endpoint("/api/auth")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let requestBody: [String: Any] = [
            "provider": "email",
            "email": email,
            "password": password,
            "action": "signin"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.networkError("Invalid response")
        }

        if httpResponse.statusCode != 200 {
            if let errorData = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                // Check if it's an email verification error
                if errorData.error == "Email not verified" {
                    throw InstaReplyError.emailVerificationRequired(errorData.message ?? "Please verify your email before signing in.")
                }
                throw InstaReplyError.networkError(errorData.message ?? errorData.error)
            } else {
                throw InstaReplyError.networkError("Sign in failed")
            }
        }

        let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

        // Save authentication state
        self.authToken = authResponse.token
        self.currentUser = authResponse.user
        self.isAuthenticated = true

        // Store tokens in keychain and app group storage
        keychain.store(key: "auth_token", value: authResponse.token)
        storage.saveAuthToken(authResponse.token)

        // Store refresh token if available
        if let refreshToken = authResponse.refreshToken {
            keychain.store(key: "refresh_token", value: refreshToken)
            storage.saveRefreshToken(refreshToken)
        }

        // Store token expiry if available
        if let expiryDate = authResponse.expirationDate {
            let expiryTimestamp = expiryDate.timeIntervalSince1970
            keychain.store(key: "token_expiry", value: String(expiryTimestamp))
            storage.saveTokenExpiration(expiryDate)
        }

        return authResponse
    }

    func resetPassword(email: String) async throws {
        let url = APIConfig.endpoint("/api/auth")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let requestBody: [String: Any] = [
            "provider": "email",
            "email": email,
            "password": "placeholder", // Required by backend but not used for reset
            "action": "reset"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.networkError("Invalid response")
        }

        if httpResponse.statusCode != 200 {
            if let errorData = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw InstaReplyError.networkError(errorData.message ?? errorData.error)
            } else {
                throw InstaReplyError.networkError("Password reset failed")
            }
        }
    }

    func deleteAccount() async throws {
        // Get valid auth token (will refresh if expired)
        let token: String
        do {
            token = try await TokenManager.shared.getValidToken()
        } catch {
            throw InstaReplyError.networkError("Not authenticated")
        }

        let url = APIConfig.endpoint("/api/user/delete")
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.networkError("Invalid response")
        }

        if httpResponse.statusCode == 200 {
            // Successfully deleted account - now clear local data
            signOut()
        } else {
            // Try to decode error response
            if let errorData = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw InstaReplyError.networkError(errorData.message ?? errorData.error)
            }
            throw InstaReplyError.networkError("Failed to delete account")
        }
    }

    func signOut() {
        // Sign out from Google if necessary
        GIDSignIn.sharedInstance.signOut()

        authToken = nil
        currentUser = nil
        isAuthenticated = false
        keychain.delete(key: "auth_token")
        keychain.delete(key: "refresh_token")
        keychain.delete(key: "token_expiry")
        storage.deleteAuthToken()
    }
    
    func refreshAuthenticationStatus() {
        loadAuthToken()
    }
    
    func getUserStats() async throws -> UserUsageStats {
        // Get valid auth token (will refresh if expired)
        let token: String
        do {
            token = try await TokenManager.shared.getValidToken()
        } catch {
            #if DEBUG
            print("❌ getUserStats: Failed to get valid token: \(error)")
            #endif
            throw InstaReplyError.notAuthenticated
        }

        #if DEBUG
        print("✅ getUserStats: Auth token present (length: \(token.count))")
        #endif

        let url = APIConfig.endpoint("/api/user-stats")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        #if DEBUG
        print("📡 Fetching user stats from: \(url.absoluteString)")
        #endif

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            #if DEBUG
            print("❌ Invalid HTTP response")
            #endif
            throw InstaReplyError.networkError("Invalid response")
        }

        #if DEBUG
        print("📡 getUserStats HTTP Status: \(httpResponse.statusCode)")

        // Log response data
        if let jsonString = String(data: data, encoding: .utf8) {
            print("📊 getUserStats Raw Response: \(jsonString)")
        }
        #endif

        if httpResponse.statusCode == 401 {
            // Token expired, try to refresh it
            #if DEBUG
            print("🔄 getUserStats: Received 401, attempting token refresh")
            #endif

            do {
                let newToken = try await refreshAccessToken()

                #if DEBUG
                print("🔄 getUserStats: Token refreshed, retrying request")
                #endif

                // Retry the request with new token
                var retryRequest = URLRequest(url: url)
                retryRequest.httpMethod = "GET"
                retryRequest.setValue("Bearer \(newToken)", forHTTPHeaderField: "Authorization")

                let (retryData, retryResponse) = try await URLSession.shared.data(for: retryRequest)

                guard let retryHttpResponse = retryResponse as? HTTPURLResponse else {
                    throw InstaReplyError.networkError("Invalid response after refresh")
                }

                if retryHttpResponse.statusCode != 200 {
                    if let errorData = try? JSONDecoder().decode(BackendErrorResponse.self, from: retryData) {
                        throw InstaReplyError.networkError(errorData.message ?? errorData.error)
                    } else {
                        throw InstaReplyError.networkError("Failed to fetch user stats after token refresh")
                    }
                }

                // Decode the retry response
                let decoder = JSONDecoder()
                if let stats = try? decoder.decode(UserUsageStats.self, from: retryData) {
                    return stats
                }

                struct UserStatsResponse: Codable {
                    let usage: UserUsageStats
                }
                let statsResponse = try decoder.decode(UserStatsResponse.self, from: retryData)
                return statsResponse.usage

            } catch {
                #if DEBUG
                print("❌ getUserStats: Token refresh failed: \(error)")
                #endif
                // If refresh fails, user will be signed out by refreshAccessToken
                throw error
            }
        }

        if httpResponse.statusCode != 200 {
            if let errorData = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw InstaReplyError.networkError(errorData.message ?? errorData.error)
            } else {
                throw InstaReplyError.networkError("Failed to fetch user stats")
            }
        }

        // Try to decode the response - handle both wrapped and direct formats
        let decoder = JSONDecoder()

        // First try direct format (current backend response)
        if let stats = try? decoder.decode(UserUsageStats.self, from: data) {
            #if DEBUG
            print("📊 Decoded stats (direct): creditBalance=\(stats.creditBalance), dailyFreeRemaining=\(stats.dailyFreeRemaining), totalAvailable=\(stats.totalCreditsAvailable)")
            #endif
            return stats
        }

        // Fallback to wrapped format for backward compatibility
        struct UserStatsResponse: Codable {
            let usage: UserUsageStats
        }

        let statsResponse = try decoder.decode(UserStatsResponse.self, from: data)
        #if DEBUG
        print("📊 Decoded stats (wrapped): creditBalance=\(statsResponse.usage.creditBalance), dailyFreeRemaining=\(statsResponse.usage.dailyFreeRemaining), totalAvailable=\(statsResponse.usage.totalCreditsAvailable)")
        #endif
        return statsResponse.usage
    }

    /// Refreshes the access token using the stored refresh token
    /// - Returns: The new access token
    /// - Throws: InstaReplyError if refresh fails
    func refreshAccessToken() async throws -> String {
        guard let refreshToken = keychain.retrieve(key: "refresh_token") else {
            #if DEBUG
            print("❌ refreshAccessToken: No refresh token found")
            #endif
            // No refresh token available, sign out
            signOut()
            throw InstaReplyError.notAuthenticated
        }

        #if DEBUG
        print("🔄 refreshAccessToken: Attempting to refresh token")
        #endif

        let url = APIConfig.endpoint("/api/refresh")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let requestBody: [String: String] = [
            "refreshToken": refreshToken
        ]
        request.httpBody = try JSONEncoder().encode(requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            #if DEBUG
            print("❌ refreshAccessToken: Invalid HTTP response")
            #endif
            throw InstaReplyError.networkError("Invalid response")
        }

        #if DEBUG
        print("📡 refreshAccessToken HTTP Status: \(httpResponse.statusCode)")
        #endif

        if httpResponse.statusCode == 401 {
            // Refresh token is also invalid/expired, sign out
            #if DEBUG
            print("❌ refreshAccessToken: Refresh token invalid/expired, signing out")
            #endif
            signOut()
            throw InstaReplyError.notAuthenticated
        }

        if httpResponse.statusCode != 200 {
            if let errorData = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw InstaReplyError.networkError(errorData.message ?? errorData.error)
            } else {
                throw InstaReplyError.networkError("Token refresh failed")
            }
        }

        // Decode the new tokens
        let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

        // Update stored tokens
        self.authToken = authResponse.token
        keychain.store(key: "auth_token", value: authResponse.token)
        storage.saveAuthToken(authResponse.token)

        // Update refresh token if a new one was provided
        if let newRefreshToken = authResponse.refreshToken {
            keychain.store(key: "refresh_token", value: newRefreshToken)
            storage.saveRefreshToken(newRefreshToken)
        }

        // Update token expiry if available
        if let expiryDate = authResponse.expirationDate {
            let expiryTimestamp = expiryDate.timeIntervalSince1970
            keychain.store(key: "token_expiry", value: String(expiryTimestamp))
            storage.saveTokenExpiration(expiryDate)
        }

        #if DEBUG
        print("✅ refreshAccessToken: Token refreshed successfully")
        #endif

        return authResponse.token
    }

    // MARK: - Private Methods

    nonisolated private static func normalizedToken(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func loadAuthToken() {
        let storageToken = Self.normalizedToken(storage.getAuthToken())
        let storageRefreshToken = Self.normalizedToken(storage.getRefreshToken())

        // Perform keychain operations asynchronously to avoid blocking main thread
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }

            // Prefer keychain, fallback to shared storage
            let keychainToken = Self.normalizedToken(self.keychain.retrieve(key: "auth_token"))
            let keychainRefreshToken = Self.normalizedToken(self.keychain.retrieve(key: "refresh_token"))

            let token = keychainToken ?? storageToken
            let refreshToken = keychainRefreshToken ?? storageRefreshToken

            await MainActor.run {
                // We only consider a session valid when both tokens are present.
                guard let token, refreshToken != nil else {
                    self.authToken = nil
                    self.currentUser = nil
                    self.isAuthenticated = false
                    return
                }

                self.authToken = token
                self.isAuthenticated = true

                // Keep storage and keychain in sync for extension/app reads.
                if self.storage.getAuthToken() == nil {
                    self.storage.saveAuthToken(token)
                }
                if self.storage.getRefreshToken() == nil, let refreshToken {
                    self.storage.saveRefreshToken(refreshToken)
                }
            }
        }
    }
}

// MARK: - Keychain Helper

private final class KeychainHelper: @unchecked Sendable {
    // IMPORTANT: Use same App Group as SecureStorage for consistency
    private let appGroupID = "group.com.bontecou.InstaReply"
    private let accessGroup = "group.com.bontecou.InstaReply"

    nonisolated func store(key: String, value: String) {
        let data = Data(value.utf8)

        print("🔐 KeychainHelper: Storing '\(key)' to App Group keychain")

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: appGroupID,
            kSecAttrAccessGroup as String: accessGroup,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        // Delete existing item first
        let deleteStatus = SecItemDelete(query as CFDictionary)
        if deleteStatus == errSecSuccess {
            print("🗑️  KeychainHelper: Deleted existing '\(key)'")
        }

        // Add new item
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess {
            print("✅ KeychainHelper: Successfully stored '\(key)'")
        } else {
            print("❌ KeychainHelper: Failed to store '\(key)'. Status: \(status)")
        }
    }

    nonisolated func retrieve(key: String) -> String? {
        print("🔍 KeychainHelper: Retrieving '\(key)' from App Group keychain")

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: appGroupID,
            kSecAttrAccessGroup as String: accessGroup,
            kSecReturnData as String: kCFBooleanTrue!,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var dataTypeRef: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &dataTypeRef)

        if status == errSecSuccess,
           let data = dataTypeRef as? Data,
           let value = String(data: data, encoding: .utf8) {
            print("✅ KeychainHelper: Successfully retrieved '\(key)' (length: \(value.count))")
            return value
        }

        if status == errSecItemNotFound {
            print("⚠️  KeychainHelper: '\(key)' not found")
        } else {
            print("❌ KeychainHelper: Failed to retrieve '\(key)'. Status: \(status)")
        }

        return nil
    }

    nonisolated func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: appGroupID,
            kSecAttrAccessGroup as String: accessGroup
        ]

        SecItemDelete(query as CFDictionary)
        print("🗑️  KeychainHelper: Deleted '\(key)'")
    }
}