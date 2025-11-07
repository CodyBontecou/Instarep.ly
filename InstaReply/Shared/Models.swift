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
    var preset: ReplyPreset
    var maxLength: Int
    var includeEmojis: Bool
    var customPrompt: String? // Premium feature: personalized AI instructions
    var autoGenerateOnPaste: Bool
    var replaceEntireInputOnRegenerate: Bool

    // Legacy fields for migration
    var tone: ReplyTone?
    var style: ReplyStyle?

    init(
        preset: ReplyPreset = .friendlyConversational,
        maxLength: Int = 100,
        includeEmojis: Bool = true,
        customPrompt: String? = nil,
        autoGenerateOnPaste: Bool = true,
        replaceEntireInputOnRegenerate: Bool = true
    ) {
        self.preset = preset
        self.maxLength = maxLength
        self.includeEmojis = includeEmojis
        self.customPrompt = customPrompt
        self.autoGenerateOnPaste = autoGenerateOnPaste
        self.replaceEntireInputOnRegenerate = replaceEntireInputOnRegenerate
        self.tone = nil
        self.style = nil
    }

    // Get max length based on credit balance
    func getMaxLength(hasPurchasedCredits: Bool) -> Int {
        if hasPurchasedCredits {
            return min(maxLength, 2000) // Paid users: up to 2000 chars
        } else {
            return min(maxLength, 280) // Free users: up to 280 chars
        }
    }

    // Check if custom prompt is available (only for users who have purchased credits)
    func canUseCustomPrompt(hasPurchasedCredits: Bool) -> Bool {
        return hasPurchasedCredits
    }
}

enum ReplyPreset: String, Codable, CaseIterable {
    case professionalBrief = "Professional & Brief"
    case professionalDetailed = "Professional & Detailed"
    case friendlyConversational = "Friendly & Conversational"
    case friendlyBrief = "Friendly & Quick"
    case enthusiasticEngaging = "Enthusiastic & Engaging"
    case casualWitty = "Casual & Witty"
    case casualBrief = "Casual & Quick"
    case warmSupportive = "Warm & Supportive"

    var description: String {
        switch self {
        case .professionalBrief:
            return "Polished and concise for business interactions"
        case .professionalDetailed:
            return "Thorough and articulate for professional discussions"
        case .friendlyConversational:
            return "Warm and natural, like chatting with a friend"
        case .friendlyBrief:
            return "Warm but quick, perfect for fast engagement"
        case .enthusiasticEngaging:
            return "Energetic and detailed, showing genuine excitement"
        case .casualWitty:
            return "Relaxed with clever humor and personality"
        case .casualBrief:
            return "Laid-back and to the point"
        case .warmSupportive:
            return "Empathetic and encouraging, showing care"
        }
    }

    var icon: String {
        switch self {
        case .professionalBrief:
            return "briefcase"
        case .professionalDetailed:
            return "doc.text"
        case .friendlyConversational:
            return "bubble.left.and.bubble.right"
        case .friendlyBrief:
            return "hand.wave"
        case .enthusiasticEngaging:
            return "star.fill"
        case .casualWitty:
            return "face.smiling"
        case .casualBrief:
            return "message"
        case .warmSupportive:
            return "heart"
        }
    }

    var systemPrompt: String {
        switch self {
        case .professionalBrief:
            return """
            Write professional, concise replies that respect the reader's time. Be polished and courteous. \
            Get straight to the point while maintaining warmth. Use clear, direct language. \
            Acknowledge the comment thoughtfully but keep your response succinct and actionable.
            """
        case .professionalDetailed:
            return """
            Write thorough, articulate replies that demonstrate expertise and care. Be professional yet approachable. \
            Provide comprehensive responses that address all aspects of the comment. Use well-structured language. \
            Show thoughtfulness through detailed acknowledgment and meaningful engagement.
            """
        case .friendlyConversational:
            return """
            Write as if you're chatting naturally with a friend. Be warm, genuine, and personable. \
            Use conversational language and show authentic interest in what they said. \
            Keep it natural and flowing, like you're continuing a real conversation. Build connection through relatability.
            """
        case .friendlyBrief:
            return """
            Write quick, friendly responses that feel personal despite being brief. Be warm but efficient. \
            Get to the heart of your reply quickly while maintaining a personable tone. \
            Show appreciation and connection in a few well-chosen words.
            """
        case .enthusiasticEngaging:
            return """
            Write with genuine excitement and energy that's infectious. Show authentic enthusiasm for their comment. \
            Be detailed in expressing your appreciation and engagement. Use energetic language that conveys passion. \
            Make them feel heard and valued through your spirited response.
            """
        case .casualWitty:
            return """
            Write with personality, clever humor, and a relaxed vibe. Be playful but genuine. \
            Add wit and charm when appropriate, but always be authentic. Keep it light and fun. \
            Show personality through creative, smart responses that make them smile.
            """
        case .casualBrief:
            return """
            Write short, laid-back responses that feel effortless. Be relaxed and to the point. \
            Keep it simple and genuine without overthinking. Use casual language that feels natural. \
            Acknowledge their comment in a chill, straightforward way.
            """
        case .warmSupportive:
            return """
            Write with empathy, encouragement, and genuine care. Show that you truly see and appreciate them. \
            Be nurturing and supportive in your tone. Acknowledge emotions and build them up. \
            Make them feel valued, heard, and supported through compassionate engagement.
            """
        }
    }
}

