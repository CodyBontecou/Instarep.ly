import XCTest
@testable import InstaReply

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

private struct StoreFailure: LocalizedError {
    var errorDescription: String? { "boom" }
}

private final class FakeStore: PurchaseStore, @unchecked Sendable {
    private let lock = NSLock()
    var price: String? = "$9.99"
    var loadError: Error?
    var purchaseResult: Result<StorePurchaseOutcome, Error> = .success(.cancelled)
    var syncError: Error?
    var entitlements: [StoreEntitlementResult] = []
    private(set) var purchaseCalls = 0
    private(set) var loadCalls = 0
    private var continuation: AsyncStream<StoreEntitlementResult>.Continuation?

    func loadUnlimitedProductPrice() async throws -> String? {
        lock.withLock { loadCalls += 1 }
        if let loadError { throw loadError }
        return price
    }

    func purchaseUnlimited() async throws -> StorePurchaseOutcome {
        lock.withLock { purchaseCalls += 1 }
        return try purchaseResult.get()
    }

    func sync() async throws {
        if let syncError { throw syncError }
    }

    func currentEntitlements() async -> [StoreEntitlementResult] { entitlements }

    func updates() -> AsyncStream<StoreEntitlementResult> {
        AsyncStream { continuation in
            lock.withLock { self.continuation = continuation }
        }
    }

    func emitUpdate(_ result: StoreEntitlementResult) { lock.withLock { continuation }?.yield(result) }
}

/// PurchaseManager against a fake StoreKit seam and fake quota store: no live App Store, no Keychain.
@MainActor
final class PurchaseManagerTests: XCTestCase {
    private let productID = MonetizationConstants.unlimitedProductID
    private var store: FakeStore!
    private var access: FakeAccess!
    private var transport: FakeTransport!
    private var analytics: OnboardingAnalyticsClient!
    private var manager: PurchaseManager!

    override func setUp() {
        super.setUp()
        store = FakeStore()
        access = FakeAccess(used: 20)
        transport = FakeTransport()
        manager = makeManager()
    }

    private func makeManager() -> PurchaseManager {
        analytics = .testClient(transport: transport)
        return PurchaseManager(
            store: store,
            access: access,
            analytics: analytics,
            configureOnInit: false
        )
    }

    private func verified(revoked: Bool = false, product: String? = nil, finished: Flag? = nil) -> StoreEntitlement {
        StoreEntitlement(productID: product ?? productID, isRevoked: revoked, finish: { finished?.set() })
    }

