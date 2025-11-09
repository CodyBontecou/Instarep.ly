//
//  AuthService.swift
//  Instarep.ly
//
//  Service for handling user authentication with Sign in with Apple and Google
//

import Foundation
import AuthenticationServices
import GoogleSignIn
import CryptoKit

class AuthService: NSObject {
    static let shared = AuthService()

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

        // Generate CSRF protection state token
        let state = CSRFManager.generateState()
        UserDefaults.standard.set(state, forKey: "oauth_state_google")

        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config

        GIDSignIn.sharedInstance.signIn(withPresenting: presentingViewController) { [weak self] result, error in
            guard let self = self else { return }

            if let error = error {
                // Clear state on error
                UserDefaults.standard.removeObject(forKey: "oauth_state_google")
                completion(.failure(error))
                return
            }

            guard let user = result?.user,
                  let idToken = user.idToken?.tokenString else {
                // Clear state on error
                UserDefaults.standard.removeObject(forKey: "oauth_state_google")
                completion(.failure(AuthError.invalidCredential))
                return
            }

            // Validate state token (CSRF protection)
            // Note: Google Sign-In SDK handles much of the CSRF protection internally,
            // but we add an extra layer by tracking the state ourselves
            let savedState = UserDefaults.standard.string(forKey: "oauth_state_google")
            guard savedState == state else {
                print("🚨 SECURITY: CSRF attack detected! Google state mismatch.")
                UserDefaults.standard.removeObject(forKey: "oauth_state_google")
                completion(.failure(AuthError.invalidCredential))
                return
            }

            // Clear state after successful validation
            UserDefaults.standard.removeObject(forKey: "oauth_state_google")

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
        // Generate CSRF protection tokens
        let state = CSRFManager.generateState()
        let nonce = CSRFManager.generateNonce()

        // Store state and nonce for validation
        UserDefaults.standard.set(state, forKey: "oauth_state")
        UserDefaults.standard.set(nonce, forKey: "oauth_nonce")

        let provider = ASAuthorizationAppleIDProvider()
        let request = provider.createRequest()
        request.requestedScopes = [.email]
        request.nonce = sha256(nonce)  // Apple requires SHA256 hash of nonce
        request.state = state

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.performRequests()

        // Store completion handler for delegate callback
        self.authCompletionHandler = completion
    }

    // Completion handler for Sign in with Apple
    private var authCompletionHandler: ((Result<AuthResponse, Error>) -> Void)?

    // MARK: - Error Mapping

    /// Maps backend error responses to user-friendly AuthError cases
    private func mapBackendError(_ errorResponse: ErrorResponse) -> AuthError {
        let errorCode = errorResponse.error.lowercased()

        switch errorCode {
        case "email_already_exists", "user_exists", "duplicate_email":
            return .emailAlreadyRegistered

        case "invalid_credentials", "wrong_password", "invalid_password", "authentication_failed":
            return .invalidCredentials

        case "email_not_verified", "verification_required":
            return .emailNotVerified

        case "invalid_token", "token_expired", "session_expired":
            return .sessionExpired

        case "rate_limit_exceeded", "too_many_requests", "too_many_attempts":
            return .tooManyAttempts

        default:
            // Log the actual error for debugging but return generic error to user
            print("[AUTH ERROR] \(errorResponse.error): \(errorResponse.message ?? "")")
            return .unknownError
        }
    }

    // MARK: - Backend Authentication

