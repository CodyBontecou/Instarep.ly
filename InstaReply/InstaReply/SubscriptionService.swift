import Combine
import Foundation
import StoreKit

/// Manages subscription state using StoreKit 2
@MainActor
class SubscriptionService: ObservableObject {
    static let shared = SubscriptionService()

    /// Whether the user has an active subscription
    @Published private(set) var isSubscribed: Bool = false

    /// Available subscription products
    @Published private(set) var products: [Product] = []

    /// Whether a purchase is in progress
    @Published private(set) var isPurchasing: Bool = false

    /// Error message to display
    @Published var errorMessage: String?

    /// Product identifiers for subscriptions
    private let productIds = ["premium_monthly", "premium_yearly"]

    /// Task for listening to transaction updates
    private var transactionListener: Task<Void, Error>?

    private init() {}

    // MARK: - Product Loading

    /// Load available subscription products from the App Store
    func loadProducts() async {
        do {
            let storeProducts = try await Product.products(for: productIds)
            // Sort by price (monthly first, then yearly)
            products = storeProducts.sorted { $0.price < $1.price }
            print("[SubscriptionService] Loaded \(products.count) products")
        } catch {
            print("[SubscriptionService] Failed to load products: \(error)")
            errorMessage = "Failed to load subscription options"
        }
    }

    // MARK: - Entitlements

    /// Check current subscription entitlements
    func checkEntitlements() async {
        var hasActiveSubscription = false
        var latestExpirationDate: Date? = nil

        // Iterate through all current entitlements
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else {
                continue
            }

            // Check if this is one of our subscription products
            if productIds.contains(transaction.productID) {
                // Verify the subscription is still valid
                if transaction.revocationDate == nil {
                    hasActiveSubscription = true
                    latestExpirationDate = transaction.expirationDate
                    // Sync with backend
                    await syncWithBackend(transaction)
                }
            }
        }

        isSubscribed = hasActiveSubscription

        // Save subscription status to AppGroupStorage for keyboard fallback
        AppGroupStorage.shared.saveSubscriptionStatus(
            isActive: hasActiveSubscription,
            expiresAt: latestExpirationDate
        )

