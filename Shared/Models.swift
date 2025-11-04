//
//  Models.swift
//  Instarep.ly
//
//  Shared data models for the app and keyboard extension
//

import Foundation

// MARK: - OpenAI API Models

struct OpenAIRequest: Codable {
    let model: String
    let messages: [Message]
    let temperature: Double
    let maxTokens: Int?

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case temperature
        case maxTokens = "max_tokens"
    }
}

struct Message: Codable {
    let role: String
    let content: String
}

struct OpenAIResponse: Codable {
    let id: String
    let choices: [Choice]
    let usage: Usage?
}

struct Choice: Codable {
    let message: Message
    let finishReason: String?

    enum CodingKeys: String, CodingKey {
        case message
        case finishReason = "finish_reason"
    }
}

struct Usage: Codable {
    let promptTokens: Int
    let completionTokens: Int
    let totalTokens: Int

    enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
    }
}

// MARK: - App Settings

struct ReplySettings: Codable {
    var tone: ReplyTone
    var style: ReplyStyle
    var maxLength: Int
    var includeEmojis: Bool
    var customPrompt: String?

    init(
        tone: ReplyTone = .friendly,
        style: ReplyStyle = .casual,
        maxLength: Int = 150,
        includeEmojis: Bool = true,
        customPrompt: String? = nil
    ) {
        self.tone = tone
        self.style = style
        self.maxLength = maxLength
        self.includeEmojis = includeEmojis
        self.customPrompt = customPrompt
    }
}

enum ReplyTone: String, Codable, CaseIterable {
    case friendly = "Friendly"
    case professional = "Professional"
    case enthusiastic = "Enthusiastic"
    case witty = "Witty"
    case grateful = "Grateful"

    var description: String {
        switch self {
        case .friendly: return "Warm and approachable"
        case .professional: return "Polite and business-like"
        case .enthusiastic: return "Excited and energetic"
        case .witty: return "Clever and humorous"
        case .grateful: return "Thankful and appreciative"
        }
    }
}

enum ReplyStyle: String, Codable, CaseIterable {
    case casual = "Casual"
    case formal = "Formal"
    case brief = "Brief"
    case detailed = "Detailed"

    var description: String {
        switch self {
        case .casual: return "Conversational and relaxed"
        case .formal: return "Structured and proper"
        case .brief: return "Short and to the point"
        case .detailed: return "Comprehensive and thorough"
        }
    }
}

// MARK: - Error Types

enum InstaReplyError: LocalizedError {
    case noAPIKey
    case invalidAPIKey
    case networkError(String)
    case decodingError
    case emptyResponse
    case rateLimitExceeded

    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "No API key configured. Please add your OpenAI API key in the main app."
        case .invalidAPIKey:
            return "Invalid API key. Please check your OpenAI API key."
        case .networkError(let message):
            return "Network error: \(message)"
        case .decodingError:
            return "Failed to process the response."
        case .emptyResponse:
            return "Received empty response from API."
        case .rateLimitExceeded:
            return "Rate limit exceeded. Please try again later."
        }
    }
}
