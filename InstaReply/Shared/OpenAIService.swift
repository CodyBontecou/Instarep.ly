//
//  OpenAIService.swift
//  Instarep.ly
//
//  Service for interacting with OpenAI's ChatGPT API
//

import Foundation

class OpenAIService {
    static let shared = OpenAIService()

    private let openAIDirectURL = "https://api.openai.com/v1/chat/completions"

    private let storage = AppGroupStorage.shared

    // Toggle between backend and direct OpenAI calls
    // Set to false to use backend (recommended for production)
    // Set to true to use direct OpenAI calls (requires user's API key)
    private let useDirectOpenAI = false

    // Public property to check if API key is required
    var isAPIKeyRequired: Bool {
        return useDirectOpenAI
    }

    private init() {}

    // MARK: - Generate Reply

    func generateReply(
        for comment: String,
        settings: ReplySettings? = nil
    ) async throws -> String {
        // Use provided settings or get from storage
        let replySettings = settings ?? storage.getSettings()

        let reply: String

        if useDirectOpenAI {
            // Use direct OpenAI API (requires user's API key)
            reply = try await generateReplyDirect(for: comment, settings: replySettings)
        } else {
            // Use backend API (recommended - no API key required)
            reply = try await generateReplyViaBackend(for: comment, settings: replySettings)
        }

        // Save for history
        storage.saveLastReply(reply, for: comment)
        storage.incrementUsageCount()

        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Backend API Call

    private func generateReplyViaBackend(
        for comment: String,
        settings: ReplySettings
    ) async throws -> String {
        // Check if we're in a keyboard extension context and verify Full Access
        // Keyboard extensions cannot make network requests without Full Access
        if isKeyboardExtension() {
            guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
                print("[OpenAI] Cannot make network request: Full Access not enabled")
                throw InstaReplyError.networkError("Full Access is required. Enable in Settings > Keyboard > Keyboards > InstaReply")
            }
        }

        let url = APIConfig.endpoint("/api/generate-reply")

        // Get auth token
        guard let authToken = storage.getAuthToken() else {
            throw InstaReplyError.notAuthenticated
        }

        // Get device ID for rate limiting
        let deviceId = storage.getDeviceID()

        // Create request
        let requestBody = BackendReplyRequest(
            comment: comment,
            deviceId: deviceId,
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

        // Make request
        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.networkError("Invalid response")
        }

        // Handle response
        switch httpResponse.statusCode {
        case 200:
            let backendResponse = try JSONDecoder().decode(BackendReplyResponse.self, from: data)
            return backendResponse.reply

        case 429:
            // Rate limit exceeded
            if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw InstaReplyError.networkError(errorResponse.message ?? "Rate limit exceeded")
            }
            throw InstaReplyError.rateLimitExceeded

        default:
            // Try to decode error response
            if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw InstaReplyError.networkError(errorResponse.message ?? errorResponse.error)
            }
            throw InstaReplyError.networkError("HTTP \(httpResponse.statusCode)")
        }
    }

    // MARK: - Direct OpenAI API Call

    private func generateReplyDirect(
        for comment: String,
        settings: ReplySettings
    ) async throws -> String {
        // Check if we're in a keyboard extension context and verify Full Access
        // Keyboard extensions cannot make network requests without Full Access
        if isKeyboardExtension() {
            guard KeyboardPermissionsChecker.shared.hasFullAccess() else {
                print("[OpenAI] Cannot make network request: Full Access not enabled")
                throw InstaReplyError.networkError("Full Access is required. Enable in Settings > Keyboard > Keyboards > InstaReply")
            }
        }

        // Get API key from shared storage
        guard let apiKey = storage.getAPIKey(), !apiKey.isEmpty else {
            throw InstaReplyError.noAPIKey
        }

        // Build the prompt
        let systemPrompt = buildSystemPrompt(with: settings)
        let userPrompt = buildUserPrompt(for: comment, with: settings)

        // Create request
        let request = OpenAIRequest(
            model: "gpt-4o-mini",
            messages: [
                Message(role: "system", content: systemPrompt),
                Message(role: "user", content: userPrompt)
            ],
            temperature: 0.7,
            maxTokens: settings.maxLength * 2
        )

        // Make API call
        let response = try await makeAPIRequest(request: request, apiKey: apiKey)

        // Extract reply
        guard let reply = response.choices.first?.message.content else {
            throw InstaReplyError.emptyResponse
        }

        return reply
    }

    // MARK: - API Request

    private func makeAPIRequest(
        request: OpenAIRequest,
        apiKey: String
    ) async throws -> OpenAIResponse {
        guard let url = URL(string: openAIDirectURL) else {
            throw InstaReplyError.networkError("Invalid URL")
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")

        // Encode request body
        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            throw InstaReplyError.networkError("Failed to encode request")
        }

        // Make request
        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        // Check response
        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.networkError("Invalid response")
        }

        // Handle different status codes
        switch httpResponse.statusCode {
        case 200:
            // Success - decode response
            do {
                let openAIResponse = try JSONDecoder().decode(OpenAIResponse.self, from: data)
                return openAIResponse
            } catch {
                throw InstaReplyError.decodingError
            }

        case 401:
            throw InstaReplyError.invalidAPIKey

        case 429:
            throw InstaReplyError.rateLimitExceeded

        default:
            // Try to get error message from response
            if let errorMessage = try? JSONDecoder().decode([String: String].self, from: data),
               let message = errorMessage["error"] {
                throw InstaReplyError.networkError(message)
            }
            throw InstaReplyError.networkError("HTTP \(httpResponse.statusCode)")
        }
    }

    // MARK: - Prompt Building

    private func buildSystemPrompt(with settings: ReplySettings) -> String {
        var prompt = """
        You are a helpful assistant for a social media creator. Your job is to generate \
        engaging, authentic replies to comments on their posts.

        Reply Style: \(settings.preset.rawValue)
        """

        // Add the preset's detailed system prompt
        prompt += "\n\n\(settings.preset.systemPrompt)"

        // Add emoji guidance
        prompt += "\n\n"
        if settings.includeEmojis {
            prompt += "- Use emojis naturally when appropriate to enhance your reply\n"
        } else {
            prompt += "- Do not use emojis in your reply\n"
        }

        // Add character limit
        prompt += "- Keep replies under \(settings.maxLength) characters\n"

        // Add custom instructions if provided
        if let customPrompt = settings.customPrompt, !customPrompt.isEmpty {
            prompt += "\nAdditional Custom Instructions:\n\(customPrompt)\n"
        }

        prompt += """

        IMPORTANT:
        - Generate ONLY the reply text, no quotes or explanations
        - Be authentic and human-like
        - Match the energy of the comment
        """

        return prompt
    }

    private func buildUserPrompt(for comment: String, with settings: ReplySettings) -> String {
        return """
        Generate a reply to this comment:

        "\(comment)"

        Reply in the style: \(settings.preset.rawValue), under \(settings.maxLength) characters.
        """
    }

    // MARK: - Validation

    func validateAPIKey(_ apiKey: String) async throws -> Bool {
        let testRequest = OpenAIRequest(
            model: "gpt-4o-mini",
            messages: [Message(role: "user", content: "test")],
            temperature: 0.5,
            maxTokens: 5
        )

        _ = try await makeAPIRequest(request: testRequest, apiKey: apiKey)
        return true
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
