import XCTest
import FoundationModels
@testable import InstaReply

/// Pure parts of reply generation: response cleaning, prompt building, error mapping.
/// The on-device model itself is never invoked.
@MainActor
final class LLMServiceTests: XCTestCase {
    private let service = LLMService.shared

    func testCleanStripsWhitespaceAndWrappingQuotes() {
        XCTAssertEqual(service.cleanGeneratedReply("  \"Thanks so much!\"\n"), "Thanks so much!")
        XCTAssertEqual(service.cleanGeneratedReply("“Thanks”"), "Thanks")
        XCTAssertEqual(service.cleanGeneratedReply("‘Thanks’"), "Thanks")
    }

    func testCleanLeavesUnbalancedOrInnerQuotes() {
        XCTAssertEqual(service.cleanGeneratedReply("\"Thanks"), "\"Thanks")
        XCTAssertEqual(service.cleanGeneratedReply("She said \"hi\" to me"), "She said \"hi\" to me")
    }

    func testMalformedOrEmptyResponsesCleanToEmpty() {
        XCTAssertEqual(service.cleanGeneratedReply(""), "")
        XCTAssertEqual(service.cleanGeneratedReply(" \n\t "), "")
        XCTAssertEqual(service.cleanGeneratedReply("\"\""), "")
        XCTAssertEqual(service.cleanGeneratedReply("\"   \""), "")
    }

    func testMaximumResponseTokensIsClamped() {
        XCTAssertEqual(service.maximumResponseTokens(for: 10), 64)
        XCTAssertEqual(service.maximumResponseTokens(for: 200), 100)
        XCTAssertEqual(service.maximumResponseTokens(for: 100_000), 512)
    }

    func testPromptReflectsSettings() {
        let settings = ReplySettings(preset: .casualBrief, maxLength: 77, includeEmojis: false, customPrompt: "  Sign off as Sam  ")
        let prompt = service.buildOnDeviceSystemPrompt(settings: settings, profileLanguage: "de")
        XCTAssertTrue(prompt.contains("German"))
        XCTAssertTrue(prompt.contains("77"))
        XCTAssertTrue(prompt.contains("Sign off as Sam"))
        XCTAssertTrue(prompt.contains("Do not use emojis."))
        XCTAssertTrue(prompt.contains(ReplyPreset.casualBrief.rawValue))
    }

    func testPromptOmitsBlankCustomInstructionsAndAllowsEmojis() {
        let settings = ReplySettings(includeEmojis: true, customPrompt: "   ")
        let prompt = service.buildOnDeviceSystemPrompt(settings: settings, profileLanguage: "en")
        XCTAssertFalse(prompt.contains("Custom instructions"))
        XCTAssertTrue(prompt.contains("may include appropriate emojis"))
    }

    func testGenerationErrorsMapToUserFacingErrors() {
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "test")

        guard case .appleIntelligenceUnavailable = service.mapFoundationModelsError(.assetsUnavailable(context)) else {
            return XCTFail("assetsUnavailable should map to appleIntelligenceUnavailable")
        }
        guard case .rateLimitExceeded = service.mapFoundationModelsError(.rateLimited(context)) else {
            return XCTFail("rateLimited should map to rateLimitExceeded")
        }
        guard case .appleIntelligenceGenerationFailed = service.mapFoundationModelsError(.exceededContextWindowSize(context)) else {
            return XCTFail("context overflow should map to generationFailed")
        }
        guard case .appleIntelligenceGenerationFailed = service.mapFoundationModelsError(.guardrailViolation(context)) else {
            return XCTFail("guardrail should map to generationFailed")
        }
    }
}
