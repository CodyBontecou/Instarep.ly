import XCTest
@testable import InstaReply

@MainActor
final class InstaReplyErrorTests: XCTestCase {
    func testEveryErrorHasUserFacingDescription() {
        let errors: [InstaReplyError] = [
            .emptyResponse,
            .rateLimitExceeded(retryAfter: nil),
            .rateLimitExceeded(retryAfter: 12),
            .appleIntelligenceUnavailable("unavailable"),
            .appleIntelligenceGenerationFailed("failed"),
            .freeGenerationLimitReached(limit: 20),
            .purchaseStateUnavailable("store"),
            .unknownError
        ]
        for error in errors {
            XCTAssertFalse((error.errorDescription ?? "").isEmpty, "\(error)")
        }
    }

    func testAssociatedMessagesPassThrough() {
        XCTAssertEqual(InstaReplyError.appleIntelligenceUnavailable("a").errorDescription, "a")
        XCTAssertEqual(InstaReplyError.appleIntelligenceGenerationFailed("b").errorDescription, "b")
        XCTAssertEqual(InstaReplyError.purchaseStateUnavailable("c").errorDescription, "c")
    }

    func testRateLimitMessageMentionsRetryDelayWhenKnown() {
        XCTAssertTrue(InstaReplyError.rateLimitExceeded(retryAfter: 12).errorDescription!.contains("12"))
        XCTAssertFalse(InstaReplyError.rateLimitExceeded(retryAfter: nil).errorDescription!.contains("seconds"))
    }

    func testFreeLimitMessageMentionsLimit() {
        XCTAssertTrue(InstaReplyError.freeGenerationLimitReached(limit: 20).errorDescription!.contains("20"))
    }

    func testRecoverySuggestions() {
        XCTAssertNil(InstaReplyError.unknownError.recoverySuggestion)
        XCTAssertNotNil(InstaReplyError.emptyResponse.recoverySuggestion)
        XCTAssertNotNil(InstaReplyError.freeGenerationLimitReached(limit: 20).recoverySuggestion)
        XCTAssertNotNil(InstaReplyError.purchaseStateUnavailable("x").recoverySuggestion)
    }
}

@MainActor
final class UserProfileCodingTests: XCTestCase {
    private func decode(_ json: String) throws -> UserProfile {
        try JSONDecoder().decode(UserProfile.self, from: Data(json.utf8))
    }

    func testRoundTripPreservesFields() throws {
        let profile = UserProfile(
            id: "p1", name: "Work", isDefault: true, preset: .professionalBrief,
            maxLength: 80, includeEmojis: false, customPrompt: "Be formal", language: "de",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
        let decoded = try JSONDecoder().decode(UserProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(decoded, profile)
    }

    func testUnknownPresetFallsBackToDefault() throws {
        let profile = try decode("""
        {"id":"1","name":"A","is_default":false,"preset":"Nope","max_length":50,"include_emojis":true}
        """)
        XCTAssertEqual(profile.preset, .friendlyConversational)
        XCTAssertNil(profile.customPrompt)
        XCTAssertNil(profile.language)
    }

    func testMalformedDatesFallBackToNow() throws {
        let before = Date()
        let profile = try decode("""
        {"id":"1","name":"A","is_default":false,"preset":"Casual & Quick","max_length":50,
         "include_emojis":true,"created_at":"garbage","updated_at":"also bad"}
        """)
        XCTAssertGreaterThanOrEqual(profile.createdAt, before)
        XCTAssertEqual(profile.preset, .casualBrief)
    }

    func testMissingRequiredFieldThrows() {
        XCTAssertThrowsError(try decode(#"{"id":"1","is_default":false}"#))
    }

    func testToReplySettingsCopiesFields() {
        let settings = UserProfile(name: "x", preset: .casualWitty, maxLength: 42, includeEmojis: false, customPrompt: "hi").toReplySettings()
        XCTAssertEqual(settings.preset, .casualWitty)
        XCTAssertEqual(settings.maxLength, 42)
        XCTAssertFalse(settings.includeEmojis)
        XCTAssertEqual(settings.customPrompt, "hi")
    }
}
