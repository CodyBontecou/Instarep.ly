//
//  OnboardingAnalyticsEvent.swift
//  Instarep.ly
//
//  Privacy-safe event model for onboarding, freemium, and purchase analytics.
//

import Foundation

/// Privacy contract for onboarding analytics:
/// - Allowed: experiment/variant IDs, app version/build, platform, coarse
///   onboarding step IDs, free-generation counts, paywall context, generation
///   surface, product ID, purchase outcome, permission status, and coarse error
///   category.
/// - Prohibited: clipboard text, generated replies, profile names, custom
///   prompts, language selections, usernames, URLs, paths, device names, and any
///   other user-authored text.
///
/// This model is deliberately transport-free. Future sinks should consume
/// `encodedPayload(...)` and must not add keys outside
/// `OnboardingAnalyticsPropertyKey`.
nonisolated struct OnboardingAnalyticsEvent: Equatable, Sendable {
    let name: OnboardingAnalyticsEventName
    let properties: OnboardingAnalyticsProperties

    init(
        name: OnboardingAnalyticsEventName,
        properties: OnboardingAnalyticsProperties = OnboardingAnalyticsProperties()
    ) {
        self.name = name
        self.properties = properties
    }

    func encodedPayload(
        including assignment: OnboardingExperimentAssignment,
        appInfo: OnboardingAnalyticsAppInfo = .current
    ) -> OnboardingAnalyticsPayload {
        var encodedProperties = properties.encodedProperties()

        if encodedProperties[.experimentId] == nil {
            encodedProperties[.experimentId] = .string(assignment.experimentId)
        }
        if encodedProperties[.variantId] == nil {
            encodedProperties[.variantId] = .string(assignment.variantId)
        }
        if encodedProperties[.appVersion] == nil, let appVersion = appInfo.appVersion {
            encodedProperties[.appVersion] = .string(appVersion)
        }
        if encodedProperties[.buildNumber] == nil, let buildNumber = appInfo.buildNumber {
            encodedProperties[.buildNumber] = .string(buildNumber)
        }
        if encodedProperties[.platform] == nil {
            encodedProperties[.platform] = .string(appInfo.platform.rawValue)
        }

        return OnboardingAnalyticsPayload(
            eventName: name.rawValue,
            properties: encodedProperties
        )
    }
}

nonisolated enum OnboardingAnalyticsEventName: String, CaseIterable, Sendable {
    case onboardingStarted = "instareply_onboarding_started"
    case onboardingStepViewed = "instareply_onboarding_step_viewed"
    case onboardingSettingsOpened = "instareply_onboarding_settings_opened"
    case onboardingCompleted = "instareply_onboarding_completed"
    case keyboardPermissionRecorded = "instareply_keyboard_permission_recorded"
    case generationStarted = "instareply_generation_started"
    case generationSucceeded = "instareply_generation_succeeded"
    case generationFailed = "instareply_generation_failed"
    case generationBlockedByQuota = "instareply_generation_blocked_by_quota"
    case freeGenerationUsed = "instareply_free_generation_used"
    case paywallShown = "instareply_paywall_shown"
    case paywallCTATapped = "instareply_paywall_cta_tapped"
    case purchaseStarted = "instareply_purchase_started"
    case purchaseFinished = "instareply_purchase_finished"
    case restoreStarted = "instareply_restore_started"
    case restoreFinished = "instareply_restore_finished"
}

