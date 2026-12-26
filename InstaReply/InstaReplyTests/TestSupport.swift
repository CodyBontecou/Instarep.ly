import XCTest
@testable import InstaReply

final class InMemoryDefaults: OnboardingAnalyticsDefaultsStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]
    func data(forKey key: String) -> Data? { lock.withLock { values[key] as? Data } }
    func string(forKey key: String) -> String? { lock.withLock { values[key] as? String } }
    func set(_ value: Any?, forKey key: String) { lock.withLock { values[key] = value } }
    func removeObject(forKey key: String) { lock.withLock { values[key] = nil } }
}

final class FakeTransport: OnboardingAnalyticsTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var failuresRemaining: Int
    private var sentPayloads: [OnboardingAnalyticsPayload] = []
    init(failures: Int = 0) { failuresRemaining = failures }

    var sent: [OnboardingAnalyticsPayload] { lock.withLock { sentPayloads } }

    func send(_ payload: OnboardingAnalyticsPayload) async throws {
        try lock.withLock {
            if failuresRemaining > 0 {
                failuresRemaining -= 1
                throw URLError(.notConnectedToInternet)
            }
            sentPayloads.append(payload)
        }
    }
}


final class FakeAccess: FreemiumAccessControlling, @unchecked Sendable {
    var used: Int
    var unlocked: Bool
    var storeAvailable = true
    var failRecording = false
    private(set) var recordCount = 0

    init(used: Int = 0, unlocked: Bool = false) {
        self.used = used
        self.unlocked = unlocked
    }

    func snapshot() -> FreemiumAccessSnapshot {
        FreemiumAccessSnapshot(
            freeGenerationsUsed: used,
            freeGenerationLimit: MonetizationConstants.freeGenerationLimit,
            hasUnlockedUnlimited: unlocked,
            isPersistentStoreAvailable: storeAvailable,
            persistentStoreError: nil
        )
    }

    func validateCanGenerate() throws {
        guard storeAvailable else { throw InstaReplyError.purchaseStateUnavailable("store down") }
        guard unlocked || used < MonetizationConstants.freeGenerationLimit else {
            throw InstaReplyError.freeGenerationLimitReached(limit: MonetizationConstants.freeGenerationLimit)
        }
    }

    func recordSuccessfulGeneration() throws -> FreemiumAccessSnapshot {
        if failRecording { throw InstaReplyError.purchaseStateUnavailable("cannot save counter") }
        try validateCanGenerate()
        recordCount += 1
        if !unlocked { used += 1 }
        return snapshot()
    }

    func unlockUnlimited() throws -> FreemiumAccessSnapshot {
        unlocked = true
        return snapshot()
    }

    func revokeUnlimitedUnlock() throws -> FreemiumAccessSnapshot {
        unlocked = false
        return snapshot()
    }
}

extension OnboardingAnalyticsClient {
    /// Events recorded by a test client, flushed through its fake transport.
    static func testClient(transport: OnboardingAnalyticsTransport) -> OnboardingAnalyticsClient {
        OnboardingAnalyticsClient(
            transport: transport,
            defaults: InMemoryDefaults(),
            queueKey: "test.queue",
            isEnabled: true,
            retryDelayNanoseconds: 0,
            appInfo: OnboardingAnalyticsAppInfo(appVersion: "1.0", buildNumber: "1", platform: .iOS)
        )
    }
}
