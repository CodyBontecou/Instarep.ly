//
//  TokenManager.swift
//  Instarep.ly
//
//  Token lifecycle management with automatic refresh
//

import Foundation

enum TokenManagerError: LocalizedError {
    case notAuthenticated
    case refreshFailed
    case invalidRefreshToken

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "Please sign in to continue."
        case .refreshFailed:
            return "Failed to refresh authentication. Please sign in again."
        case .invalidRefreshToken:
            return "Your session has expired. Please sign in again."
        }
    }
}

class TokenManager {
    static let shared = TokenManager()

    private let storage = AppGroupStorage.shared

    // Token refresh lock to prevent concurrent refresh requests
    private var isRefreshing = false
    private var refreshTask: Task<String, Error>?
    private let refreshLock = NSLock()

    private init() {}

    // MARK: - Token Validation

    /// Checks if the current access token has expired
    func isTokenExpired() -> Bool {
        guard let expirationDate = storage.getTokenExpiration() else {
            // If we don't have an expiration date, consider token expired
            return true
        }

        // Token is expired if current time is past expiration date
        return Date() > expirationDate
    }

    /// Gets a valid access token, refreshing if necessary
    func getValidToken() async throws -> String {
        // Check if we have a token
        guard storage.hasAuthToken() else {
            throw TokenManagerError.notAuthenticated
        }

        // If token is not expired, return it
        if !isTokenExpired() {
            guard let token = storage.getAuthToken() else {
                throw TokenManagerError.notAuthenticated
            }
            return token
        }

        // Token is expired, need to refresh
        print("🔄 Access token expired, refreshing...")

        // Check if a refresh is already in progress
        let existingTask = refreshLock.withLock { () -> Task<String, Error>? in
            if let task = refreshTask {
                return task
            }

            // Start a new refresh task
            let task = Task<String, Error> {
                try await refreshAccessToken()
            }
            refreshTask = task
            return nil
        }

        if let existingTask {
            #if DEBUG
            print("🔄 TokenManager: Waiting for existing refresh to complete...")
            #endif
            return try await existingTask.value
        }

        do {
            let token = try await refreshTask!.value
            // Clear the task on success
            refreshLock.withLock {
                refreshTask = nil
            }
            return token
        } catch {
            // Clear the task on failure
            refreshLock.withLock {
                refreshTask = nil
            }
            throw error
        }
    }

    // MARK: - Token Refresh

    /// Refreshes the access token using the refresh token
    private func refreshAccessToken() async throws -> String {
        guard let refreshToken = storage.getRefreshToken() else {
            print("❌ No refresh token available")
            throw TokenManagerError.notAuthenticated
        }

        guard let url = URL(string: "\(APIConfig.baseURL)/api/refresh") else {
            print("❌ Invalid refresh token endpoint URL")
            throw TokenManagerError.refreshFailed
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: String] = ["refreshToken": refreshToken]
        request.httpBody = try JSONEncoder().encode(body)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                print("❌ Invalid HTTP response during token refresh")
                throw TokenManagerError.refreshFailed
            }

            if httpResponse.statusCode == 200 {
                let refreshResponse = try JSONDecoder().decode(RefreshTokenResponse.self, from: data)

                // Calculate new expiration date (expiresIn - 5 minute buffer)
                let expirationDate = Date().addingTimeInterval(TimeInterval(refreshResponse.expiresIn - 300))

                // Save new tokens
                storage.saveAuthToken(refreshResponse.accessToken)
                storage.saveRefreshToken(refreshResponse.refreshToken)
                storage.saveTokenExpiration(expirationDate)

                print("✅ Access token refreshed successfully")
                return refreshResponse.accessToken
            } else if httpResponse.statusCode == 401 {
                // Refresh token is invalid or expired
                print("❌ Refresh token invalid or expired (401)")

                // Clear all auth data
                storage.deleteAuthToken()
                storage.deleteRefreshToken()
                storage.deleteTokenExpiration()

                throw TokenManagerError.invalidRefreshToken
            } else {
                print("❌ Token refresh failed with status: \(httpResponse.statusCode)")
                throw TokenManagerError.refreshFailed
            }
        } catch let error as TokenManagerError {
            // Re-throw TokenManagerError as-is
            throw error
        } catch {
            print("❌ Token refresh network error: \(error)")
            throw TokenManagerError.refreshFailed
        }
    }

    // MARK: - Response Model

    private struct RefreshTokenResponse: Codable {
        let accessToken: String
        let refreshToken: String
        let expiresIn: Int
    }
}