nonisolated struct OnboardingAnalyticsPayload: Equatable, Sendable, Codable {
    let eventId: String?
    let eventName: String
    let properties: [OnboardingAnalyticsPropertyKey: OnboardingAnalyticsValue]

    var transportProperties: [String: OnboardingAnalyticsValue] {
        Dictionary(uniqueKeysWithValues: properties.map { ($0.key.rawValue, $0.value) })
    }

    private enum CodingKeys: String, CodingKey {
        case eventId
        case eventName
        case properties
    }

    init(
        eventId: String? = nil,
        eventName: String,
        properties: [OnboardingAnalyticsPropertyKey: OnboardingAnalyticsValue]
    ) {
        self.eventId = eventId
        self.eventName = eventName
        self.properties = properties
    }

    func withEventId(_ eventId: String) -> OnboardingAnalyticsPayload {
        OnboardingAnalyticsPayload(
            eventId: eventId,
            eventName: eventName,
            properties: properties
        )
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let eventId = try container.decodeIfPresent(String.self, forKey: .eventId)
        let eventName = try container.decode(String.self, forKey: .eventName)
        let transportProperties = try container.decode(
            [String: OnboardingAnalyticsValue].self,
            forKey: .properties
        )

        self.eventId = eventId
        self.eventName = eventName
        self.properties = Dictionary(
            uniqueKeysWithValues: transportProperties.compactMap { key, value in
                guard let propertyKey = OnboardingAnalyticsPropertyKey(rawValue: key) else { return nil }
                return (propertyKey, value)
            }
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(eventId, forKey: .eventId)
        try container.encode(eventName, forKey: .eventName)
        try container.encode(transportProperties, forKey: .properties)
    }
}

nonisolated enum OnboardingAnalyticsPropertyKey: String, CaseIterable, Sendable {
    case experimentId
    case variantId
    case appVersion
    case buildNumber
    case platform
    case onboardingStep
    case onboardingStepIndex
    case onboardingStepCount
    case generationSurface
    case paywallContext
    case freeGenerationsUsed
    case freeGenerationsRemaining
    case freeGenerationLimit
    case productId
    case purchaseOutcome
    case permissionStatus
    case errorCategory
}

nonisolated enum OnboardingAnalyticsValue: Equatable, Sendable, Codable {
    case string(String)
    case int(Int)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let intValue = try? container.decode(Int.self) {
            self = .int(intValue)
            return
        }

        if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
            return
        }

        throw DecodingError.typeMismatch(
            OnboardingAnalyticsValue.self,
            DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "Expected onboarding analytics value to be a string or integer."
            )
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
        case .string(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        }
    }
}