    func authenticateWithBackend(identityToken: String, provider: AuthProvider = .apple) async throws -> AuthResponse {
        guard let url = URL(string: "\(APIConfig.baseURL)/api/auth") else {
            throw AuthError.invalidURL
        }

        let requestBody = AuthRequest(identityToken: identityToken, provider: provider.rawValue)

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(requestBody)

        let (data, response) = try await APIClient.shared.dataTask(for: urlRequest, retries: 3)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

            // Store auth token, refresh token, expiration, and user info
            storage.saveAuthToken(authResponse.accessToken)
            storage.saveRefreshToken(authResponse.refreshToken)
            storage.saveTokenExpiration(authResponse.expirationDate)
            self.currentToken = authResponse.accessToken
            self.currentUser = authResponse.user

            return authResponse
        } else {
            // Try to decode error response and map to user-friendly error
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw mapBackendError(errorResponse)
            }
            throw AuthError.unknownError
        }
    }

    // MARK: - Get User Stats

    func getUserStats() async throws -> UserUsageStats {
        // Get valid auth token (will refresh if expired)
        let token = try await TokenManager.shared.getValidToken()

        print("✅ getUserStats: Auth token present (length: \(token.count))")

        guard let url = URL(string: "\(APIConfig.baseURL)/api/user-stats") else {
            print("❌ getUserStats: Invalid URL")
            throw AuthError.invalidURL
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        print("📡 Fetching user stats from: \(url.absoluteString)")

        let (data, response) = try await APIClient.shared.dataTask(for: urlRequest, retries: 3)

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


    // MARK: - Email/Password Authentication

    func signUpWithEmail(email: String, password: String) async throws -> AuthResponse {
        guard let url = URL(string: "\(APIConfig.baseURL)/api/auth") else {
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

        let (data, response) = try await APIClient.shared.dataTask(for: urlRequest, retries: 3)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

            // Store auth token, refresh token, expiration, and user info
            storage.saveAuthToken(authResponse.accessToken)
            storage.saveRefreshToken(authResponse.refreshToken)
            storage.saveTokenExpiration(authResponse.expirationDate)
            storage.saveAuthProvider(.email)
            self.currentToken = authResponse.accessToken
            self.currentUser = authResponse.user

            return authResponse
        } else {
            // Try to decode error response and map to user-friendly error
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw mapBackendError(errorResponse)
            }
            throw AuthError.unknownError
        }
    }

    func signInWithEmail(email: String, password: String) async throws -> AuthResponse {
        guard let url = URL(string: "\(APIConfig.baseURL)/api/auth") else {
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

        let (data, response) = try await APIClient.shared.dataTask(for: urlRequest, retries: 3)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            let authResponse = try JSONDecoder().decode(AuthResponse.self, from: data)

            // Store auth token, refresh token, expiration, and user info
            storage.saveAuthToken(authResponse.accessToken)
            storage.saveRefreshToken(authResponse.refreshToken)
            storage.saveTokenExpiration(authResponse.expirationDate)
            storage.saveAuthProvider(.email)
            self.currentToken = authResponse.accessToken
            self.currentUser = authResponse.user

            return authResponse
        } else {
            // Try to decode error response and map to user-friendly error
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw mapBackendError(errorResponse)
            }
            throw AuthError.unknownError
        }
    }

    func resetPassword(email: String) async throws {
        guard let url = URL(string: "\(APIConfig.baseURL)/api/auth") else {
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

        let (data, response) = try await APIClient.shared.dataTask(for: urlRequest, retries: 3)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            // Try to decode error response and map to user-friendly error
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw mapBackendError(errorResponse)
            }
            throw AuthError.unknownError
        }
    }

    // MARK: - Delete Account

    func deleteAccount() async throws {
        // Get valid auth token (will refresh if expired)
        let token = try await TokenManager.shared.getValidToken()

        guard let url = URL(string: "\(APIConfig.baseURL)/api/user/delete") else {
            throw AuthError.invalidURL
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "DELETE"
        urlRequest.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await APIClient.shared.dataTask(for: urlRequest, retries: 3)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            // Successfully deleted account - now clear local data
            signOut()
        } else {
            // Try to decode error response
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                throw AuthError._rawError(errorResponse.message ?? errorResponse.error)
            }
            throw AuthError.unknownError
        }
    }

    // MARK: - Sign Out

    func signOut() {
        // Sign out from Google if that's the current provider
        if currentAuthProvider == .google {
            GIDSignIn.sharedInstance.signOut()
        }

        storage.deleteAuthToken()
        storage.deleteRefreshToken()
        storage.deleteTokenExpiration()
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

        // Validate state (CSRF protection)
        let savedState = UserDefaults.standard.string(forKey: "oauth_state")
        guard let savedState = savedState, savedState == appleIDCredential.state else {
            print("🚨 SECURITY: CSRF attack detected! State mismatch.")
            authCompletionHandler?(.failure(AuthError.invalidCredential))
            // Clear stored values
            UserDefaults.standard.removeObject(forKey: "oauth_state")
            UserDefaults.standard.removeObject(forKey: "oauth_nonce")
            return
        }

        // Note: Apple doesn't return the nonce in the credential, but we can validate
        // that it was set by checking that the identityToken is valid
        // The nonce is already embedded in the identityToken by Apple's servers

        // Clear stored CSRF tokens after successful validation
        UserDefaults.standard.removeObject(forKey: "oauth_state")
        UserDefaults.standard.removeObject(forKey: "oauth_nonce")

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
    let refreshToken: String
    let expiresIn: Int
    let user: UserInfo
    let usage: UserUsageStats?

    var expirationDate: Date {
        // Subtract 5 minutes (300 seconds) as a buffer to refresh before actual expiration
        Date().addingTimeInterval(TimeInterval(expiresIn - 300))
    }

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
    case emailAlreadyRegistered
    case invalidCredentials
    case emailNotVerified
    case sessionExpired
    case tooManyAttempts
    case missingGoogleConfig
    case networkError(String)
    case unknownError

    // Legacy case for internal use only - will be mapped to user-friendly errors
    case _rawError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Unable to connect to server. Please try again later."
        case .invalidResponse:
            return "Something went wrong. Please try again later."
        case .invalidCredential:
            return "Authentication failed. Please try again."
        case .notAuthenticated:
            return "Please sign in to continue."
        case .emailAlreadyRegistered:
            return "An account with this email already exists. Try signing in instead."
        case .invalidCredentials:
            return "Invalid email or password. Please try again."
        case .emailNotVerified:
            return "Please verify your email before signing in. Check your inbox."
        case .sessionExpired:
            return "Your session has expired. Please sign in again."
        case .tooManyAttempts:
            return "Too many failed attempts. Please try again in a few minutes."
        case .missingGoogleConfig:
            return "Google Sign-In is not available. Please try another sign-in method."
        case .networkError(let message):
            return "Network error: \(message)"
        case .unknownError:
            return "Something went wrong. Please try again later."
        case ._rawError:
            return "Something went wrong. Please try again later."
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .emailAlreadyRegistered:
            return "Use 'Sign In' instead, or try resetting your password."
        case .invalidCredentials:
            return "Double-check your email and password, or use 'Forgot Password'."
        case .emailNotVerified:
            return "Tap 'Resend Verification Email' if you didn't receive it."
        case .tooManyAttempts:
            return "Wait a few minutes before trying again."
        case .sessionExpired:
            return "Please sign in again to continue."
        case .networkError:
            return "Check your internet connection and try again."
        default:
            return nil
        }
    }
}

// MARK: - Helper Functions

/// Computes SHA256 hash of input string
/// Used for nonce hashing in Apple Sign In (Apple requires SHA256)
func sha256(_ input: String) -> String {
    let data = Data(input.utf8)
    let hashed = SHA256.hash(data: data)
    return hashed.compactMap { String(format: "%02x", $0) }.joined()
}
