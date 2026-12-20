//
//  LLMService.swift
//  Instarep.ly
//
//  Service for generating replies locally with Apple Intelligence
//

import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

class LLMService {
    static let shared = LLMService()

    /// Produces the raw reply text for a comment. The default runs Apple Intelligence on device;
    /// tests inject a fake so the generate flow can be exercised without the model.
    typealias ReplyGenerator = (_ comment: String, _ settings: ReplySettings, _ profileLanguage: String?) async throws -> String

    private let storage: AppGroupStorage
    private let access: FreemiumAccessControlling
    private let analytics: OnboardingAnalyticsClient
    private var generator: ReplyGenerator?

    private init() {
        storage = .shared
        analytics = .shared
        #if DEBUG
        // e2e tests: the simulator has no Apple Intelligence model, so return a fixed sample reply, and
        // don't spend (or depend on) the Keychain free-generation counter, which survives reinstalls.
        if CommandLine.arguments.contains("-uiTestStubReplies") {
            access = UnmeteredAccess()
            generator = { _, _, _ in "Thanks so much, that means a lot!" }
            return
        }
        #endif
        access = FreemiumAccessManager.shared
    }

    init(
        access: FreemiumAccessControlling,
        analytics: OnboardingAnalyticsClient,
        storage: AppGroupStorage = .shared,
        generator: @escaping ReplyGenerator
    ) {
        self.storage = storage
        self.access = access
        self.analytics = analytics
        self.generator = generator
    }

    // MARK: - Generate Reply

    func generateReply(
        for comment: String,
        settings: ReplySettings? = nil,
        generationSurface: OnboardingAnalyticsGenerationSurface = .mainApp
    ) async throws -> String {
        analytics.trackGenerationStarted(
            surface: generationSurface,
            quotaState: access.snapshot().onboardingAnalyticsQuotaState
        )

        do {
            try access.validateCanGenerate()
        } catch {
            trackGenerationFailure(
                error,
                surface: generationSurface
            )
            throw error
        }

        do {
            let replySettings: ReplySettings
            let profileLanguage: String?

            if let providedSettings = settings {
                replySettings = providedSettings
                profileLanguage = nil
            } else if let activeProfileId = storage.getActiveProfileId(),
                      activeProfileId != "NONE",
                      let cachedProfiles = await storage.getCachedProfiles(maxAge: .greatestFiniteMagnitude),
                      let activeProfile = cachedProfiles.first(where: { $0.id == activeProfileId }) {
                replySettings = activeProfile.toReplySettings()
                profileLanguage = activeProfile.language
                print("✅ Using active profile: \(activeProfile.name) with language: \(profileLanguage ?? "default")")
            } else {
                replySettings = storage.getSettings()
                profileLanguage = nil
                print("⚠️ No active profile, using stored settings")
            }

            let reply: String
            if let generator {
                reply = try await generator(comment, replySettings, profileLanguage)
            } else {
                reply = try await generateReplyOnDevice(
                    for: comment,
                    settings: replySettings,
                    profileLanguage: profileLanguage
                )
            }

            let trimmedReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedReply.isEmpty else {
                throw InstaReplyError.emptyResponse
            }

            let updatedSnapshot = try access.recordSuccessfulGeneration()
            storage.saveLastReply(trimmedReply, for: comment)
            storage.incrementUsageCount()

            let quotaState = updatedSnapshot.onboardingAnalyticsQuotaState
            analytics.trackGenerationSucceeded(surface: generationSurface, quotaState: quotaState)
            if !updatedSnapshot.hasUnlockedUnlimited {
                analytics.trackFreeGenerationUsed(surface: generationSurface, quotaState: quotaState)
            }

            return trimmedReply
        } catch {
            trackGenerationFailure(
                error,
                surface: generationSurface
            )
            throw error
        }
    }

    private func trackGenerationFailure(
        _ error: Error,
        surface: OnboardingAnalyticsGenerationSurface
    ) {
        let quotaState = access.snapshot().onboardingAnalyticsQuotaState

        if let instaReplyError = error as? InstaReplyError,
           case .freeGenerationLimitReached = instaReplyError {
            analytics.trackGenerationBlockedByQuota(surface: surface, quotaState: quotaState)
        } else {
            analytics.trackGenerationFailed(
                surface: surface,
                errorCategory: OnboardingAnalyticsErrorCategory(error: error),
                quotaState: quotaState
            )
        }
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

    func mapFoundationModelsError(_ error: LanguageModelSession.GenerationError) -> InstaReplyError {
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

    func buildOnDeviceSystemPrompt(settings: ReplySettings, profileLanguage: String?) -> String {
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

    func maximumResponseTokens(for maxLength: Int) -> Int {
        min(max(64, maxLength / 2), 512)
    }

    func cleanGeneratedReply(_ rawReply: String) -> String {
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
}

#if DEBUG
/// In-memory stand-in used only by `-uiTestStubReplies`: always allows generation and persists nothing.
nonisolated private final class UnmeteredAccess: FreemiumAccessControlling {
    private func unlimited() -> FreemiumAccessSnapshot {
        FreemiumAccessSnapshot(
            freeGenerationsUsed: 0,
            freeGenerationLimit: MonetizationConstants.freeGenerationLimit,
            hasUnlockedUnlimited: true,
            isPersistentStoreAvailable: true,
            persistentStoreError: nil
        )
    }

    func snapshot() -> FreemiumAccessSnapshot { unlimited() }
    func validateCanGenerate() throws {}
    func recordSuccessfulGeneration() throws -> FreemiumAccessSnapshot { unlimited() }
    func unlockUnlimited() throws -> FreemiumAccessSnapshot { unlimited() }
    func revokeUnlimitedUnlock() throws -> FreemiumAccessSnapshot { unlimited() }
}
#endif
