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
    private let baseURL = "https://instareply-backend.vercel.app"
    
    private init() {
        loadAuthToken()
    }
    
    // MARK: - Public Methods
    
    func authenticateWithBackend(identityToken: String, provider: String = "apple") async throws -> AuthResponse {
        let url = URL(string: "\(baseURL)/api/auth")!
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

        // Store token in keychain for security and in app group storage for keyboard extension
        keychain.store(key: "auth_token", value: authResponse.token)
        storage.saveAuthToken(authResponse.token)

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
        let url = URL(string: "\(baseURL)/api/auth")!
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

        // Store token in keychain and app group storage
        keychain.store(key: "auth_token", value: authResponse.token)
        storage.saveAuthToken(authResponse.token)

        return authResponse
    }

    func signInWithEmail(email: String, password: String) async throws -> AuthResponse {
        let url = URL(string: "\(baseURL)/api/auth")!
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

        // Store token in keychain and app group storage
        keychain.store(key: "auth_token", value: authResponse.token)
        storage.saveAuthToken(authResponse.token)

        return authResponse
    }

    func resetPassword(email: String) async throws {
        let url = URL(string: "\(baseURL)/api/auth")!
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

    func authenticateWithSupabaseToken(_ token: String) {
        // Save the token
        self.authToken = token
        self.isAuthenticated = true

        // Store in keychain and app group storage
        keychain.store(key: "auth_token", value: token)
        storage.saveAuthToken(token)

        print("✅ AuthService: User authenticated with Supabase token")
    }

    func signOut() {
        // Sign out from Google if necessary
        GIDSignIn.sharedInstance.signOut()

        authToken = nil
        currentUser = nil
        isAuthenticated = false
        keychain.delete(key: "auth_token")
        storage.deleteAuthToken()
    }
    
    func refreshAuthenticationStatus() {
        loadAuthToken()
    }
    
    func getUserStats() async throws -> UserUsageStats {
        guard let token = authToken else {
            #if DEBUG
            print("❌ getUserStats: No auth token")
            #endif
            throw InstaReplyError.notAuthenticated
        }

        #if DEBUG
        print("✅ getUserStats: Auth token present (length: \(token.count))")
        #endif

        let url = URL(string: "\(baseURL)/api/user-stats")!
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
            // Token expired, sign out
            signOut()
            throw InstaReplyError.notAuthenticated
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
    
    // MARK: - Private Methods
    
    private func loadAuthToken() {
        // First try to get from keychain (more secure)
        if let token = keychain.retrieve(key: "auth_token") {
            authToken = token
            isAuthenticated = true
            // TODO: Validate token with backend and load user info if needed
        } else if let token = storage.getAuthToken() {
            // Fallback to app group storage
            authToken = token
            isAuthenticated = true
            // Also store in keychain for future use
            keychain.store(key: "auth_token", value: token)
        }
    }
}

// MARK: - Keychain Helper

private class KeychainHelper {
    func store(key: String, value: String) {
        let data = Data(value.utf8)
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: data
        ]
        
        // Delete existing item first
        SecItemDelete(query as CFDictionary)
        
        // Add new item
        SecItemAdd(query as CFDictionary, nil)
    }
    
    func retrieve(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: kCFBooleanTrue!,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        var dataTypeRef: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &dataTypeRef)
        
        if status == errSecSuccess,
           let data = dataTypeRef as? Data,
           let value = String(data: data, encoding: .utf8) {
            return value
        }
        
        return nil
    }
    
    func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]
        
        SecItemDelete(query as CFDictionary)
    }
}