// MARK: - Legacy Enums (kept for migration)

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
        let preset: String?
        let maxLength: Int?
        let includeEmojis: Bool?
        let customPrompt: String?

        // Legacy fields for backward compatibility
        let tone: String?
        let style: String?

        init(preset: String? = nil, maxLength: Int? = nil, includeEmojis: Bool? = nil, customPrompt: String? = nil, tone: String? = nil, style: String? = nil) {
            self.preset = preset
            self.maxLength = maxLength
            self.includeEmojis = includeEmojis
            self.customPrompt = customPrompt
            self.tone = tone
            self.style = style
        }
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
    let creditBalance: Int // Total purchased credits (never expires)
    let dailyFreeUsed: Int // Used from today's 3 free credits
    let dailyFreeLimit: Int // Always 3 for free users
    let dailyResetAt: Int // Unix timestamp of next midnight UTC
    let totalUsedToday: Int // Total credits used today (free + paid)

    // Custom coding keys to support both camelCase and snake_case
    enum CodingKeys: String, CodingKey {
        case creditBalance = "creditBalance"
        case dailyFreeUsed = "dailyFreeUsed"
        case dailyFreeLimit = "dailyFreeLimit"
        case dailyResetAt = "dailyResetAt"
        case totalUsedToday = "totalUsedToday"

        // Alternative snake_case keys
        case creditBalanceSnake = "credit_balance"
        case dailyFreeUsedSnake = "daily_free_used"
        case dailyFreeLimitSnake = "daily_free_limit"
        case dailyResetAtSnake = "daily_reset_at"
        case totalUsedTodaySnake = "total_used_today"
    }

    /// Computed property: total credits available (includes today's free credits)
    var totalCreditsAvailable: Int {
        let freeRemaining = max(0, dailyFreeLimit - dailyFreeUsed)
        return creditBalance + freeRemaining
    }

    /// Computed property: remaining free credits for today
    var dailyFreeRemaining: Int {
        return max(0, dailyFreeLimit - dailyFreeUsed)
    }

    init(
        creditBalance: Int = 0,
        dailyFreeUsed: Int = 0,
        dailyFreeLimit: Int = 3,
        dailyResetAt: Int = 0,
        totalUsedToday: Int = 0
    ) {
        self.creditBalance = creditBalance
        self.dailyFreeUsed = dailyFreeUsed
        self.dailyFreeLimit = dailyFreeLimit
        self.dailyResetAt = dailyResetAt
        self.totalUsedToday = totalUsedToday
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Try camelCase first, then snake_case, with logging for debugging
        if let value = try? container.decode(Int.self, forKey: .creditBalance) {
            creditBalance = value
        } else if let value = try? container.decode(Int.self, forKey: .creditBalanceSnake) {
            creditBalance = value
        } else {
            print("⚠️ UserUsageStats: creditBalance not found in response, using default")
            creditBalance = 0
        }

        if let value = try? container.decode(Int.self, forKey: .dailyFreeUsed) {
            dailyFreeUsed = value
        } else if let value = try? container.decode(Int.self, forKey: .dailyFreeUsedSnake) {
            dailyFreeUsed = value
        } else {
            print("⚠️ UserUsageStats: dailyFreeUsed not found in response, using default")
            dailyFreeUsed = 0
        }

        if let value = try? container.decode(Int.self, forKey: .dailyFreeLimit) {
            dailyFreeLimit = value
        } else if let value = try? container.decode(Int.self, forKey: .dailyFreeLimitSnake) {
            dailyFreeLimit = value
        } else {
            print("⚠️ UserUsageStats: dailyFreeLimit not found in response, using default")
            dailyFreeLimit = 3
        }

        if let value = try? container.decode(Int.self, forKey: .dailyResetAt) {
            dailyResetAt = value
        } else if let value = try? container.decode(Int.self, forKey: .dailyResetAtSnake) {
            dailyResetAt = value
        } else {
            print("⚠️ UserUsageStats: dailyResetAt not found in response, using default")
            dailyResetAt = 0
        }

        if let value = try? container.decode(Int.self, forKey: .totalUsedToday) {
            totalUsedToday = value
        } else if let value = try? container.decode(Int.self, forKey: .totalUsedTodaySnake) {
            totalUsedToday = value
        } else {
            print("⚠️ UserUsageStats: totalUsedToday not found in response, using default")
            totalUsedToday = 0
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(creditBalance, forKey: .creditBalance)
        try container.encode(dailyFreeUsed, forKey: .dailyFreeUsed)
        try container.encode(dailyFreeLimit, forKey: .dailyFreeLimit)
        try container.encode(dailyResetAt, forKey: .dailyResetAt)
        try container.encode(totalUsedToday, forKey: .totalUsedToday)
    }
}

