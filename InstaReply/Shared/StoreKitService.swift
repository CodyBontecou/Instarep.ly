//
//  StoreKitService.swift
//  Instarep.ly
//
//  Service for handling native StoreKit2 subscriptions
//

import Foundation
import StoreKit

@MainActor
class StoreKitService: ObservableObject {
    static let shared = StoreKitService()

    // Published properties for UI binding
    @Published var isSubscribed: Bool = false
    @Published var subscriptionTier: SubscriptionTier = .free
    @Published var expirationDate: Date?
    @Published var products: [Product] = []

    // Product IDs - must match App Store Connect
    private let productIds: Set<String> = [
        "premium_monthly",
        "premium_yearly"
    ]

    // Task to listen for transaction updates
    private var updateListenerTask: Task<Void, Error>?

    private init() {}

    deinit {
        updateListenerTask?.cancel()
    }

    // MARK: - Configuration

    func configure() async {
        // Start listening for transaction updates
        updateListenerTask = listenForTransactions()

        // Load products
        await loadProducts()

        // Check current subscription status
        await refreshSubscriptionStatus()

        print("[StoreKit] Service configured")
    }

    // MARK: - Load Products

    func loadProducts() async {
        do {
            let products = try await Product.products(for: productIds)
            self.products = products.sorted { product1, product2 in
                // Sort monthly first, then yearly
                if product1.id.contains("monthly") { return true }
                if product2.id.contains("monthly") { return false }
                return product1.price < product2.price
            }
            print("[StoreKit] Loaded \(products.count) products")
        } catch {
            print("[StoreKit] Failed to load products: \(error.localizedDescription)")
        }
    }

    // MARK: - Purchase

    func purchase(product: Product) async throws -> Transaction {
        // Start the purchase
        let result = try await product.purchase()

        switch result {
        case .success(let verification):
            // Verify the transaction
            let transaction = try checkVerified(verification)

            // Update subscription status
            await refreshSubscriptionStatus()

            // Notify backend of purchase
            await notifyBackendOfPurchase(transaction: transaction)

            // Finish the transaction
            await transaction.finish()

            print("[StoreKit] Purchase successful: \(transaction.productID)")
            return transaction

        case .userCancelled:
            print("[StoreKit] Purchase cancelled by user")
            throw SubscriptionError.purchaseCancelled

        case .pending:
            print("[StoreKit] Purchase pending approval")
            throw SubscriptionError.purchasePending

        @unknown default:
            print("[StoreKit] Unknown purchase result")
            throw SubscriptionError.unknownError
        }
    }

    // MARK: - Restore Purchases

    func restorePurchases() async throws {
        // Sync with App Store
        try await AppStore.sync()

        // Refresh subscription status
        await refreshSubscriptionStatus()

        print("[StoreKit] Purchases restored")
    }

    // MARK: - Check Subscription Status

    func refreshSubscriptionStatus() async {
        var foundActiveSub = false
        var latestExpiration: Date?

        // Check all current entitlements
        for await result in Transaction.currentEntitlements {
            do {
                let transaction = try checkVerified(result)

                // Check if this is a subscription (not consumable)
                if let subscriptionStatus = try await transaction.subscriptionStatus {
                    // Check if subscription is active
                    if subscriptionStatus.state == .subscribed ||
                       subscriptionStatus.state == .inGracePeriod {
                        foundActiveSub = true

                        // Get expiration date from renewal info
                        if let renewalInfo = try await subscriptionStatus.renewalInfo.payloadValue {
                            latestExpiration = renewalInfo.expirationDate
                        }

                        print("[StoreKit] Active subscription found: \(transaction.productID)")
                    }
                }
            } catch {
                print("[StoreKit] Failed to verify transaction: \(error)")
            }
        }

        // Update published properties
        self.isSubscribed = foundActiveSub
        self.subscriptionTier = foundActiveSub ? .premium : .free
        self.expirationDate = latestExpiration

        print("[StoreKit] Subscription status: \(subscriptionTier.rawValue)")
        print("[StoreKit] Expires: \(latestExpiration?.description ?? "N/A")")
    }

    // MARK: - Reset Subscription Status

    /// Reset subscription status to free tier. Call this when user signs out.
    func resetSubscriptionStatus() {
        self.isSubscribed = false
        self.subscriptionTier = .free
        self.expirationDate = nil
        print("[StoreKit] Subscription status reset to free tier")
    }

    // MARK: - Transaction Listener

    private func listenForTransactions() -> Task<Void, Error> {
        return Task.detached {
            // Listen for transaction updates
            for await result in Transaction.updates {
                do {
                    let transaction = try self.checkVerified(result)

                    // Refresh subscription status on main actor
                    await MainActor.run {
                        Task {
                            await self.refreshSubscriptionStatus()
                        }
                    }

                    // Notify backend
                    await self.notifyBackendOfPurchase(transaction: transaction)

                    // Finish the transaction
                    await transaction.finish()

                    print("[StoreKit] Transaction update processed: \(transaction.productID)")
                } catch {
                    print("[StoreKit] Failed to handle transaction update: \(error)")
                }
            }
        }
    }

