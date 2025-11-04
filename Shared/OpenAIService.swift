//
//  OpenAIService.swift
//  Instarep.ly
//
//  Service for interacting with OpenAI's ChatGPT API
//

import Foundation

class OpenAIService {
    static let shared = OpenAIService()

    private let baseURL = "https://api.openai.com/v1/chat/completions"
    private let storage = AppGroupStorage.shared

    private init() {}

    // MARK: - Generate Reply

    func generateReply(
        for comment: String,
        settings: ReplySettings? = nil
    ) async throws -> String {
        // Get API key from shared storage
        guard let apiKey = storage.getAPIKey(), !apiKey.isEmpty else {
            throw InstaReplyError.noAPIKey
        }

        // Use provided settings or get from storage
        let replySettings = settings ?? storage.getSettings()

        // Build the prompt
        let systemPrompt = buildSystemPrompt(with: replySettings)
        let userPrompt = buildUserPrompt(for: comment, with: replySettings)

        // Create request
        let request = OpenAIRequest(
            model: "gpt-4o-mini", // Using cost-effective model
            messages: [
                Message(role: "system", content: systemPrompt),
                Message(role: "user", content: userPrompt)
            ],
            temperature: 0.7,
            maxTokens: replySettings.maxLength * 2 // Rough token estimate
        )

        // Make API call
        let response = try await makeAPIRequest(request: request, apiKey: apiKey)

        // Extract reply
        guard let reply = response.choices.first?.message.content else {
            throw InstaReplyError.emptyResponse
        }

        // Save for history
        storage.saveLastReply(reply, for: comment)
        storage.incrementUsageCount()

        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - API Request

    private func makeAPIRequest(
        request: OpenAIRequest,
        apiKey: String
    ) async throws -> OpenAIResponse {
        guard let url = URL(string: baseURL) else {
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

        Reply Guidelines:
        - Tone: \(settings.tone.rawValue) - \(settings.tone.description)
        - Style: \(settings.style.rawValue) - \(settings.style.description)
        - Keep replies under \(settings.maxLength) characters
        """

        if settings.includeEmojis {
            prompt += "\n- Use emojis naturally when appropriate"
        } else {
            prompt += "\n- Do not use emojis"
        }

        if let customPrompt = settings.customPrompt, !customPrompt.isEmpty {
            prompt += "\n\nAdditional Instructions:\n\(customPrompt)"
        }

        prompt += """

        \nIMPORTANT:
        - Generate ONLY the reply text, no quotes or explanations
        - Be authentic and human-like
        - Match the energy of the comment
        - Keep it conversational
        """

        return prompt
    }

    private func buildUserPrompt(for comment: String, with settings: ReplySettings) -> String {
        return """
        Generate a reply to this comment:

        "\(comment)"

        Remember to keep it \(settings.tone.rawValue.lowercased()) and \(settings.style.rawValue.lowercased()), \
        under \(settings.maxLength) characters.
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
}