nonisolated struct OnboardingAnalyticsProperties: Equatable, Sendable {
    private let experimentId: String?
    private let variantId: String?
    private let appVersion: String?
    private let buildNumber: String?
    private let platform: OnboardingAnalyticsPlatform?
    private let onboardingStep: OnboardingAnalyticsStep?
    private let onboardingStepIndex: Int?
    private let onboardingStepCount: Int?
    private let generationSurface: OnboardingAnalyticsGenerationSurface?
    private let paywallContext: OnboardingAnalyticsPaywallContext?
    private let freeGenerationsUsed: Int?
    private let freeGenerationsRemaining: Int?
    private let freeGenerationLimit: Int?
    private let productId: OnboardingAnalyticsProductID?
    private let purchaseOutcome: OnboardingAnalyticsPurchaseOutcome?
    private let permissionStatus: OnboardingAnalyticsPermissionStatus?
    private let errorCategory: OnboardingAnalyticsErrorCategory?

    init(
        experimentId: String? = nil,
        variantId: String? = nil,
        appVersion: String? = nil,
        buildNumber: String? = nil,
        platform: OnboardingAnalyticsPlatform? = nil,
        onboardingStep: OnboardingAnalyticsStep? = nil,
        onboardingStepIndex: Int? = nil,
        onboardingStepCount: Int? = nil,
        generationSurface: OnboardingAnalyticsGenerationSurface? = nil,
        paywallContext: OnboardingAnalyticsPaywallContext? = nil,
        freeGenerationsUsed: Int? = nil,
        freeGenerationsRemaining: Int? = nil,
        freeGenerationLimit: Int? = nil,
        productId: OnboardingAnalyticsProductID? = nil,
        purchaseOutcome: OnboardingAnalyticsPurchaseOutcome? = nil,
        permissionStatus: OnboardingAnalyticsPermissionStatus? = nil,
        errorCategory: OnboardingAnalyticsErrorCategory? = nil
    ) {
        self.experimentId = OnboardingAnalyticsSanitizer.sanitizedIdentifier(experimentId)
        self.variantId = OnboardingAnalyticsSanitizer.sanitizedIdentifier(variantId)
        self.appVersion = OnboardingAnalyticsSanitizer.sanitizedAppVersion(appVersion)
        self.buildNumber = OnboardingAnalyticsSanitizer.sanitizedBuildNumber(buildNumber)
        self.platform = platform
        self.onboardingStep = onboardingStep
        self.onboardingStepIndex = OnboardingAnalyticsSanitizer.sanitizedCount(
            onboardingStepIndex,
            in: OnboardingAnalyticsLimits.onboardingStepIndexRange
        )
        self.onboardingStepCount = OnboardingAnalyticsSanitizer.sanitizedCount(
            onboardingStepCount,
            in: OnboardingAnalyticsLimits.onboardingStepCountRange
        )
        self.generationSurface = generationSurface
        self.paywallContext = paywallContext
        self.freeGenerationsUsed = OnboardingAnalyticsSanitizer.sanitizedCount(
            freeGenerationsUsed,
            in: OnboardingAnalyticsLimits.freeGenerationCountRange
        )
        self.freeGenerationsRemaining = OnboardingAnalyticsSanitizer.sanitizedCount(
            freeGenerationsRemaining,
            in: OnboardingAnalyticsLimits.freeGenerationCountRange
        )
        self.freeGenerationLimit = OnboardingAnalyticsSanitizer.sanitizedCount(
            freeGenerationLimit,
            in: OnboardingAnalyticsLimits.freeGenerationLimitRange
        )
        self.productId = productId
        self.purchaseOutcome = purchaseOutcome
        self.permissionStatus = permissionStatus
        self.errorCategory = errorCategory
    }

    func encodedProperties() -> [OnboardingAnalyticsPropertyKey: OnboardingAnalyticsValue] {
        var encoded: [OnboardingAnalyticsPropertyKey: OnboardingAnalyticsValue] = [:]

        encode(experimentId, for: .experimentId, into: &encoded)
        encode(variantId, for: .variantId, into: &encoded)
        encode(appVersion, for: .appVersion, into: &encoded)
        encode(buildNumber, for: .buildNumber, into: &encoded)
        encode(platform?.rawValue, for: .platform, into: &encoded)
        encode(onboardingStep?.rawValue, for: .onboardingStep, into: &encoded)
        encode(onboardingStepIndex, for: .onboardingStepIndex, into: &encoded)
        encode(onboardingStepCount, for: .onboardingStepCount, into: &encoded)
        encode(generationSurface?.rawValue, for: .generationSurface, into: &encoded)
        encode(paywallContext?.rawValue, for: .paywallContext, into: &encoded)
        encode(freeGenerationsUsed, for: .freeGenerationsUsed, into: &encoded)
        encode(freeGenerationsRemaining, for: .freeGenerationsRemaining, into: &encoded)
        encode(freeGenerationLimit, for: .freeGenerationLimit, into: &encoded)
        encode(productId?.rawValue, for: .productId, into: &encoded)
        encode(purchaseOutcome?.rawValue, for: .purchaseOutcome, into: &encoded)
        encode(permissionStatus?.rawValue, for: .permissionStatus, into: &encoded)
        encode(errorCategory?.rawValue, for: .errorCategory, into: &encoded)

        return encoded
    }

    private func encode(
        _ value: String?,
        for key: OnboardingAnalyticsPropertyKey,
        into encoded: inout [OnboardingAnalyticsPropertyKey: OnboardingAnalyticsValue]
    ) {
        guard let value else { return }
        encoded[key] = .string(value)
    }

    private func encode(
        _ value: Int?,
        for key: OnboardingAnalyticsPropertyKey,
        into encoded: inout [OnboardingAnalyticsPropertyKey: OnboardingAnalyticsValue]
    ) {
        guard let value else { return }
        encoded[key] = .int(value)
    }
}

nonisolated struct OnboardingAnalyticsAppInfo: Equatable, Sendable {
    let appVersion: String?
    let buildNumber: String?
    let platform: OnboardingAnalyticsPlatform

    static var current: OnboardingAnalyticsAppInfo {
        OnboardingAnalyticsAppInfo(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            buildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            platform: .iOS
        )
    }
}

nonisolated enum OnboardingAnalyticsPlatform: String, CaseIterable, Sendable {
    case iOS = "ios"
}

nonisolated enum OnboardingAnalyticsStep: String, CaseIterable, Sendable {
    case welcome
    case keyboardSetup = "keyboard_setup"
    case fullAccess = "full_access"
    case ready
}

nonisolated enum OnboardingAnalyticsGenerationSurface: String, CaseIterable, Sendable {
    case mainApp = "main_app"
    case keyboardExtension = "keyboard_extension"
}

nonisolated enum OnboardingAnalyticsPaywallContext: String, CaseIterable, Sendable {
    case onboarding
    case generationQuota = "generation_quota"
    case settings
    case deepLink = "deep_link"
    case appTester = "app_tester"
    case keyboard
    case restore
}

nonisolated enum OnboardingAnalyticsProductID: String, CaseIterable, Sendable {
    case unlimitedReplies = "com.bontecou.InstaReply.unlimited"
}