// MARK: - Authentication Models

struct AuthResponse: Codable {
    let token: String
    let refreshToken: String?
    let expiresIn: Int?
    let user: AuthUser

    var expirationDate: Date? {
        guard let expiresIn = expiresIn else { return nil }
        // Subtract 5 minutes (300 seconds) as a buffer to refresh before actual expiration
        return Date().addingTimeInterval(TimeInterval(expiresIn - 300))
    }

    enum CodingKeys: String, CodingKey {
        case token
        case accessToken
        case refreshToken
        case expiresIn
        case user
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Try to decode 'accessToken' first (new format), fallback to 'token' (old format)
        if let accessToken = try? container.decode(String.self, forKey: .accessToken) {
            self.token = accessToken
        } else {
            self.token = try container.decode(String.self, forKey: .token)
        }

        // Try to decode refreshToken and expiresIn (optional for backward compatibility)
        self.refreshToken = try? container.decode(String.self, forKey: .refreshToken)
        self.expiresIn = try? container.decode(Int.self, forKey: .expiresIn)

        self.user = try container.decode(AuthUser.self, forKey: .user)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(token, forKey: .token)
        try container.encodeIfPresent(refreshToken, forKey: .refreshToken)
        try container.encodeIfPresent(expiresIn, forKey: .expiresIn)
        try container.encode(user, forKey: .user)
    }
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
    case emptyResponse
    case rateLimitExceeded(retryAfter: Int?)
    case serverError
    case consentRequired
    case emailVerificationRequired(String)
    case unknownError

    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "API key not configured. Please add it in Settings."
        case .invalidAPIKey:
            return "Invalid API key. Please check your settings."
        case .notAuthenticated:
            return "Please sign in to continue using Instarep.ly."
        case .networkError:
            return "Network error. Check your internet connection."
        case .emptyResponse:
            return "No reply generated. Please try again."
        case .rateLimitExceeded(let seconds):
            if let seconds = seconds {
                return "Too many requests. Try again in \(seconds) seconds."
            }
            return "Too many requests. Please try again in a moment."
        case .serverError:
            return "Service temporarily unavailable. Try again later."
        case .consentRequired:
            return "AI generation requires consent. Enable in Settings > Privacy."
        case .emailVerificationRequired(let message):
            return message
        case .unknownError:
            return "Something went wrong. Please try again later."
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .noAPIKey:
            return "Open the main app and add your OpenAI API key in Settings."
        case .invalidAPIKey:
            return "Check that your API key is correct in Settings."
        case .notAuthenticated:
            return "Open the main app and sign in to your account."
        case .networkError:
            return "Check your internet connection and try again."
        case .emptyResponse:
            return "The AI didn't generate a response. Try rephrasing or try again."
        case .rateLimitExceeded:
            return "Wait a moment before generating more replies."
        case .serverError:
            return "Our service is experiencing issues. Please try again shortly."
        default:
            return nil
        }
    }
}
