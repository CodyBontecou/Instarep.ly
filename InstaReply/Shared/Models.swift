//
//  Models.swift
//  Instarep.ly
//
//  Shared data models for the app and keyboard extension
//

import Foundation

// MARK: - App Settings

struct ReplySettings: Codable {
    var preset: ReplyPreset
    var maxLength: Int
    var includeEmojis: Bool
    var customPrompt: String? // Premium feature: personalized AI instructions

    // Legacy fields for migration
    var tone: ReplyTone?
    var style: ReplyStyle?

    init(
        preset: ReplyPreset = .friendlyConversational,
        maxLength: Int = 100,
        includeEmojis: Bool = true,
        customPrompt: String? = nil
    ) {
        self.preset = preset
        self.maxLength = maxLength
        self.includeEmojis = includeEmojis
        self.customPrompt = customPrompt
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
            return NSLocalizedString("preset.professional_brief.desc", comment: "")
        case .professionalDetailed:
            return NSLocalizedString("preset.professional_detailed.desc", comment: "")
        case .friendlyConversational:
            return NSLocalizedString("preset.friendly_conversational.desc", comment: "")
        case .friendlyBrief:
            return NSLocalizedString("preset.friendly_brief.desc", comment: "")
        case .enthusiasticEngaging:
            return NSLocalizedString("preset.enthusiastic_engaging.desc", comment: "")
        case .casualWitty:
            return NSLocalizedString("preset.casual_witty.desc", comment: "")
        case .casualBrief:
            return NSLocalizedString("preset.casual_brief.desc", comment: "")
        case .warmSupportive:
            return NSLocalizedString("preset.warm_supportive.desc", comment: "")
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
            return NSLocalizedString("prompt.professional_brief", comment: "")
        case .professionalDetailed:
            return NSLocalizedString("prompt.professional_detailed", comment: "")
        case .friendlyConversational:
            return NSLocalizedString("prompt.friendly_conversational", comment: "")
        case .friendlyBrief:
            return NSLocalizedString("prompt.friendly_brief", comment: "")
        case .enthusiasticEngaging:
            return NSLocalizedString("prompt.enthusiastic_engaging", comment: "")
        case .casualWitty:
            return NSLocalizedString("prompt.casual_witty", comment: "")
        case .casualBrief:
            return NSLocalizedString("prompt.casual_brief", comment: "")
        case .warmSupportive:
            return NSLocalizedString("prompt.warm_supportive", comment: "")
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

// MARK: - LLM Provider Configuration

enum LLMProvider: String, Codable, CaseIterable, Identifiable {
    case appleIntelligence = "apple_intelligence"
    case gemini = "gemini"
    case anthropic = "anthropic"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .appleIntelligence:
            return "Apple Intelligence"
        case .gemini:
            return "Gemini 2.5 Flash"
        case .anthropic:
            return "Claude 3.5 Haiku"
        }
    }

    var description: String {
        switch self {
        case .appleIntelligence:
            return "Apple's on-device language model"
        case .gemini:
            return "Google's fast, efficient model (legacy backend)"
        case .anthropic:
            return "Anthropic's thoughtful Claude model (legacy backend)"
        }
    }

    var isDefault: Bool {
        return FeatureFlags.useOnDeviceAppleIntelligence ? self == .appleIntelligence : self == .gemini
    }
}

// MARK: - Backend API Models

