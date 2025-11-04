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
    let maxTokens: Int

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
    let id: String?
    let object: String?
    let created: Int?
    let model: String?
    let choices: [Choice]
    let usage: Usage?
}

struct Choice: Codable {
    let index: Int?
    let message: Message
    let finishReason: String?

    enum CodingKeys: String, CodingKey {
        case index, message
        case finishReason = "finish_reason"
    }
}

struct Usage: Codable {
    let promptTokens: Int?
    let completionTokens: Int?
    let totalTokens: Int?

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
    var autoGenerateOnPaste: Bool

    init(
        tone: ReplyTone = .friendly,
        style: ReplyStyle = .casual,
        maxLength: Int = 100,
        includeEmojis: Bool = true,
        customPrompt: String? = nil,
        autoGenerateOnPaste: Bool = true
    ) {
        self.tone = tone
        self.style = style
        self.maxLength = maxLength
        self.includeEmojis = includeEmojis
        self.customPrompt = customPrompt
        self.autoGenerateOnPaste = autoGenerateOnPaste
    }
}

enum ReplyTone: String, Codable, CaseIterable {
    case friendly = "Friendly"
    case professional = "Professional"
    case enthusiastic = "Enthusiastic"
    case casual = "Casual"
    case witty = "Witty"

    var description: String {
        switch self {
        case .friendly: return "Warm and approachable"
        case .professional: return "Polished and respectful"
        case .enthusiastic: return "Energetic and excited"
        case .casual: return "Relaxed and informal"
        case .witty: return "Clever and humorous"
        }
    }
}

enum ReplyStyle: String, Codable, CaseIterable {
    case casual = "Casual"
    case formal = "Formal"
    case conversational = "Conversational"
    case brief = "Brief"
    case detailed = "Detailed"

    var description: String {
        switch self {
        case .casual: return "Informal and relaxed"
        case .formal: return "Structured and proper"
        case .conversational: return "Natural dialogue style"
        case .brief: return "Short and to the point"
        case .detailed: return "Thorough and comprehensive"
        }
    }
}

// MARK: - Backend API Models

struct BackendReplyRequest: Codable {
    let comment: String
    let deviceId: String
    let settings: BackendSettings?

    struct BackendSettings: Codable {
        let tone: String?
        let style: String?
        let maxLength: Int?
        let includeEmojis: Bool?
        let customPrompt: String?
    }
}

struct BackendReplyResponse: Codable {
    let reply: String
    let usage: BackendUsage?

    struct BackendUsage: Codable {
        let promptTokens: Int?
        let completionTokens: Int?
        let totalTokens: Int?
    }
}

struct BackendErrorResponse: Codable {
    let error: String
    let message: String?
    let retryAfter: Int?
}

// MARK: - User Stats Model

struct UserUsageStats: Codable {
    let usageCount: Int
    let usageLimit: Int
    let remainingRequests: Int
    let resetAt: Int // Unix timestamp
    let tier: String // "free", "pro", etc.
    
    init(usageCount: Int = 0, usageLimit: Int = 50, tier: String = "free", resetAt: Int = 0) {
        self.usageCount = usageCount
        self.usageLimit = usageLimit
        self.remainingRequests = max(0, usageLimit - usageCount)
        self.tier = tier
        self.resetAt = resetAt
    }
}

// MARK: - Authentication Models

struct AuthResponse: Codable {
    let token: String
    let user: AuthUser
}

struct AuthUser: Codable {
    let id: String
    let email: String?
    let name: String?
}

// MARK: - Error Types

enum InstaReplyError: LocalizedError {
    case noAPIKey
    case invalidAPIKey
    case notAuthenticated
    case networkError(String)
    case decodingError
    case emptyResponse
    case rateLimitExceeded
    case unknownError

    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "Please add your OpenAI API key in the main app settings."
        case .invalidAPIKey:
            return "The API key is invalid. Please check your key in settings."
        case .notAuthenticated:
            return "Please sign in to use Instarep.ly"
        case .networkError(let message):
            return "Network error: \(message)"
        case .decodingError:
            return "Failed to process the response. Please try again."
        case .emptyResponse:
            return "Received empty response from OpenAI."
        case .rateLimitExceeded:
            return "Rate limit exceeded. Please try again in a moment."
        case .unknownError:
            return "An unknown error occurred. Please try again."
        }
    }
}
