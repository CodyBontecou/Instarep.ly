//
//  PurchaseManager.swift
//  Instarep.ly
//
//  StoreKit 2 manager for the one-time unlimited replies unlock.
//

import Combine
import Foundation
import os.log
import StoreKit


// MARK: - StoreKit seam

/// A verified transaction, reduced to what the unlock logic needs.
nonisolated struct StoreEntitlement: Sendable {
    let productID: String
    let isRevoked: Bool
    let finish: @Sendable () async -> Void

    init(productID: String, isRevoked: Bool, finish: @escaping @Sendable () async -> Void = {}) {
        self.productID = productID
        self.isRevoked = isRevoked
        self.finish = finish
    }
}

nonisolated enum StoreEntitlementResult: Sendable {
    case verified(StoreEntitlement)
    case unverified(Error)
}

nonisolated enum StorePurchaseOutcome: Sendable {
    case success(StoreEntitlement)
    case cancelled
    case pending
}

/// The StoreKit calls PurchaseManager depends on, so tests can fake them.
nonisolated protocol PurchaseStore: Sendable {
    /// Display price of the unlimited product, or nil when the store has no such product.
    func loadUnlimitedProductPrice() async throws -> String?
    /// Throws store errors and verification failures.
    func purchaseUnlimited() async throws -> StorePurchaseOutcome
    func sync() async throws
    func currentEntitlements() async -> [StoreEntitlementResult]
    func updates() -> AsyncStream<StoreEntitlementResult>
}

