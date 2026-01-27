//
//  LLMService.swift
//  Instarep.ly
//
//  Service for interacting with LLM providers (Gemini, OpenAI, Anthropic)
//

import Foundation

class LLMService {
    static let shared = LLMService()

    private let storage = AppGroupStorage.shared

    private init() {}

    // MARK: - Error Mapping

    /// Maps backend error responses to user-friendly InstaReplyError cases
    private func mapBackendError(_ errorResponse: BackendErrorResponse) -> InstaReplyError {
        let errorCode = errorResponse.error.lowercased()

        // Log actual error for debugging
        print("[LLM ERROR] \(errorResponse.error): \(errorResponse.message ?? "")")

        switch errorCode {
        case "insufficient_credits":
            return .insufficientCredits(message: errorResponse.message)

        case "rate_limit_exceeded", "too_many_requests":
            return .rateLimitExceeded(retryAfter: errorResponse.retryAfter)

        case "not_authenticated", "invalid_token", "token_expired":
            return .notAuthenticated

        case "server_error", "internal_error", "service_unavailable":
            return .serverError

        case "network_error", "connection_failed":
            return .networkError("Unable to connect to service")

        case "empty_response", "no_content":
            return .emptyResponse

        default:
            return .unknownError
        }
    }

    // MARK: - Generate Reply

    func generateReply(
        for comment: String,
        settings: ReplySettings? = nil
    ) async throws -> String {
        // Use provided settings, or check for active profile, or get from storage
        let replySettings: ReplySettings
        let profileLanguage: String?
        let modelProvider: String?

        if let providedSettings = settings {
            replySettings = providedSettings
            profileLanguage = nil // Will use global language setting
            modelProvider = storage.getSelectedModelProvider() // Global model provider setting
        } else if let activeProfileId = storage.getActiveProfileId(),
                  let cachedProfiles = await storage.getCachedProfiles(),
                  let activeProfile = cachedProfiles.first(where: { $0.id == activeProfileId }) {
            // Use active profile settings
            replySettings = activeProfile.toReplySettings()
            profileLanguage = activeProfile.language
            modelProvider = activeProfile.modelProvider ?? storage.getSelectedModelProvider()
            print("✅ Using active profile: \(activeProfile.name) with language: \(profileLanguage ?? "default"), model: \(modelProvider ?? "default (Gemini)")")
        } else {
            // Fallback to stored settings
            replySettings = storage.getSettings()
            profileLanguage = nil
            modelProvider = storage.getSelectedModelProvider()
            print("⚠️ No active profile, using stored settings")
        }

        // Use backend API
        let reply = try await generateReplyViaBackend(
            for: comment,
            settings: replySettings,
            profileLanguage: profileLanguage,
            modelProvider: modelProvider
        )

        // Save for history
        storage.saveLastReply(reply, for: comment)
        storage.incrementUsageCount()

        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Backend API Call

    private func generateReplyViaBackend(
        for comment: String,
        settings: ReplySettings,
        profileLanguage: String? = nil,
        modelProvider: String? = nil
    ) async throws -> String {
        // Check if we're in a keyboard extension context and verify Full Access
        // Keyboard extensions cannot make network requests without Full Access
        if isKeyboardExtension() {
            guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
                print("[LLM] Cannot make network request: Full Access not enabled")
                throw InstaReplyError.networkError("Full Access is required. Enable in Settings > Keyboard > Keyboards > InstaReply")
            }
        }

        let url = APIConfig.endpoint("/api/generate-reply")

        // Get valid auth token (will refresh if expired)
        let authToken = try await TokenManager.shared.getValidToken()

        // Get device ID for rate limiting
        let deviceId = storage.getDeviceID()

        // Get language code for backend to use language-specific prompts
        // Priority: 1) Profile language, 2) Global language setting
        let languageCode: String?
        if let profileLang = profileLanguage {
            languageCode = profileLang
            print("🌐 Using profile language: \(languageCode ?? "nil")")
        } else if let savedLanguage = storage.getSelectedLanguage(),
                  let language = AppLanguage(rawValue: savedLanguage) {
            languageCode = language.code
            print("🌐 Using global language setting: \(languageCode ?? "nil") (\(language.rawValue))")
        } else {
            languageCode = nil
            print("🌐 No language selected, backend will use default")
        }

        // Create request
        let requestBody = BackendReplyRequest(
            comment: comment,
            deviceId: deviceId,
            language: languageCode,
            modelProvider: modelProvider, // nil = backend uses default (Gemini)
            settings: BackendReplyRequest.BackendSettings(
                preset: settings.preset.rawValue,
                maxLength: settings.maxLength,
                includeEmojis: settings.includeEmojis,
                customPrompt: settings.customPrompt
            )
        )

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.addValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")

        // Encode request
        urlRequest.httpBody = try JSONEncoder().encode(requestBody)

        // Make request with retry logic and cancellation support
        do {
            return try await withTaskCancellationHandler {
                let (data, response) = try await APIClient.shared.dataTask(for: urlRequest, retries: 3)

                guard let httpResponse = response as? HTTPURLResponse else {
                    print("[LLM] Invalid HTTP response")
                    throw InstaReplyError.unknownError
                }

                // Handle response
                switch httpResponse.statusCode {
            case 200:
                let backendResponse = try JSONDecoder().decode(BackendReplyResponse.self, from: data)
                return backendResponse.reply

            case 402:
                // Insufficient credits (Payment Required)
                if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                    print("[LLM] Insufficient credits: \(errorResponse.message ?? "")")
                    throw mapBackendError(errorResponse)
                }
                throw InstaReplyError.insufficientCredits(message: nil)

            case 429:
                // Rate limit exceeded (too many requests)
                if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                    print("[LLM] Rate limit: \(errorResponse.message ?? "")")
                    throw mapBackendError(errorResponse)
                }
                throw InstaReplyError.rateLimitExceeded(retryAfter: nil)

            case 401, 403:
                // Authentication errors
                if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                    throw mapBackendError(errorResponse)
                }
                throw InstaReplyError.notAuthenticated

            case 500...599:
                // Server errors
                throw InstaReplyError.serverError

            default:
                // Try to decode error response and map to user-friendly error
                if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                    throw mapBackendError(errorResponse)
                }
                throw InstaReplyError.unknownError
                }
            } onCancel: {
                print("[LLM] generateReplyViaBackend cancelled")
            }
        } catch let error as APIError {
            // Map APIClient errors to InstaReplyError
            switch error {
            case .networkError:
                throw InstaReplyError.networkError("Network connection failed")
            case .maxRetriesExceeded:
                throw InstaReplyError.serverError
            default:
                throw InstaReplyError.unknownError
            }
        }
    }

    // MARK: - Helper Methods

    /// Detects if the code is running in a keyboard extension context
    private func isKeyboardExtension() -> Bool {
        // Check if the bundle identifier contains "keyboard" or "InstaReplyKeyboard"
        guard let bundleId = Bundle.main.bundleIdentifier else {
            return false
        }
        return bundleId.contains("keyboard") || bundleId.contains("InstaReplyKeyboard")
    }
}
