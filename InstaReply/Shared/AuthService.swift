//
//  AuthService.swift
//  Instarep.ly
//
//  Service for handling user authentication with Sign in with Apple and Google
//

import Foundation
import AuthenticationServices
import GoogleSignIn

class AuthService: NSObject {
    static let shared = AuthService()

    // IMPORTANT: Replace with your actual backend URL after deploying
    private let backendURL = "https://instareply-backend.vercel.app"
    private let storage = AppGroupStorage.shared

    // Authentication state
    var isAuthenticated: Bool {
        return storage.getAuthToken() != nil
    }

    var currentAuthProvider: AuthProvider? {
        return storage.getAuthProvider()
    }

    // Store current user info for StoreKit integration
    var currentUser: AuthResponse.UserInfo?
    var currentToken: String?

    private override init() {
        super.init()
        // Load existing auth token and user info if available
        currentToken = storage.getAuthToken()
    }

    // MARK: - Sign in with Google

    func signInWithGoogle(presentingViewController: UIViewController, completion: @escaping (Result<AuthResponse, Error>) -> Void) {
        guard let clientID = getGoogleClientID() else {
            completion(.failure(AuthError.missingGoogleConfig))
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
                completion(.failure(AuthError.invalidCredential))
                return
            }

            // Authenticate with backend
            Task {
                do {
                    let authResponse = try await self.authenticateWithBackend(
                        identityToken: idToken,
                        provider: .google
                    )
                    await MainActor.run {
                        self.storage.saveAuthProvider(.google)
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
        // Read from Info.plist (no Firebase/GoogleService-Info.plist needed!)
        if let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String {
            return clientID
        }

        // Fallback: Try to read from GoogleService-Info.plist (if you want Firebase compatibility)
        if let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let plist = NSDictionary(contentsOfFile: path),
           let clientID = plist["CLIENT_ID"] as? String {
            return clientID
        }

        return nil
    }

    // MARK: - Sign in with Apple

    func signInWithApple(completion: @escaping (Result<AuthResponse, Error>) -> Void) {
        let provider = ASAuthorizationAppleIDProvider()
        let request = provider.createRequest()
        request.requestedScopes = [.email]

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.performRequests()

        // Store completion handler for delegate callback
        self.authCompletionHandler = completion
    }

    // Completion handler for Sign in with Apple
    private var authCompletionHandler: ((Result<AuthResponse, Error>) -> Void)?

    // MARK: - Backend Authentication

    func authenticateWithBackend(identityToken: String, provider: AuthProvider = .apple) async throws -> AuthResponse {
        guard let url = URL(string: "\(backendURL)/api/auth") else {
            throw AuthError.invalidURL
        }

        let requestBody = AuthRequest(identityToken: identityToken, provider: provider.rawValue)

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(requestBody)

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

            // Store auth token and user info
            storage.saveAuthToken(authResponse.accessToken)
            self.currentToken = authResponse.accessToken
            self.currentUser = authResponse.user

            // Refresh StoreKit subscription status
            Task {
                await StoreKitService.shared.refreshSubscriptionStatus()
            }

            return authResponse
        } else {
            throw AuthError.authenticationFailed("Server returned status \(httpResponse.statusCode)")
        }
    }

    // MARK: - Get User Stats

    func getUserStats() async throws -> UserUsageStats {
        guard let token = storage.getAuthToken() else {
            print("❌ getUserStats: No auth token found")
            throw AuthError.notAuthenticated
        }

        print("✅ getUserStats: Auth token present (length: \(token.count))")

        guard let url = URL(string: "\(backendURL)/api/user-stats") else {
            print("❌ getUserStats: Invalid URL")
            throw AuthError.invalidURL
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        print("📡 Fetching user stats from: \(url.absoluteString)")

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            print("❌ Invalid HTTP response")
            throw AuthError.invalidResponse
        }

        print("📡 getUserStats HTTP Status: \(httpResponse.statusCode)")

        // Log response data regardless of status code
        if let jsonString = String(data: data, encoding: .utf8) {
            print("📊 getUserStats Raw Response: \(jsonString)")
        } else {
            print("⚠️ Could not decode response data as UTF-8")
        }

        if httpResponse.statusCode == 200 {
            // Try to decode the response - handle both wrapped and direct formats
            let decoder = JSONDecoder()

            do {
                // First try direct format (current backend response)
                if let stats = try? decoder.decode(UserUsageStats.self, from: data) {
                    print("📊 Decoded stats (direct): creditBalance=\(stats.creditBalance), dailyFreeRemaining=\(stats.dailyFreeRemaining), totalAvailable=\(stats.totalCreditsAvailable)")
                    return stats
                }

                // Fallback to wrapped format for backward compatibility
                let statsResponse = try decoder.decode(UserStatsResponse.self, from: data)
                print("📊 Decoded stats (wrapped): creditBalance=\(statsResponse.usage.creditBalance), dailyFreeRemaining=\(statsResponse.usage.dailyFreeRemaining), totalAvailable=\(statsResponse.usage.totalCreditsAvailable)")
                return statsResponse.usage
            } catch {
                print("❌ Failed to decode user stats: \(error)")
                if let decodingError = error as? DecodingError {
                    switch decodingError {
                    case .keyNotFound(let key, let context):
                        print("   Missing key '\(key.stringValue)' - \(context.debugDescription)")
                    case .typeMismatch(let type, let context):
                        print("   Type mismatch for type '\(type)' - \(context.debugDescription)")
                    case .valueNotFound(let type, let context):
                        print("   Value not found for type '\(type)' - \(context.debugDescription)")
                    case .dataCorrupted(let context):
                        print("   Data corrupted - \(context.debugDescription)")
                    @unknown default:
                        print("   Unknown decoding error")
                    }
                }
                throw error
            }
        } else {
            throw AuthError.requestFailed("Failed to fetch user stats")
        }
    }

    // MARK: - Sync Subscription

    func syncSubscriptionStatus(hasActiveSubscription: Bool) async throws -> UserUsageStats {
        guard let token = storage.getAuthToken() else {
            throw AuthError.notAuthenticated
        }

        guard let url = URL(string: "\(backendURL)/api/sync-subscription") else {
            throw AuthError.invalidURL
        }

        let requestBody = ["hasActiveSubscription": hasActiveSubscription]

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        urlRequest.httpBody = try JSONEncoder().encode(requestBody)

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            let syncResponse = try JSONDecoder().decode(SyncSubscriptionResponse.self, from: data)
            return syncResponse.stats
        } else {
            throw AuthError.requestFailed("Failed to sync subscription status")
        }
    }

    // MARK: - Email/Password Authentication

    func signUpWithEmail(email: String, password: String) async throws -> AuthResponse {
        guard let url = URL(string: "\(backendURL)/api/auth") else {
            throw AuthError.invalidURL
        }

        let requestBody: [String: Any] = [
            "provider": "email",
            "email": email,
            "password": password,
            "action": "signup"
        ]

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

            // Store auth token and user info
            storage.saveAuthToken(authResponse.accessToken)
            storage.saveAuthProvider(.email)
            self.currentToken = authResponse.accessToken
            self.currentUser = authResponse.user

            // Refresh StoreKit subscription status
            Task {
                await StoreKitService.shared.refreshSubscriptionStatus()
            }

            return authResponse
        } else {
            // Try to decode error response
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.authenticationFailed(errorResponse.message ?? "Sign up failed")
            }
            throw AuthError.authenticationFailed("Server returned status \(httpResponse.statusCode)")
        }
    }

    func signInWithEmail(email: String, password: String) async throws -> AuthResponse {
        guard let url = URL(string: "\(backendURL)/api/auth") else {
            throw AuthError.invalidURL
        }

        let requestBody: [String: Any] = [
            "provider": "email",
            "email": email,
            "password": password,
            "action": "signin"
        ]

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

            // Store auth token and user info
            storage.saveAuthToken(authResponse.accessToken)
            storage.saveAuthProvider(.email)
            self.currentToken = authResponse.accessToken
            self.currentUser = authResponse.user

            // Refresh StoreKit subscription status
            Task {
                await StoreKitService.shared.refreshSubscriptionStatus()
            }

            return authResponse
        } else {
            // Try to decode error response
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.authenticationFailed(errorResponse.message ?? "Sign in failed")
            }
            throw AuthError.authenticationFailed("Server returned status \(httpResponse.statusCode)")
        }
    }

    func resetPassword(email: String) async throws {
        guard let url = URL(string: "\(backendURL)/api/auth") else {
            throw AuthError.invalidURL
        }

        let requestBody: [String: Any] = [
            "provider": "email",
            "email": email,
            "password": "placeholder", // Required by backend but not used for reset
            "action": "reset"
        ]

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            // Try to decode error response
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError.requestFailed(errorResponse.message ?? "Password reset failed")
            }
            throw AuthError.requestFailed("Password reset failed")
        }
    }

    // MARK: - Sign Out

    func signOut() {
        // Sign out from Google if that's the current provider
        if currentAuthProvider == .google {
            GIDSignIn.sharedInstance.signOut()
        }

        storage.deleteAuthToken()
        storage.deleteAuthProvider()
        currentUser = nil
        currentToken = nil

        // Reset StoreKit credit balance
        // This prevents credit state from persisting across different user accounts
        Task { @MainActor in
            StoreKitService.shared.resetCreditBalance()
        }
    }
}