    private func waitUntil(_ condition: @escaping () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    // MARK: Products

    func testLoadProductsPublishesPrice() async {
        store.price = "€8.99"
        await manager.loadProductsIfNeeded()
        XCTAssertEqual(manager.unlockPriceText, "€8.99")
        XCTAssertNil(manager.errorMessage)
        XCTAssertFalse(manager.isLoadingProducts)
    }

    func testMissingProductShowsConfigurationError() async {
        store.price = nil
        await manager.loadProductsIfNeeded()
        XCTAssertEqual(manager.unlockPriceText, "$9.99", "falls back to the default price text")
        XCTAssertTrue(manager.errorMessage?.contains(productID) == true)
    }

    func testProductLoadFailureShowsError() async {
        store.loadError = StoreFailure()
        await manager.loadProductsIfNeeded()
        XCTAssertEqual(manager.errorMessage, "Couldn't load purchases: boom")
    }

    func testProductsAreNotReloadedUnlessForced() async {
        await manager.loadProductsIfNeeded()
        await manager.loadProductsIfNeeded()
        XCTAssertEqual(store.loadCalls, 1)
        await manager.loadProductsIfNeeded(force: true)
        XCTAssertEqual(store.loadCalls, 2)
    }

    // MARK: Purchase

    func testSuccessfulPurchaseUnlocksAndFinishesTransaction() async {
        let finished = Flag()
        store.purchaseResult = .success(.success(verified(finished: finished)))
        XCTAssertFalse(manager.hasUnlockedUnlimited)

        await manager.purchaseUnlimited()

        XCTAssertTrue(manager.hasUnlockedUnlimited)
        XCTAssertTrue(access.unlocked)
        XCTAssertTrue(finished.isSet)
        XCTAssertNil(manager.errorMessage)
        XCTAssertFalse(manager.isPurchasing)
        await transportFlush()
        XCTAssertEqual(transport.sent.last?.transportProperties["purchaseOutcome"], .string("succeeded"))
    }

    func testCancelledPurchaseDoesNotUnlockOrShowError() async {
        store.purchaseResult = .success(.cancelled)
        await manager.purchaseUnlimited()
        XCTAssertFalse(manager.hasUnlockedUnlimited)
        XCTAssertNil(manager.errorMessage)
        await transportFlush()
        XCTAssertEqual(transport.sent.last?.transportProperties["purchaseOutcome"], .string("cancelled"))
    }

    func testPendingPurchaseDoesNotUnlock() async {
        store.purchaseResult = .success(.pending)
        await manager.purchaseUnlimited()
        XCTAssertFalse(manager.hasUnlockedUnlimited)
        XCTAssertNil(manager.errorMessage)
        await transportFlush()
        XCTAssertEqual(transport.sent.last?.transportProperties["purchaseOutcome"], .string("pending"))
    }

    func testPurchaseErrorIsDisplayedAndDoesNotUnlock() async {
        store.purchaseResult = .failure(StoreFailure())
        await manager.purchaseUnlimited()
        XCTAssertFalse(manager.hasUnlockedUnlimited)
        XCTAssertEqual(manager.errorMessage, "Purchase failed: boom")
        XCTAssertFalse(manager.isPurchasing)
        await transportFlush()
        XCTAssertEqual(transport.sent.last?.transportProperties["purchaseOutcome"], .string("failed"))
    }

    func testNetworkPurchaseErrorIsCategorised() async {
        store.purchaseResult = .failure(URLError(.notConnectedToInternet))
        await manager.purchaseUnlimited()
        await transportFlush()
        XCTAssertEqual(transport.sent.last?.transportProperties["errorCategory"], .string("network_unavailable"))
    }

    func testPurchaseWithUnavailableProductNeverCallsStore() async {
        store.price = nil
        await manager.purchaseUnlimited()
        XCTAssertEqual(store.purchaseCalls, 0)
        XCTAssertFalse(manager.hasUnlockedUnlimited)
        await transportFlush()
        XCTAssertEqual(transport.sent.last?.transportProperties["errorCategory"], .string("store_unavailable"))
    }

    func testPurchaseOfOtherProductDoesNotUnlock() async {
        store.purchaseResult = .success(.success(verified(product: "com.example.other")))
        await manager.purchaseUnlimited()
        XCTAssertFalse(manager.hasUnlockedUnlimited)
    }

    // MARK: Restore

    func testRestoreUnlocksFromCurrentEntitlements() async {
        store.entitlements = [.verified(verified())]
        await manager.restorePurchases()
        XCTAssertTrue(manager.hasUnlockedUnlimited)
        XCTAssertNil(manager.errorMessage)
        XCTAssertFalse(manager.isRestoring)
        await transportFlush()
        XCTAssertEqual(transport.sent.last?.transportProperties["purchaseOutcome"], .string("succeeded"))
    }

    func testRestoreWithNothingToRestoreShowsMessage() async {
        await manager.restorePurchases()
        XCTAssertFalse(manager.hasUnlockedUnlimited)
        XCTAssertEqual(manager.errorMessage, "No previous unlimited unlock was found for this Apple ID.")
    }

    func testRestoreSyncFailureShowsError() async {
        store.syncError = StoreFailure()
        await manager.restorePurchases()
        XCTAssertEqual(manager.errorMessage, "Restore failed: boom")
        XCTAssertFalse(manager.hasUnlockedUnlimited)
    }

    // MARK: Entitlements

    func testVerifiedEntitlementUnlocks() async {
        store.entitlements = [.verified(verified())]
        await manager.refreshPurchasedEntitlements()
        XCTAssertTrue(manager.hasUnlockedUnlimited)
        XCTAssertEqual(manager.remainingFreeGenerations, Int.max)
    }

    func testRevokedEntitlementRelocks() async {
        access.unlocked = true
        manager.refreshAccessSnapshot()
        XCTAssertTrue(manager.hasUnlockedUnlimited)

        store.entitlements = [.verified(verified(revoked: true))]
        await manager.refreshPurchasedEntitlements()

        XCTAssertFalse(manager.hasUnlockedUnlimited)
        XCTAssertEqual(manager.remainingFreeGenerations, 0)
    }

    func testUnverifiedEntitlementDoesNotUnlockAndReportsError() async {
        store.entitlements = [.unverified(StoreFailure())]
        await manager.refreshPurchasedEntitlements()
        XCTAssertFalse(manager.hasUnlockedUnlimited)
        XCTAssertEqual(manager.errorMessage, "Couldn't verify purchase: boom")
    }

    func testUnrelatedEntitlementIsIgnored() async {
        store.entitlements = [.verified(verified(product: "com.example.other"))]
        await manager.refreshPurchasedEntitlements()
        XCTAssertFalse(manager.hasUnlockedUnlimited)
    }

    // MARK: Transaction updates

    func testTransactionUpdateUnlocksAndFinishes() async {
        let finished = Flag()
        // The listener subscribes asynchronously, so re-emit until it is applied.
        for _ in 0..<100 where !access.unlocked {
            store.emitUpdate(.verified(verified(finished: finished)))
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        await waitUntil { finished.isSet }
        XCTAssertTrue(manager.hasUnlockedUnlimited)
        XCTAssertTrue(finished.isSet)
    }

    func testUnverifiedTransactionUpdateReportsError() async {
        for _ in 0..<50 where manager.errorMessage == nil {
            store.emitUpdate(.unverified(StoreFailure()))
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(manager.errorMessage, "Couldn't verify purchase update: boom")
        XCTAssertFalse(manager.hasUnlockedUnlimited)
    }

    private func transportFlush() async {
        await analytics.flushAndWait()
    }
}
