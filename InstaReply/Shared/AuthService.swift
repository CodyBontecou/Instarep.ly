//
//  AuthService.swift
//  Instarep.ly
//
//  Service for handling user authentication with Sign in with Apple
//

import Foundation
import AuthenticationServices

class AuthService: NSObject {
    static let shared = AuthService()

    // IMPORTANT: Replace with your actual backend URL after deploying
    private let backendURL = "https://instareply-backend.vercel.app"
    private let storage = AppGroupStorage.shared

    // Authentication state
    var isAuthenticated: Bool {
        return storage.getAuthToken() != nil
    }

    private override init() {
        super.init()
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

    func authenticateWithBackend(identityToken: String) async throws -> AuthResponse {
        guard let url = URL(string: "\(backendURL)/api/auth") else {
            throw AuthError.invalidURL
        }

        let requestBody = AuthRequest(identityToken: identityToken)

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

            // Store auth token
            storage.saveAuthToken(authResponse.accessToken)

            return authResponse
        } else {
            throw AuthError.authenticationFailed("Server returned status \(httpResponse.statusCode)")
        }
    }

    // MARK: - Get User Stats

    func getUserStats() async throws -> UserUsageStats {
        guard let token = storage.getAuthToken() else {
            throw AuthError.notAuthenticated
        }

        guard let url = URL(string: "\(backendURL)/api/user-stats") else {
            throw AuthError.invalidURL
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.invalidResponse
        }

        if httpResponse.statusCode == 200 {
            let statsResponse = try JSONDecoder().decode(UserStatsResponse.self, from: data)
            return statsResponse.usage
        } else {
            throw AuthError.requestFailed("Failed to fetch user stats")
        }
    }

    // MARK: - Sign Out

    func signOut() {
        storage.deleteAuthToken()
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
                let authResponse = try await authenticateWithBackend(identityToken: identityToken)
                await MainActor.run {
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

struct AuthRequest: Codable {
    let identityToken: String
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

struct UserUsageStats: Codable {
    let usageCount: Int
    let usageLimit: Int
    let remainingRequests: Int
    let resetAt: Int
    let tier: String
}

// MARK: - Errors

enum AuthError: LocalizedError {
    case invalidURL
    case invalidResponse
    case invalidCredential
    case notAuthenticated
    case authenticationFailed(String)
    case requestFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server URL"
        case .invalidResponse:
            return "Invalid server response"
        case .invalidCredential:
            return "Invalid Sign in with Apple credential"
        case .notAuthenticated:
            return "You must sign in first"
        case .authenticationFailed(let message):
            return "Authentication failed: \(message)"
        case .requestFailed(let message):
            return "Request failed: \(message)"
        }
    }
}
