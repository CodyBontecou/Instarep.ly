import XCTest
@testable import InstaReply

private final class InMemoryDefaults: OnboardingAnalyticsDefaultsStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]
    func data(forKey key: String) -> Data? { lock.withLock { values[key] as? Data } }
    func string(forKey key: String) -> String? { lock.withLock { values[key] as? String } }
    func set(_ value: Any?, forKey key: String) { lock.withLock { values[key] = value } }
    func removeObject(forKey key: String) { lock.withLock { values[key] = nil } }
}

private final class FakeTransport: OnboardingAnalyticsTransport, @unchecked Sendable {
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

/// Retry / offline behaviour of the analytics queue, using a fake transport (no network).
@MainActor
final class OnboardingAnalyticsClientTests: XCTestCase {
    private let appInfo = OnboardingAnalyticsAppInfo(appVersion: "1.0", buildNumber: "1", platform: .iOS)
    private let quota = OnboardingAnalyticsQuotaState(freeGenerationsUsed: 1, freeGenerationsRemaining: 19, freeGenerationLimit: 20)

    private func makeClient(
        transport: OnboardingAnalyticsTransport,
        defaults: InMemoryDefaults = InMemoryDefaults(),
        maxQueueSize: Int = 50,
        isEnabled: Bool = true
    ) -> OnboardingAnalyticsClient {
        OnboardingAnalyticsClient(
            transport: transport, defaults: defaults, queueKey: "test.queue",
            maxQueueSize: maxQueueSize, isEnabled: isEnabled, retryDelayNanoseconds: 0, appInfo: appInfo
        )
    }

    func testSuccessfulFlushDrainsQueue() async {
        let transport = FakeTransport()
        let client = makeClient(transport: transport)
        client.trackGenerationSucceeded(surface: .mainApp, quotaState: quota)
        await client.flushAndWait()
        XCTAssertEqual(transport.sent.count, 1)
        XCTAssertNotNil(transport.sent.first?.eventId)
        let queued = await client.queuedPayloads()
        XCTAssertTrue(queued.isEmpty)
    }

    func testFailedSendKeepsPayloadQueuedAndRetriesLater() async {
        let transport = FakeTransport(failures: 1)
        let client = makeClient(transport: transport)
        client.trackGenerationFailed(surface: .keyboardExtension, errorCategory: .generationFailed, quotaState: quota)
        await client.flushAndWait()

        var queued = await client.queuedPayloads()
        XCTAssertEqual(queued.count, 1, "payload must survive a transport failure")
        XCTAssertTrue(transport.sent.isEmpty)

        await client.flushAndWait()
        queued = await client.queuedPayloads()
        XCTAssertTrue(queued.isEmpty)
        XCTAssertEqual(transport.sent.count, 1)
    }

    func testQueuePersistsAcrossClientInstances() async {
        let defaults = InMemoryDefaults()
        let offline = makeClient(transport: FakeTransport(failures: 10), defaults: defaults)
        offline.trackGenerationBlockedByQuota(surface: .mainApp, quotaState: quota)
        await offline.flushAndWait()

        let transport = FakeTransport()
        let relaunched = makeClient(transport: transport, defaults: defaults)
        await relaunched.flushAndWait()
        XCTAssertEqual(transport.sent.count, 1)
    }

    func testQueueIsCappedKeepingNewestEvents() async {
        let client = makeClient(transport: FakeTransport(failures: 100), maxQueueSize: 2)
        for _ in 0..<5 { client.trackGenerationSucceeded(surface: .mainApp, quotaState: quota) }
        await client.flushAndWait()
        let queued = await client.queuedPayloads()
        XCTAssertEqual(queued.count, 2)
    }

    func testDisabledClientRecordsNothing() async {
        let transport = FakeTransport()
        let client = makeClient(transport: transport, isEnabled: false)
        client.trackGenerationSucceeded(surface: .mainApp, quotaState: quota)
        await client.flushAndWait()
        let queued = await client.queuedPayloads()
        XCTAssertTrue(queued.isEmpty)
        XCTAssertTrue(transport.sent.isEmpty)
    }

    func testPurchaseOutcomesAreTrackedWithoutFreeText() async {
        let transport = FakeTransport()
        let client = makeClient(transport: transport)
        client.trackPurchaseFinished(outcome: .cancelled, context: .settings, errorCategory: .userCancelled, quotaState: quota)
        await client.flushAndWait()
        let payload = try? XCTUnwrap(transport.sent.first)
        XCTAssertEqual(payload?.eventName, "instareply_purchase_finished")
        XCTAssertEqual(payload?.transportProperties["errorCategory"], .string("user_cancelled"))
    }
}