actor StoreKitPurchaseStore: PurchaseStore {
    private var product: Product?

    func loadUnlimitedProductPrice() async throws -> String? {
        let products = try await Product.products(for: [MonetizationConstants.unlimitedProductID])
        product = products.first
        return product?.displayPrice
    }

    func purchaseUnlimited() async throws -> StorePurchaseOutcome {
        if product == nil { _ = try await loadUnlimitedProductPrice() }
        guard let product else { throw StoreKitPurchaseStoreError.productUnavailable }

        switch try await product.purchase() {
        case .success(let result):
            return .success(Self.entitlement(from: try Self.verify(result)))
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            throw StoreKitPurchaseStoreError.unknownResult
        }
    }

    func sync() async throws {
        try await store.sync()
    }

    func currentEntitlements() async -> [StoreEntitlementResult] {
        var results: [StoreEntitlementResult] = []
        for result in await store.currentEntitlements() {
            results.append(Self.map(result))
        }
        return results
    }

    nonisolated func updates() -> AsyncStream<StoreEntitlementResult> {
        AsyncStream { continuation in
            let task = Task {
                for await result in store.updates() {
                    continuation.yield(Self.map(result))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func map(_ result: VerificationResult<Transaction>) -> StoreEntitlementResult {
        switch result {
        case .verified(let transaction):
            return .verified(entitlement(from: transaction))
        case .unverified(_, let error):
            return .unverified(error)
        }
    }

    private static func verify(_ result: VerificationResult<Transaction>) throws -> Transaction {
        switch result {
        case .verified(let transaction): return transaction
        case .unverified(_, let error): throw error
        }
    }

    private static func entitlement(from transaction: Transaction) -> StoreEntitlement {
        StoreEntitlement(
            productID: transaction.productID,
            isRevoked: transaction.revocationDate != nil,
            finish: { await transaction.finish() }
        )
    }
}

nonisolated enum StoreKitPurchaseStoreError: LocalizedError {
    case productUnavailable
    case unknownResult

    var errorDescription: String? {
        switch self {
        case .productUnavailable: return "The unlimited unlock product is unavailable."
        case .unknownResult: return "The App Store returned an unknown purchase result."
        }
    }
}

@MainActor
final class PurchaseManager: ObservableObject {
    static let shared = PurchaseManager()

    /// Display price of the unlimited product once the store has returned it.
    @Published private(set) var unlimitedProductPrice: String?
    @Published private(set) var accessSnapshot: FreemiumAccessSnapshot
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRestoring = false
    @Published var errorMessage: String?

    private let logger = Logger(subsystem: "com.isotech.InstaReply", category: "Purchases")
    private let analytics: OnboardingAnalyticsClient
    private let store: PurchaseStore
    private let access: FreemiumAccessControlling
    private var transactionUpdatesTask: Task<Void, Never>?

    var hasUnlockedUnlimited: Bool {
        accessSnapshot.hasUnlockedUnlimited
    }

    var remainingFreeGenerations: Int {
        accessSnapshot.remainingFreeGenerations
    }

    var unlockPriceText: String {
        unlimitedProductPrice ?? "$9.99"
    }

    var analyticsQuotaState: OnboardingAnalyticsQuotaState {
        accessSnapshot.onboardingAnalyticsQuotaState
    }

    private convenience init() {
        self.init(store: StoreKitPurchaseStore(), access: FreemiumAccessManager.shared, analytics: .shared)
    }

    init(
        store: PurchaseStore,
        access: FreemiumAccessControlling,
        analytics: OnboardingAnalyticsClient,
        configureOnInit: Bool = true
    ) {
        self.store = store
        self.access = access
        self.analytics = analytics
        self.accessSnapshot = access.snapshot()
        transactionUpdatesTask = listenForTransactions()
        if configureOnInit {
            Task {
                await configure()
            }
        }
    }

    deinit {
        transactionUpdatesTask?.cancel()
    }

    func configure() async {
        refreshAccessSnapshot()
        await refreshPurchasedEntitlements()
        await loadProductsIfNeeded()
    }

    func refreshAccessSnapshot() {
        accessSnapshot = access.snapshot()
    }

    func loadProductsIfNeeded(force: Bool = false) async {
        guard force || unlimitedProductPrice == nil else { return }

        isLoadingProducts = true
        errorMessage = nil
        defer { isLoadingProducts = false }

        do {
            unlimitedProductPrice = try await store.loadUnlimitedProductPrice()

            if let unlimitedProductPrice {
                logger.info("Loaded StoreKit product: \(MonetizationConstants.unlimitedProductID, privacy: .public) at \(unlimitedProductPrice, privacy: .public)")
            } else {
                logger.error("StoreKit product unavailable: \(MonetizationConstants.unlimitedProductID, privacy: .public)")
                errorMessage = "Unlimited unlock is unavailable. Confirm the \(MonetizationConstants.unlimitedProductID) product exists in App Store Connect."
            }
        } catch {
            logger.error("Product load failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = "Couldn't load purchases: \(error.localizedDescription)"
        }
    }

    func purchaseUnlimited(context: OnboardingAnalyticsPaywallContext = .settings) async {
        if unlimitedProductPrice == nil {
            await loadProductsIfNeeded(force: true)
        }

        guard unlimitedProductPrice != nil else {
            analytics.trackPurchaseFinished(
                outcome: .failed,
                context: context,
                errorCategory: .storeUnavailable,
                quotaState: analyticsQuotaState
            )
            return
        }

        analytics.trackPurchaseStarted(context: context, quotaState: analyticsQuotaState)

        isPurchasing = true
        errorMessage = nil
        defer { isPurchasing = false }

        do {
            let result = try await store.purchaseUnlimited()

            switch result {
            case .success(let transaction):
                logger.info("Purchase verified for product: \(transaction.productID, privacy: .public)")
                try apply(transaction: transaction)
                analytics.trackPurchaseFinished(
                    outcome: .succeeded,
                    context: context,
                    quotaState: analyticsQuotaState
                )
                await transaction.finish()
            case .userCancelled:
                analytics.trackPurchaseFinished(
                    outcome: .cancelled,
                    context: context,
                    errorCategory: .userCancelled,
                    quotaState: analyticsQuotaState
                )
            case .pending:
                analytics.trackPurchaseFinished(
                    outcome: .pending,
                    context: context,
                    errorCategory: .pending,
                    quotaState: analyticsQuotaState
                )
            }
        } catch {
            logger.error("Purchase failed: \(error.localizedDescription, privacy: .public)")
            analytics.trackPurchaseFinished(
                outcome: .failed,
                context: context,
                errorCategory: analyticsErrorCategory(for: error),
                quotaState: analyticsQuotaState
            )
            errorMessage = "Purchase failed: \(error.localizedDescription)"
        }
    }

    func restorePurchases(context: OnboardingAnalyticsPaywallContext = .settings) async {
        analytics.trackRestoreStarted(context: context, quotaState: analyticsQuotaState)

        isRestoring = true
        errorMessage = nil
        defer { isRestoring = false }

        do {
            try await AppStore.sync()
            logger.info("App Store purchase sync completed")
            await refreshPurchasedEntitlements()

            if hasUnlockedUnlimited {
                analytics.trackRestoreFinished(
                    outcome: .succeeded,
                    context: context,
                    quotaState: analyticsQuotaState
                )
            } else {
                analytics.trackRestoreFinished(
                    outcome: .notFound,
                    context: context,
                    errorCategory: .storeUnavailable,
                    quotaState: analyticsQuotaState
                )
                errorMessage = "No previous unlimited unlock was found for this Apple ID."
            }
        } catch {
            logger.error("Restore failed: \(error.localizedDescription, privacy: .public)")
            analytics.trackRestoreFinished(
                outcome: .failed,
                context: context,
                errorCategory: analyticsErrorCategory(for: error),
                quotaState: analyticsQuotaState
            )
            errorMessage = "Restore failed: \(error.localizedDescription)"
        }
    }

    func refreshPurchasedEntitlements() async {
        for await result in Transaction.currentEntitlements {
            do {
                let transaction = try checkVerified(result)
                logger.info("Current entitlement verified for product: \(transaction.productID, privacy: .public)")
                try apply(transaction: transaction)
            } catch {
                errorMessage = "Couldn't verify purchase: \(error.localizedDescription)"
            }
        }

        refreshAccessSnapshot()
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task { [weak self, store] in
            for await result in Transaction.updates {
                guard let self else { return }

                do {
                    let transaction = try self.checkVerified(result)
                    try self.apply(transaction: transaction)
                    await transaction.finish()
                } catch {
                    self.logger.error("Purchase update verification failed: \(error.localizedDescription, privacy: .public)")
                    self.errorMessage = "Couldn't verify purchase update: \(error.localizedDescription)"
                }
            }
        }
    }

    private func apply(transaction: StoreEntitlement) throws {
        guard transaction.productID == MonetizationConstants.unlimitedProductID else { return }

        if !transaction.isRevoked {
            accessSnapshot = try access.unlockUnlimited()
        } else {
            accessSnapshot = try access.revokeUnlimitedUnlock()
        }
    }

    private func checkVerified(_ result: StoreEntitlementResult) throws -> StoreEntitlement {
        switch result {
        case .verified(let entitlement):
            return entitlement
        case .unverified(let error):
            throw error
        }
    }

    private func analyticsErrorCategory(for error: Error) -> OnboardingAnalyticsErrorCategory {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return .networkUnavailable
        }

        if nsError.domain == SKError.errorDomain,
           let code = SKError.Code(rawValue: nsError.code) {
            switch code {
            case .paymentCancelled:
                return .userCancelled
            case .paymentNotAllowed, .paymentInvalid:
                return .storeUnavailable
            case .storeProductNotAvailable:
                return .configurationUnavailable
            case .cloudServiceNetworkConnectionFailed:
                return .networkUnavailable
            default:
                return .unknown
            }
        }

        return .unknown
    }
}
