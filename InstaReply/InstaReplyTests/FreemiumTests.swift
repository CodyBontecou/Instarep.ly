import XCTest
@testable import InstaReply

/// Entitlement / quota logic that backs the StoreKit unlock, tested without a live store.
@MainActor
final class FreemiumAccessSnapshotTests: XCTestCase {
    private let limit = MonetizationConstants.freeGenerationLimit

    private func snapshot(used: Int, unlocked: Bool = false, storeAvailable: Bool = true) -> FreemiumAccessSnapshot {
        FreemiumAccessSnapshot(
            freeGenerationsUsed: used,
            freeGenerationLimit: limit,
            hasUnlockedUnlimited: unlocked,
            isPersistentStoreAvailable: storeAvailable,
            persistentStoreError: storeAvailable ? nil : "keychain unavailable"
        )
    }

    func testConstants() {
        XCTAssertEqual(limit, 20)
        XCTAssertEqual(MonetizationConstants.unlimitedProductID, "com.bontecou.InstaReply.unlimited")
        XCTAssertEqual(MonetizationConstants.unlockDeepLinkURL.absoluteString, "instarep://unlock")
    }

    func testFreshUserCanGenerate() {
        let s = snapshot(used: 0)
        XCTAssertTrue(s.canGenerate)
        XCTAssertEqual(s.remainingFreeGenerations, limit)
    }

    func testLastFreeGenerationStillAllowed() {
        let s = snapshot(used: limit - 1)
        XCTAssertTrue(s.canGenerate)
        XCTAssertEqual(s.remainingFreeGenerations, 1)
    }

    func testQuotaExhaustedBlocksGeneration() {
        let s = snapshot(used: limit)
        XCTAssertFalse(s.canGenerate)
        XCTAssertEqual(s.remainingFreeGenerations, 0)
    }

    func testOverCountedUsageClampsForDisplayAndRemaining() {
        let s = snapshot(used: limit + 5)
        XCTAssertEqual(s.usedFreeGenerationsForDisplay, limit)
        XCTAssertEqual(s.remainingFreeGenerations, 0)
        XCTAssertEqual(snapshot(used: -3).usedFreeGenerationsForDisplay, 0)
    }

    func testPurchasedEntitlementAllowsGenerationPastLimit() {
        let s = snapshot(used: limit + 5, unlocked: true)
        XCTAssertTrue(s.canGenerate)
        XCTAssertEqual(s.remainingFreeGenerations, Int.max)
    }

    func testRevokedEntitlementReturnsToQuotaGating() {
        XCTAssertFalse(snapshot(used: limit, unlocked: false).canGenerate)
    }

    func testUnavailablePersistentStoreFailsClosedEvenIfUnlocked() {
        XCTAssertFalse(snapshot(used: 0, unlocked: true, storeAvailable: false).canGenerate)
    }

    func testAnalyticsQuotaStateIsClamped() {
        XCTAssertEqual(
            snapshot(used: limit + 5).onboardingAnalyticsQuotaState,
            OnboardingAnalyticsQuotaState(freeGenerationsUsed: limit, freeGenerationsRemaining: 0, freeGenerationLimit: limit)
        )
        XCTAssertEqual(
            snapshot(used: 7, unlocked: true).onboardingAnalyticsQuotaState,
            OnboardingAnalyticsQuotaState(freeGenerationsUsed: 7, freeGenerationsRemaining: limit, freeGenerationLimit: limit)
        )
    }
}

@MainActor
final class AnalyticsErrorCategoryTests: XCTestCase {
    func testInstaReplyErrorMapping() {
        let cases: [(InstaReplyError, OnboardingAnalyticsErrorCategory)] = [
            (.emptyResponse, .emptyResponse),
            (.rateLimitExceeded(retryAfter: nil), .rateLimited),
            (.appleIntelligenceUnavailable("x"), .appleIntelligenceUnavailable),
            (.appleIntelligenceGenerationFailed("x"), .generationFailed),
            (.freeGenerationLimitReached(limit: 20), .quotaExhausted),
            (.purchaseStateUnavailable("x"), .purchaseStateUnavailable),
            (.unknownError, .unknown)
        ]
        for (error, category) in cases {
            XCTAssertEqual(OnboardingAnalyticsErrorCategory(error: error), category)
        }
    }

    func testNetworkErrorsAreCategorised() {
        XCTAssertEqual(OnboardingAnalyticsErrorCategory(error: URLError(.notConnectedToInternet)), .networkUnavailable)
        XCTAssertEqual(OnboardingAnalyticsErrorCategory(error: NSError(domain: "x", code: 1)), .unknown)
    }
}