        print("[SubscriptionService] Subscription status: \(isSubscribed), expires: \(latestExpirationDate?.description ?? "nil")")
    }

    // MARK: - Purchase

    /// Purchase a subscription product
    func purchase(_ product: Product) async throws {
        isPurchasing = true
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()

            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    throw SubscriptionError.verificationFailed
                }

                // Sync with backend
                await syncWithBackend(transaction)

                // Finish the transaction
                await transaction.finish()

                // Update subscription status
                isSubscribed = true

                // Save to AppGroupStorage for keyboard fallback
                AppGroupStorage.shared.saveSubscriptionStatus(
                    isActive: true,
                    expiresAt: transaction.expirationDate
                )

                print("[SubscriptionService] Purchase successful: \(product.id)")

            case .userCancelled:
                print("[SubscriptionService] User cancelled purchase")
                throw SubscriptionError.cancelled

            case .pending:
                print("[SubscriptionService] Purchase pending")
                throw SubscriptionError.pending

            @unknown default:
                throw SubscriptionError.unknown
            }
        } catch let error as SubscriptionError {
            throw error
        } catch {
            print("[SubscriptionService] Purchase failed: \(error)")
            throw SubscriptionError.purchaseFailed(error)
        }
    }

    // MARK: - Restore

    /// Restore previous purchases
    func restore() async throws {
        do {
            // Sync with App Store to get latest transactions
            try await AppStore.sync()

            // Check entitlements after sync
            await checkEntitlements()

            if !isSubscribed {
                throw SubscriptionError.noSubscriptionFound
            }

            print("[SubscriptionService] Restore successful")
        } catch let error as SubscriptionError {
            throw error
        } catch {
            print("[SubscriptionService] Restore failed: \(error)")
            throw SubscriptionError.restoreFailed(error)
        }
    }

    // MARK: - Backend Sync

    /// Track if last sync was successful
    @Published private(set) var lastSyncSuccessful: Bool = false

    /// Sync transaction with backend server
    func syncWithBackend(_ transaction: Transaction) async {
        do {
            // Calculate expiration date from transaction
            let expiresAt: String?
            if let expirationDate = transaction.expirationDate {
                let formatter = ISO8601DateFormatter()
                expiresAt = formatter.string(from: expirationDate)
            } else {
                expiresAt = nil
            }

            let deviceId = AppGroupStorage.shared.getDeviceID()
            print("[SubscriptionService] Syncing subscription to backend...")
            print("[SubscriptionService] Device ID: \(deviceId)")
            print("[SubscriptionService] Product ID: \(transaction.productID)")
            print("[SubscriptionService] Original Transaction ID: \(transaction.originalID)")
            print("[SubscriptionService] Expires At: \(expiresAt ?? "nil")")

            let request = VerifySubscriptionRequest(
                deviceId: deviceId,
                originalTransactionId: String(transaction.originalID),
                productId: transaction.productID,
                expiresAt: expiresAt
            )

            let response: VerifySubscriptionResponse = try await APIClient.shared.post(
                path: "/api/verify-subscription",
                body: request
            )

            lastSyncSuccessful = response.success
            print("[SubscriptionService] Backend sync successful! Expires: \(response.expiresAt ?? "unknown")")
        } catch {
            lastSyncSuccessful = false
            // Log detailed error info
            print("[SubscriptionService] Backend sync FAILED!")
            print("[SubscriptionService] Error: \(error)")
            print("[SubscriptionService] Error type: \(type(of: error))")
            if let localizedError = error as? LocalizedError {
                print("[SubscriptionService] Localized description: \(localizedError.localizedDescription)")
                print("[SubscriptionService] Failure reason: \(localizedError.failureReason ?? "none")")
            }
        }
    }

    /// Force a sync of current entitlements - useful for retry
    func forceSyncEntitlements() async {
        print("[SubscriptionService] Force syncing entitlements...")
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else {
                continue
            }

            if productIds.contains(transaction.productID) {
                if transaction.revocationDate == nil {
                    await syncWithBackend(transaction)
                }
            }
        }
        print("[SubscriptionService] Force sync complete. Success: \(lastSyncSuccessful)")
    }

    // MARK: - Transaction Listener

    /// Start listening for transaction updates
    func listenForTransactions() {
        transactionListener = Task {
            for await result in Transaction.updates {
                guard case .verified(let transaction) = result else {
                    continue
                }

                // Check if this is one of our products
                if productIds.contains(transaction.productID) {
                    // Handle the transaction
                    if transaction.revocationDate != nil {
                        // Subscription was revoked
                        await MainActor.run {
                            isSubscribed = false
                            AppGroupStorage.shared.saveSubscriptionStatus(isActive: false, expiresAt: nil)
                        }
                    } else {
                        // Subscription is active
                        await syncWithBackend(transaction)
                        await MainActor.run {
                            isSubscribed = true
                            AppGroupStorage.shared.saveSubscriptionStatus(
                                isActive: true,
                                expiresAt: transaction.expirationDate
                            )
                        }
                    }

                    // Finish the transaction
                    await transaction.finish()
                }
            }
        }
    }

    /// Stop listening for transaction updates
    func stopListening() {
        transactionListener?.cancel()
        transactionListener = nil
    }

    deinit {
        transactionListener?.cancel()
    }
}

// MARK: - Supporting Types

enum SubscriptionError: LocalizedError {
    case verificationFailed
    case cancelled
    case pending
    case noSubscriptionFound
    case purchaseFailed(Error)
    case restoreFailed(Error)
    case unknown

    var errorDescription: String? {
        switch self {
        case .verificationFailed:
            return "Could not verify your purchase. Please try again."
        case .cancelled:
            return "Purchase was cancelled."
        case .pending:
            return "Purchase is pending approval."
        case .noSubscriptionFound:
            return "No previous subscription found."
        case .purchaseFailed(let error):
            return "Purchase failed: \(error.localizedDescription)"
        case .restoreFailed(let error):
            return "Restore failed: \(error.localizedDescription)"
        case .unknown:
            return "An unknown error occurred."
        }
    }
}

// MARK: - API Models

struct VerifySubscriptionRequest: Encodable {
    let deviceId: String
    let originalTransactionId: String
    let productId: String
    let expiresAt: String?
}

struct VerifySubscriptionResponse: Decodable {
    let success: Bool
    let expiresAt: String?
}

// MARK: - Product Extensions

extension Product {
    /// Formatted price with currency
    var formattedPrice: String {
        return displayPrice
    }

    /// Subscription period description
    var periodDescription: String {
        guard let subscription = subscription else { return "" }
        switch subscription.subscriptionPeriod.unit {
        case .day:
            return subscription.subscriptionPeriod.value == 1 ? "daily" : "\(subscription.subscriptionPeriod.value) days"
        case .week:
            return subscription.subscriptionPeriod.value == 1 ? "weekly" : "\(subscription.subscriptionPeriod.value) weeks"
        case .month:
            return subscription.subscriptionPeriod.value == 1 ? "monthly" : "\(subscription.subscriptionPeriod.value) months"
        case .year:
            return subscription.subscriptionPeriod.value == 1 ? "yearly" : "\(subscription.subscriptionPeriod.value) years"
        @unknown default:
            return ""
        }
    }
}