// MARK: - ASAuthorizationControllerDelegate

extension AuthService: ASAuthorizationControllerDelegate {
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let identityTokenData = appleIDCredential.identityToken,
              let identityToken = String(data: identityTokenData, encoding: .utf8) else {
            authCompletionHandler?(.failure(AuthError.invalidCredential))
            return
        }

        // Authenticate with backend
        Task {
            do {
                let authResponse = try await authenticateWithBackend(identityToken: identityToken, provider: .apple)
                await MainActor.run {
                    storage.saveAuthProvider(.apple)
                    authCompletionHandler?(.success(authResponse))
                }
            } catch {
                await MainActor.run {
                    authCompletionHandler?(.failure(error))
                }
            }
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        authCompletionHandler?(.failure(error))
    }
}

// MARK: - Models

enum AuthProvider: String, Codable {
    case apple = "apple"
    case google = "google"
    case email = "email"
}

struct AuthRequest: Codable {
    let identityToken: String
    let provider: String?
}

struct AuthResponse: Codable {
    let accessToken: String
    let user: UserInfo
    let usage: UserUsageStats?

    struct UserInfo: Codable {
        let id: String
        let email: String?
        let tier: String
        let createdAt: Int
    }
}

struct UserStatsResponse: Codable {
    let usage: UserUsageStats
}

struct SyncSubscriptionResponse: Codable {
    let success: Bool
    let tier: String
    let stats: UserUsageStats
}

struct ErrorResponse: Codable {
    let error: String
    let message: String?
}

// MARK: - Errors

enum AuthError: LocalizedError {
    case invalidURL
    case invalidResponse
    case invalidCredential
    case notAuthenticated
    case authenticationFailed(String)
    case requestFailed(String)
    case missingGoogleConfig

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server URL"
        case .invalidResponse:
            return "Invalid server response"
        case .invalidCredential:
            return "Invalid authentication credential"
        case .notAuthenticated:
            return "You must sign in first"
        case .authenticationFailed(let message):
            return "Authentication failed: \(message)"
        case .requestFailed(let message):
            return "Request failed: \(message)"
        case .missingGoogleConfig:
            return "Google Sign-In is not configured. Please add GoogleService-Info.plist to the project."
        }
    }
}
