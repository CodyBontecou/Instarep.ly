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

@MainActor
final class PurchaseManager: ObservableObject {
    static let shared = PurchaseManager()

    @Published private(set) var unlimitedProduct: Product?
    @Published private(set) var accessSnapshot = FreemiumAccessManager.shared.snapshot()
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRestoring = false
    @Published var errorMessage: String?

    private let logger = Logger(subsystem: "com.isotech.InstaReply", category: "Purchases")
    private let analytics = OnboardingAnalyticsClient.shared
    private var transactionUpdatesTask: Task<Void, Never>?

    var hasUnlockedUnlimited: Bool {
        accessSnapshot.hasUnlockedUnlimited
    }

    var remainingFreeGenerations: Int {
        accessSnapshot.remainingFreeGenerations
    }

    var unlockPriceText: String {
        unlimitedProduct?.displayPrice ?? "$9.99"
    }

    var analyticsQuotaState: OnboardingAnalyticsQuotaState {
        accessSnapshot.onboardingAnalyticsQuotaState
    }

    private init() {
        transactionUpdatesTask = listenForTransactions()
        Task {
            await configure()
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
        accessSnapshot = FreemiumAccessManager.shared.snapshot()
    }

    func loadProductsIfNeeded(force: Bool = false) async {
        guard force || unlimitedProduct == nil else { return }

        isLoadingProducts = true
        errorMessage = nil
        defer { isLoadingProducts = false }

        do {
            let products = try await Product.products(for: [MonetizationConstants.unlimitedProductID])
            unlimitedProduct = products.first

            if let unlimitedProduct {
                logger.info("Loaded StoreKit product: \(unlimitedProduct.id, privacy: .public) at \(unlimitedProduct.displayPrice, privacy: .public)")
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
        if unlimitedProduct == nil {
            await loadProductsIfNeeded(force: true)
        }

        guard let product = unlimitedProduct else {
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
            let result = try await product.purchase()

            switch result {
            case .success(let verificationResult):
                let transaction = try checkVerified(verificationResult)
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
            @unknown default:
                analytics.trackPurchaseFinished(
                    outcome: .failed,
                    context: context,
                    errorCategory: .unknown,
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
        Task { [weak self] in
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

    private func apply(transaction: Transaction) throws {
        guard transaction.productID == MonetizationConstants.unlimitedProductID else { return }

        if transaction.revocationDate == nil {
            accessSnapshot = try FreemiumAccessManager.shared.unlockUnlimited()
        } else {
            accessSnapshot = try FreemiumAccessManager.shared.revokeUnlimitedUnlock()
        }
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let safe):
            return safe
        case .unverified(_, let error):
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