nonisolated enum OnboardingAnalyticsPurchaseOutcome: String, CaseIterable, Sendable {
    case started
    case succeeded
    case failed
    case cancelled
    case pending
    case notFound = "not_found"
}

nonisolated enum OnboardingAnalyticsPermissionStatus: String, CaseIterable, Sendable {
    case keyboardFullAccessEnabled = "keyboard_full_access_enabled"
    case keyboardFullAccessDisabled = "keyboard_full_access_disabled"
    case unavailable
    case unknown
}

nonisolated enum OnboardingAnalyticsErrorCategory: String, CaseIterable, Sendable {
    case appleIntelligenceUnavailable = "apple_intelligence_unavailable"
    case generationFailed = "generation_failed"
    case emptyResponse = "empty_response"
    case rateLimited = "rate_limited"
    case quotaExhausted = "quota_exhausted"
    case purchaseStateUnavailable = "purchase_state_unavailable"
    case persistentStoreUnavailable = "persistent_store_unavailable"
    case networkUnavailable = "network_unavailable"
    case storeUnavailable = "store_unavailable"
    case userCancelled = "user_cancelled"
    case pending
    case verificationFailed = "verification_failed"
    case configurationUnavailable = "configuration_unavailable"
    case unknown
}

nonisolated private enum OnboardingAnalyticsLimits {
    static let freeGenerationCountRange = 0...MonetizationConstants.freeGenerationLimit
    static let freeGenerationLimitRange = 1...100
    static let onboardingStepIndexRange = 0...20
    static let onboardingStepCountRange = 1...20
}

nonisolated private enum OnboardingAnalyticsSanitizer {
    private static let identifierCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789._-"
    )
    private static let digitCharacters = CharacterSet(charactersIn: "0123456789")
    private static let versionCharacters = CharacterSet(charactersIn: "0123456789.")
    private static let sensitiveTokens = [
        "clipboard",
        "comment",
        "message",
        "reply",
        "generated",
        "profile",
        "prompt",
        "username",
        "user_name",
        "email",
        "phone",
        "address",
        "password",
        "token",
        "secret",
        "url",
        "link",
        "file",
        "folder",
        "path",
        "documents",
        "desktop",
        "downloads",
        "icloud"
    ]

    static func sanitizedIdentifier(_ rawValue: String?) -> String? {
        guard let value = trimmed(rawValue), value.count <= 80 else { return nil }
        guard value == value.lowercased() else { return nil }
        guard containsOnly(value, characters: identifierCharacters) else { return nil }
        guard !containsRawDate(value) else { return nil }
        guard !containsSensitiveToken(value) else { return nil }
        return value
    }

    static func sanitizedAppVersion(_ rawValue: String?) -> String? {
        guard let value = trimmed(rawValue), value.count <= 20 else { return nil }
        guard containsOnly(value, characters: versionCharacters) else { return nil }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        return value
    }

    static func sanitizedBuildNumber(_ rawValue: String?) -> String? {
        guard let value = trimmed(rawValue), (1...12).contains(value.count) else { return nil }
        guard containsOnly(value, characters: digitCharacters) else { return nil }
        return value
    }

    static func sanitizedCount(_ value: Int?, in range: ClosedRange<Int>) -> Int? {
        guard let value, range.contains(value) else { return nil }
        return value
    }

    private static func trimmed(_ rawValue: String?) -> String? {
        guard let rawValue else { return nil }
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func containsOnly(_ value: String, characters: CharacterSet) -> Bool {
        value.unicodeScalars.allSatisfy { characters.contains($0) }
    }

    private static func containsRawDate(_ value: String) -> Bool {
        let datePatterns = [
            #"(?:^|[^0-9])(?:19|20)\d{2}[-_.](?:0[1-9]|1[0-2])[-_.](?:0[1-9]|[12]\d|3[01])(?:$|[^0-9])"#,
            #"(?:^|[^0-9])(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])(?:$|[^0-9])"#
        ]

        return datePatterns.contains { pattern in
            value.range(of: pattern, options: .regularExpression) != nil
        }
    }

    private static func containsSensitiveToken(_ value: String) -> Bool {
        let normalized = value
            .replacingOccurrences(of: ".", with: "_")
            .replacingOccurrences(of: "-", with: "_")
            .lowercased()

        return sensitiveTokens.contains { normalized.contains($0) }
    }
}
