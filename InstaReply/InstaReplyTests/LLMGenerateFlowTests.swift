import XCTest
@testable import InstaReply

private struct ModelFailure: Error {}

/// The generate flow end to end with a fake model and fake quota store.
@MainActor
final class LLMGenerateFlowTests: XCTestCase {
    private var access: FakeAccess!
    private var transport: FakeTransport!
    private var analytics: OnboardingAnalyticsClient!
    private let storage = AppGroupStorage.shared
    private let suite = UserDefaults(suiteName: "group.com.bontecou.InstaReply")
    private var calls: [(comment: String, language: String?)] = []

    override func setUp() {
        super.setUp()
        access = FakeAccess()
        transport = FakeTransport()
        analytics = .testClient(transport: transport)
        calls = []
        clearStorage()
    }

    override func tearDown() {
        clearStorage()
        super.tearDown()
    }

    private func clearStorage() {
        for key in ["usage_count", "last_reply", "active_profile_id"] { suite?.removeObject(forKey: key) }
    }

    private func service(_ generator: @escaping LLMService.ReplyGenerator) -> LLMService {
        LLMService(access: access, analytics: analytics, generator: { [unowned self] comment, settings, language in
            self.calls.append((comment, language))
            return try await generator(comment, settings, language)
        })
    }

    private func events() async -> [String] {
        await analytics.flushAndWait()
        return transport.sent.map(\.eventName)
    }

    func testSuccessReturnsTrimmedReplyAndRecordsUsage() async throws {
        let llm = service { _, _, _ in "  Thanks a lot!\n" }
        let reply = try await llm.generateReply(for: "Great post", settings: ReplySettings())

        XCTAssertEqual(reply, "Thanks a lot!")
        XCTAssertEqual(access.used, 1)
        XCTAssertEqual(access.recordCount, 1)
        XCTAssertEqual(storage.getLastReply()?.reply, "Thanks a lot!")
        XCTAssertEqual(storage.getLastReply()?.original, "Great post")
        let names = await events()
        XCTAssertTrue(names.contains("instareply_generation_succeeded"), "\(names)")
        XCTAssertFalse(names.contains("instareply_generation_failed"))
    }

    func testUnlockedUserDoesNotConsumeFreeGeneration() async throws {
        access.unlocked = true
        access.used = 5
        _ = try await service { _, _, _ in "ok" }.generateReply(for: "hi", settings: ReplySettings())
        XCTAssertEqual(access.used, 5)
    }

    func testEmptyModelResponseThrowsEmptyResponseAndIsNotCounted() async {
        for blank in ["", "   \n"] {
            do {
                _ = try await service { _, _, _ in blank }.generateReply(for: "hi", settings: ReplySettings())
                XCTFail("expected emptyResponse")
            } catch InstaReplyError.emptyResponse {
                // expected
            } catch {
                XCTFail("unexpected \(error)")
            }
        }
        XCTAssertEqual(access.used, 0)
        XCTAssertNil(storage.getLastReply())
        let names = await events()
        XCTAssertTrue(names.contains("instareply_generation_failed"))
    }

    func testModelErrorPropagatesWithDisplayableMessageAndIsNotCounted() async {
        let failure = InstaReplyError.appleIntelligenceGenerationFailed("Apple Intelligence couldn't generate a reply. Please try again.")
        do {
            _ = try await service { _, _, _ in throw failure }.generateReply(for: "hi", settings: ReplySettings())
            XCTFail("expected failure")
        } catch let error as InstaReplyError {
            XCTAssertEqual(error.errorDescription, "Apple Intelligence couldn't generate a reply. Please try again.")
            XCTAssertNotNil(error.recoverySuggestion)
        } catch {
            XCTFail("unexpected \(error)")
        }
        XCTAssertEqual(access.used, 0)
    }

    func testNonInstaReplyErrorPropagatesUnchanged() async {
        do {
            _ = try await service { _, _, _ in throw ModelFailure() }.generateReply(for: "hi", settings: ReplySettings())
            XCTFail("expected failure")
        } catch is ModelFailure {
            XCTAssertEqual(access.used, 0)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testRetryAfterFailureSucceedsAndCountsOnce() async throws {
        var attempt = 0
        let llm = service { _, _, _ in
            attempt += 1
            if attempt == 1 { throw InstaReplyError.rateLimitExceeded(retryAfter: nil) }
            return "Second time lucky"
        }
        do {
            _ = try await llm.generateReply(for: "hi", settings: ReplySettings())
            XCTFail("first attempt should fail")
        } catch InstaReplyError.rateLimitExceeded {
            XCTAssertEqual(access.used, 0)
        }
        let reply = try await llm.generateReply(for: "hi", settings: ReplySettings())
        XCTAssertEqual(reply, "Second time lucky")
        XCTAssertEqual(access.used, 1)
    }

    func testExhaustedQuotaBlocksBeforeCallingTheModel() async {
        access.used = MonetizationConstants.freeGenerationLimit
        do {
            _ = try await service { _, _, _ in "never" }.generateReply(for: "hi", settings: ReplySettings())
            XCTFail("expected quota error")
        } catch InstaReplyError.freeGenerationLimitReached(let limit) {
            XCTAssertEqual(limit, MonetizationConstants.freeGenerationLimit)
        } catch {
            XCTFail("unexpected \(error)")
        }
        XCTAssertTrue(calls.isEmpty, "model must not run once the quota is exhausted")
        let names = await events()
        XCTAssertTrue(names.contains("instareply_generation_blocked_by_quota"), "\(names)")
    }

    func testUnavailablePersistentStoreBlocksGeneration() async {
        access.storeAvailable = false
        do {
            _ = try await service { _, _, _ in "never" }.generateReply(for: "hi", settings: ReplySettings())
            XCTFail("expected purchaseStateUnavailable")
        } catch InstaReplyError.purchaseStateUnavailable {
            XCTAssertTrue(calls.isEmpty)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testCounterWriteFailureSurfacesError() async {
        access.failRecording = true
        do {
            _ = try await service { _, _, _ in "ok" }.generateReply(for: "hi", settings: ReplySettings())
            XCTFail("expected error")
        } catch InstaReplyError.purchaseStateUnavailable {
            // reply is not returned when the quota cannot be recorded
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testActiveProfileSettingsAndLanguageAreUsed() async throws {
        let profile = UserProfile(id: "work", name: "Work", preset: .professionalBrief, language: "de")
        storage.cacheProfilesSynchronously([profile])
        storage.saveActiveProfileId("work")
        defer { storage.clearProfilesCache() }

        _ = try await service { _, settings, _ in
            XCTAssertEqual(settings.preset, .professionalBrief)
            return "Danke"
        }.generateReply(for: "hello")
        XCTAssertEqual(calls.first?.language, "de")
    }
}