    // MARK: - Verification

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            // This transaction failed verification
            print("[StoreKit] Transaction failed verification")
            throw SubscriptionError.failedVerification

        case .verified(let safe):
            // Transaction is verified
            return safe
        }
    }

    // MARK: - Backend Notification

    private func notifyBackendOfPurchase(transaction: Transaction) async {
        // Get the receipt data
        guard let appStoreReceiptURL = Bundle.main.appStoreReceiptURL,
              let receiptData = try? Data(contentsOf: appStoreReceiptURL) else {
            print("[StoreKit] No receipt data available")
            return
        }

        let receiptString = receiptData.base64EncodedString()

        // Get user ID from AuthService
        guard let userId = AuthService.shared.currentUser?.id else {
            print("[StoreKit] No user ID available")
            return
        }

        // Send to backend
        do {
            let url = URL(string: "\(AppConfig.apiBaseURL)/api/apple-receipt")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            if let token = AuthService.shared.currentToken {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }

            let body: [String: Any] = [
                "userId": userId,
                "receipt": receiptString,
                "transactionId": String(transaction.id),
                "productId": transaction.productID
            ]

            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (_, response) = try await URLSession.shared.data(for: request)

            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
                print("[StoreKit] Backend notified of purchase")
            } else {
                print("[StoreKit] Backend notification failed")
            }
        } catch {
            print("[StoreKit] Failed to notify backend: \(error)")
        }
    }

    // MARK: - Manage Subscriptions

    func showManageSubscriptions() async {
        if let windowScene = await UIApplication.shared.connectedScenes.first as? UIWindowScene {
            do {
                try await AppStore.showManageSubscriptions(in: windowScene)
            } catch {
                // Fallback to App Store URL
                if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                    await UIApplication.shared.open(url)
                }
            }
        }
    }
}

// MARK: - Models

enum SubscriptionTier: String {
    case free = "free"
    case premium = "premium"

    var displayName: String {
        switch self {
        case .free:
            return "Free"
        case .premium:
            return "Premium"
        }
    }

    var usageLimit: Int {
        switch self {
        case .free:
            return 30 // 30 requests per month
        case .premium:
            return 1000 // 1000 requests per month
        }
    }

    var features: [String] {
        switch self {
        case .free:
            return [
                "30 AI replies per month",
                "8 preset styles",
                "Auto-generate on paste",
                "Max 280 characters"
            ]
        case .premium:
            return [
                "1000 AI replies per month",
                "All preset styles",
                "Custom prompt instructions",
                "Unlimited custom presets",
                "Up to 2000 characters",
                "Priority support",
                "Usage analytics"
            ]
        }
    }
}

enum SubscriptionError: LocalizedError {
    case purchaseCancelled
    case purchasePending
    case unknownError
    case notConfigured
    case failedVerification

    var errorDescription: String? {
        switch self {
        case .purchaseCancelled:
            return "Purchase was cancelled"
        case .purchasePending:
            return "Purchase is pending approval"
        case .unknownError:
            return "An unknown error occurred"
        case .notConfigured:
            return "StoreKit is not configured"
        case .failedVerification:
            return "Transaction failed verification"
        }
    }
}

// MARK: - Product Extension for Easy Access

extension Product {
    var localizedPeriodString: String {
        guard let subscription = self.subscription else {
            return "one-time"
        }

        let period = subscription.subscriptionPeriod
        switch period.unit {
        case .day:
            return "per \(period.value) day\(period.value > 1 ? "s" : "")"
        case .week:
            return "per \(period.value) week\(period.value > 1 ? "s" : "")"
        case .month:
            return "per \(period.value) month\(period.value > 1 ? "s" : "")"
        case .year:
            return "per \(period.value) year\(period.value > 1 ? "s" : "")"
        @unknown default:
            return ""
        }
    }

    var displayName: String {
        guard let subscription = self.subscription else {
            return self.displayName
        }

        let period = subscription.subscriptionPeriod
        switch period.unit {
        case .month where period.value == 1:
            return "Monthly"
        case .year where period.value == 1:
            return "Annual"
        default:
            return self.displayName
        }
    }

    var isMonthly: Bool {
        guard let subscription = self.subscription else { return false }
        return subscription.subscriptionPeriod.unit == .month &&
               subscription.subscriptionPeriod.value == 1
    }

    var isYearly: Bool {
        guard let subscription = self.subscription else { return false }
        return subscription.subscriptionPeriod.unit == .year &&
               subscription.subscriptionPeriod.value == 1
    }
}