struct BackendReplyRequest: Codable {
    let comment: String
    let deviceId: String
    let language: String? // Language code (e.g., "es", "fr", "en")
    let modelProvider: String? // Optional: "gemini" (default), "openai", "anthropic"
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
    let dailyResetAt: Int // Unix timestamp in milliseconds of next midnight UTC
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

// MARK: - User Profile Model

struct UserProfile: Codable, Identifiable, Equatable {
    let id: String
    let userId: String
    let name: String
    var isDefault: Bool
    var preset: ReplyPreset
    var maxLength: Int
    var includeEmojis: Bool
    var customPrompt: String?
    var language: String?
    var modelProvider: String? // Optional: Advanced setting for per-profile model selection
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case name
        case isDefault = "is_default"
        case preset
        case maxLength = "max_length"
        case includeEmojis = "include_emojis"
        case customPrompt = "custom_prompt"
        case language
        case modelProvider = "model_provider"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(
        id: String = UUID().uuidString,
        userId: String,
        name: String,
        isDefault: Bool = false,
        preset: ReplyPreset = .friendlyConversational,
        maxLength: Int = 100,
        includeEmojis: Bool = true,
        customPrompt: String? = nil,
        language: String? = "en",
        modelProvider: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.userId = userId
        self.name = name
        self.isDefault = isDefault
        self.preset = preset
        self.maxLength = maxLength
        self.includeEmojis = includeEmojis
        self.customPrompt = customPrompt
        self.language = language
        self.modelProvider = modelProvider
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        userId = try container.decode(String.self, forKey: .userId)
        name = try container.decode(String.self, forKey: .name)
        isDefault = try container.decode(Bool.self, forKey: .isDefault)
        maxLength = try container.decode(Int.self, forKey: .maxLength)
        includeEmojis = try container.decode(Bool.self, forKey: .includeEmojis)
        customPrompt = try? container.decode(String.self, forKey: .customPrompt)
        language = try? container.decode(String.self, forKey: .language)
        modelProvider = try? container.decode(String.self, forKey: .modelProvider)

        // Decode preset from string
        let presetString = try container.decode(String.self, forKey: .preset)
        preset = ReplyPreset(rawValue: presetString) ?? .friendlyConversational

        // Decode dates from ISO8601 strings
        let dateFormatter = ISO8601DateFormatter()
        if let createdAtString = try? container.decode(String.self, forKey: .createdAt),
           let date = dateFormatter.date(from: createdAtString) {
            createdAt = date
        } else {
            createdAt = Date()
        }

        if let updatedAtString = try? container.decode(String.self, forKey: .updatedAt),
           let date = dateFormatter.date(from: updatedAtString) {
            updatedAt = date
        } else {
            updatedAt = Date()
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(userId, forKey: .userId)
        try container.encode(name, forKey: .name)
        try container.encode(isDefault, forKey: .isDefault)
        try container.encode(preset.rawValue, forKey: .preset)
        try container.encode(maxLength, forKey: .maxLength)
        try container.encode(includeEmojis, forKey: .includeEmojis)
        try container.encodeIfPresent(customPrompt, forKey: .customPrompt)
        try container.encodeIfPresent(language, forKey: .language)
        try container.encodeIfPresent(modelProvider, forKey: .modelProvider)

        // Encode dates as ISO8601 strings
        let dateFormatter = ISO8601DateFormatter()
        try container.encode(dateFormatter.string(from: createdAt), forKey: .createdAt)
        try container.encode(dateFormatter.string(from: updatedAt), forKey: .updatedAt)
    }

    /// Convert profile to ReplySettings
    func toReplySettings() -> ReplySettings {
        return ReplySettings(
            preset: preset,
            maxLength: maxLength,
            includeEmojis: includeEmojis,
            customPrompt: customPrompt
        )
    }
}

struct ProfilesResponse: Codable {
    let profiles: [UserProfile]
}

struct ProfileResponse: Codable {
    let profile: UserProfile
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
    case notAuthenticated
    case networkError(String)
    case emptyResponse
    case rateLimitExceeded(retryAfter: Int?)
    case insufficientCredits(message: String?)
    case serverError
    case emailVerificationRequired(String)
    case appleIntelligenceUnavailable(String)
    case appleIntelligenceGenerationFailed(String)
    case unknownError

    var errorDescription: String? {
        switch self {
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
        case .insufficientCredits(let message):
            return message ?? "You have 0 credits remaining. Free credits reset at midnight UTC."
        case .serverError:
            return "Service temporarily unavailable. Try again later."
        case .emailVerificationRequired(let message):
            return message
        case .appleIntelligenceUnavailable(let message):
            return message
        case .appleIntelligenceGenerationFailed(let message):
            return message
        case .unknownError:
            return "Something went wrong. Please try again later."
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .notAuthenticated:
            return "Open the main app and sign in to your account."
        case .networkError:
            return "Check your internet connection and try again."
        case .emptyResponse:
            return "The AI didn't generate a response. Try rephrasing or try again."
        case .rateLimitExceeded:
            return "Wait a moment before generating more replies."
        case .insufficientCredits:
            return "Open the main app to purchase credits or wait for your free credits to reset."
        case .serverError:
            return "Our service is experiencing issues. Please try again shortly."
        case .appleIntelligenceUnavailable:
            return "Use an Apple Intelligence-capable device, enable Apple Intelligence in Settings, and wait for the model to finish downloading."
        case .appleIntelligenceGenerationFailed:
            return "Try shortening or rephrasing the copied comment."
        default:
            return nil
        }
    }
}
