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
    var customPrompt: String?

    // Legacy fields for migration from the old tone/style settings.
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

// MARK: - Legacy Enums (kept for settings migration)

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

// MARK: - Local Reply Profile Model

struct UserProfile: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    var isDefault: Bool
    var preset: ReplyPreset
    var maxLength: Int
    var includeEmojis: Bool
    var customPrompt: String?
    var language: String?
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case isDefault = "is_default"
        case preset
        case maxLength = "max_length"
        case includeEmojis = "include_emojis"
        case customPrompt = "custom_prompt"
        case language
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        isDefault: Bool = false,
        preset: ReplyPreset = .friendlyConversational,
        maxLength: Int = 100,
        includeEmojis: Bool = true,
        customPrompt: String? = nil,
        language: String? = "en",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.preset = preset
        self.maxLength = maxLength
        self.includeEmojis = includeEmojis
        self.customPrompt = customPrompt
        self.language = language
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        isDefault = try container.decode(Bool.self, forKey: .isDefault)
        maxLength = try container.decode(Int.self, forKey: .maxLength)
        includeEmojis = try container.decode(Bool.self, forKey: .includeEmojis)
        customPrompt = try? container.decode(String.self, forKey: .customPrompt)
        language = try? container.decode(String.self, forKey: .language)

        let presetString = try container.decode(String.self, forKey: .preset)
        preset = ReplyPreset(rawValue: presetString) ?? .friendlyConversational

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
        try container.encode(name, forKey: .name)
        try container.encode(isDefault, forKey: .isDefault)
        try container.encode(preset.rawValue, forKey: .preset)
        try container.encode(maxLength, forKey: .maxLength)
        try container.encode(includeEmojis, forKey: .includeEmojis)
        try container.encodeIfPresent(customPrompt, forKey: .customPrompt)
        try container.encodeIfPresent(language, forKey: .language)

        let dateFormatter = ISO8601DateFormatter()
        try container.encode(dateFormatter.string(from: createdAt), forKey: .createdAt)
        try container.encode(dateFormatter.string(from: updatedAt), forKey: .updatedAt)
    }

    /// Convert profile to reply-generation settings.
    func toReplySettings() -> ReplySettings {
        return ReplySettings(
            preset: preset,
            maxLength: maxLength,
            includeEmojis: includeEmojis,
            customPrompt: customPrompt
        )
    }
}

// MARK: - Error Types

enum InstaReplyError: LocalizedError {
    case emptyResponse
    case rateLimitExceeded(retryAfter: Int?)
    case appleIntelligenceUnavailable(String)
    case appleIntelligenceGenerationFailed(String)
    case freeGenerationLimitReached(limit: Int)
    case purchaseStateUnavailable(String)
    case unknownError

    var errorDescription: String? {
        switch self {
        case .emptyResponse:
            return "No reply generated. Please try again."
        case .rateLimitExceeded(let seconds):
            if let seconds = seconds {
                return "Too many requests. Try again in \(seconds) seconds."
            }
            return "Too many requests. Please try again in a moment."
        case .appleIntelligenceUnavailable(let message):
            return message
        case .appleIntelligenceGenerationFailed(let message):
            return message
        case .freeGenerationLimitReached(let limit):
            return "You've used your \(limit) free replies. Unlock unlimited replies forever in Instarep.ly."
        case .purchaseStateUnavailable(let message):
            return message
        case .unknownError:
            return "Something went wrong. Please try again later."
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .emptyResponse:
            return "The AI didn't generate a response. Try rephrasing or try again."
        case .rateLimitExceeded:
            return "Wait a moment before generating more replies."
        case .appleIntelligenceUnavailable:
            return "Use an Apple Intelligence-capable device, enable Apple Intelligence in Settings, and wait for the model to finish downloading."
        case .appleIntelligenceGenerationFailed:
            return "Try shortening or rephrasing the copied comment."
        case .freeGenerationLimitReached:
            return "Open Instarep.ly to unlock unlimited replies with a one-time purchase."
        case .purchaseStateUnavailable:
            return "Open Instarep.ly and try again so your purchase and free reply counter can be verified."
        case .unknownError:
            return nil
        }
    }
}
