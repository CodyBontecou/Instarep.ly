//
//  LLMService.swift
//  Instarep.ly
//
//  Service for interacting with local Apple Intelligence or legacy backend LLM providers
//

import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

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
                  let cachedProfiles = await storage.getCachedProfiles(maxAge: FeatureFlags.useOnDeviceAppleIntelligence ? .greatestFiniteMagnitude : 300),
                  let activeProfile = cachedProfiles.first(where: { $0.id == activeProfileId }) {
            // Use active profile settings
            replySettings = activeProfile.toReplySettings()
            profileLanguage = activeProfile.language
            modelProvider = activeProfile.modelProvider ?? storage.getSelectedModelProvider()
            let defaultModelName = FeatureFlags.useOnDeviceAppleIntelligence ? "Apple Intelligence" : "default (Gemini)"
            print("✅ Using active profile: \(activeProfile.name) with language: \(profileLanguage ?? "default"), model: \(modelProvider ?? defaultModelName)")
        } else {
            // Fallback to stored settings
            replySettings = storage.getSettings()
            profileLanguage = nil
            modelProvider = storage.getSelectedModelProvider()
            print("⚠️ No active profile, using stored settings")
        }

        let reply: String

        if FeatureFlags.useOnDeviceAppleIntelligence {
            reply = try await generateReplyOnDevice(
                for: comment,
                settings: replySettings,
                profileLanguage: profileLanguage
            )
        } else {
            // Use backend API
            reply = try await generateReplyViaBackend(
                for: comment,
                settings: replySettings,
                profileLanguage: profileLanguage,
                modelProvider: modelProvider
            )
        }

        // Save for history
        storage.saveLastReply(reply, for: comment)
        storage.incrementUsageCount()

        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - On-device Apple Intelligence

    private func generateReplyOnDevice(
        for comment: String,
        settings: ReplySettings,
        profileLanguage: String? = nil
    ) async throws -> String {
        let trimmedComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedComment.isEmpty else {
            throw InstaReplyError.emptyResponse
        }

#if canImport(FoundationModels)
        return try await generateReplyWithFoundationModels(
            for: trimmedComment,
            settings: settings,
            profileLanguage: profileLanguage
        )
#else
        throw InstaReplyError.appleIntelligenceUnavailable("Apple Intelligence is not available in this build of Instarep.ly.")
#endif
    }

#if canImport(FoundationModels)
    private func generateReplyWithFoundationModels(
        for comment: String,
        settings: ReplySettings,
        profileLanguage: String? = nil
    ) async throws -> String {
        let model = SystemLanguageModel(
            useCase: .general,
            guardrails: .permissiveContentTransformations
        )

        switch model.availability {
        case .available:
            break
        case .unavailable(let reason):
            throw InstaReplyError.appleIntelligenceUnavailable(appleIntelligenceUnavailableMessage(for: reason))
        }

        let systemPrompt = buildOnDeviceSystemPrompt(settings: settings, profileLanguage: profileLanguage)
        let session = LanguageModelSession(model: model, instructions: systemPrompt)
        let options = GenerationOptions(
            temperature: 0.8,
            maximumResponseTokens: maximumResponseTokens(for: settings.maxLength)
        )

        do {
            let response = try await session.respond(
                to: "Generate a reply to this comment:\n\"\"\"\(comment)\"\"\"",
                options: options
            )

            let reply = cleanGeneratedReply(response.content)
            guard !reply.isEmpty else {
                throw InstaReplyError.emptyResponse
            }
            return reply
        } catch let error as LanguageModelSession.GenerationError {
            throw mapFoundationModelsError(error)
        } catch let error as InstaReplyError {
            throw error
        } catch {
            print("[LLM] Apple Intelligence generation failed: \(error)")
            throw InstaReplyError.appleIntelligenceGenerationFailed("Apple Intelligence couldn't generate a reply. Please try again.")
        }
    }

    private func mapFoundationModelsError(_ error: LanguageModelSession.GenerationError) -> InstaReplyError {
        switch error {
        case .assetsUnavailable:
            return .appleIntelligenceUnavailable("Apple Intelligence is still preparing its on-device model. Try again after the model finishes downloading.")
        case .unsupportedLanguageOrLocale:
            return .appleIntelligenceUnavailable("Apple Intelligence doesn't support this language or locale for reply generation yet.")
        case .rateLimited:
            return .rateLimitExceeded(retryAfter: nil)
        case .guardrailViolation, .refusal:
            return .appleIntelligenceGenerationFailed("Apple Intelligence couldn't generate a reply for this comment. Try editing the copied text.")
        case .exceededContextWindowSize:
            return .appleIntelligenceGenerationFailed("This comment is too long for on-device generation. Try copying a shorter section.")
        case .concurrentRequests:
            return .appleIntelligenceGenerationFailed("Apple Intelligence is already generating a reply. Please wait a moment.")
        default:
            return .appleIntelligenceGenerationFailed("Apple Intelligence couldn't generate a reply. Please try again.")
        }
    }

    private func appleIntelligenceUnavailableMessage(for reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible:
            return "This device doesn't support Apple Intelligence on-device replies."
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence is turned off. Enable it in Settings to generate replies on device."
        case .modelNotReady:
            return "Apple Intelligence is still downloading or preparing its on-device model. Try again later."
        @unknown default:
            return "Apple Intelligence isn't available on this device right now."
        }
    }
#endif

    private func buildOnDeviceSystemPrompt(settings: ReplySettings, profileLanguage: String?) -> String {
        let languageName = languageName(for: profileLanguage)

        var prompt = """
        You are an assistant inside Instarep.ly, an iOS keyboard for social media creators. Generate authentic, engaging replies to comments.

        IMPORTANT: Generate the entire reply in \(languageName).

        Reply Style: \(settings.preset.rawValue)
        \(settings.preset.systemPrompt)

        Keep the reply under \(settings.maxLength) characters.
        """

        if let customPrompt = settings.customPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !customPrompt.isEmpty {
            prompt += "\nCustom instructions: \(customPrompt)\n"
        }

        prompt += settings.includeEmojis
            ? "\nYou may include appropriate emojis."
            : "\nDo not use emojis."

        prompt += "\n\nGenerate only the reply text. Do not include quotes, labels, markdown, or explanations."
        return prompt
    }

    private func languageName(for languageCode: String?) -> String {
        if let languageCode, !languageCode.isEmpty {
            return AppLanguage.fromSystemCode(languageCode).englishName
        }

        if let savedLanguage = storage.getSelectedLanguage(),
           let language = AppLanguage(rawValue: savedLanguage) {
            return language.englishName
        }

        return "English"
    }

    private func maximumResponseTokens(for maxLength: Int) -> Int {
        // Rough character/token estimate with enough slack for non-Latin languages.
        min(max(64, maxLength / 2), 512)
    }

    private func cleanGeneratedReply(_ rawReply: String) -> String {
        var reply = rawReply.trimmingCharacters(in: .whitespacesAndNewlines)

        let quotePairs: [(Character, Character)] = [
            ("\"", "\""),
            ("“", "”"),
            ("‘", "’")
        ]

        for (opening, closing) in quotePairs {
            if reply.first == opening, reply.last == closing, reply.count >= 2 {
                reply.removeFirst()
                reply.removeLast()
                reply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        return reply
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
