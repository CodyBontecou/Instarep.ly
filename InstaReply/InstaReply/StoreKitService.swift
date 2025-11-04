//
//  StoreKitService.swift
//  Instarep.ly
//
//  Service for handling StoreKit operations and subscription management
//

import Foundation
import StoreKit
import Combine

@MainActor
class StoreKitService: ObservableObject {
    static let shared = StoreKitService()

    @Published var products: [Product] = []
    @Published var isSubscribed = false
    @Published var isLoadingProducts = false
    @Published var productLoadError: String?

    private var updateListenerTask: Task<Void, Error>?
    private let productIDs: Set<String> = [
        "premium_monthly",
        "premium_yearly"
    ]
    
    private init() {
        // Start listening for transaction updates
        updateListenerTask = listenForTransactions()
    }
    
    deinit {
        updateListenerTask?.cancel()
    }
    
    // MARK: - Configuration
    
    func configure() async {
        await loadProducts()
        await updateSubscriptionStatus()
    }
    
    // MARK: - Product Loading

    func loadProducts() async {
        isLoadingProducts = true
        productLoadError = nil

        print("🔍 Attempting to load products for IDs: \(productIDs)")
        print("🔍 Bundle ID: \(Bundle.main.bundleIdentifier ?? "unknown")")

        do {
            let storeProducts = try await Product.products(for: productIDs)

            print("✅ StoreKit returned \(storeProducts.count) products")
            for product in storeProducts {
                print("   - \(product.id): \(product.displayName) - \(product.displayPrice)")
            }

            // Sort products: monthly first, then yearly
            let sortedProducts = storeProducts.sorted { product1, product2 in
                if product1.isMonthly && !product2.isMonthly {
                    return true
                } else if !product1.isMonthly && product2.isMonthly {
                    return false
                } else {
                    return product1.price < product2.price
                }
            }

            self.products = sortedProducts

            // Check if products are empty (might mean not configured in App Store Connect)
            if sortedProducts.isEmpty {
                productLoadError = "No products found. Ensure products 'premium_monthly' and 'premium_yearly' are configured in App Store Connect for bundle ID: \(Bundle.main.bundleIdentifier ?? "unknown")"
                print("⚠️ No products found for IDs: \(productIDs)")
                print("⚠️ This usually means:")
                print("   1. Product IDs don't match App Store Connect")
                print("   2. Products aren't in 'Ready to Submit' status")
                print("   3. Bundle ID doesn't match")
                print("   4. Paid Apps agreement not signed")
            }

            isLoadingProducts = false
        } catch {
            print("❌ Failed to load products: \(error)")
            print("❌ Error details: \((error as NSError).domain) - \((error as NSError).code)")
            print("❌ Description: \(error.localizedDescription)")
            productLoadError = "Failed to load subscription options: \(error.localizedDescription)"
            isLoadingProducts = false
        }
    }
    
    // MARK: - Purchasing
    
    func purchase(product: Product) async throws -> Transaction {
        let result = try await product.purchase()

        switch result {
        case .success(let verification):
            let transaction = try checkVerified(verification)
            await updateSubscriptionStatus()
            await syncSubscriptionWithBackend()
            await transaction.finish()
            return transaction

        case .userCancelled:
            throw SubscriptionError.purchaseCancelled

        case .pending:
            throw SubscriptionError.purchasePending

        @unknown default:
            throw SubscriptionError.purchaseFailed
        }
    }
    
    // MARK: - Restore Purchases
    
    func restorePurchases() async throws {
        try await AppStore.sync()
        await updateSubscriptionStatus()
        await syncSubscriptionWithBackend()

        if !isSubscribed {
            throw SubscriptionError.noActiveSubscription
        }
    }
    
    // MARK: - Subscription Status

    func updateSubscriptionStatus() async {
        var currentEntitlements: [String] = []

        do {
            // Check current entitlements
            for await result in Transaction.currentEntitlements {
                do {
                    let transaction = try checkVerified(result)

                    // Check if transaction is for a subscription and not expired
                    if let expirationDate = transaction.expirationDate,
                       expirationDate > Date() {
                        currentEntitlements.append(transaction.productID)
                    } else if transaction.expirationDate == nil {
                        // Non-consumable or active subscription
                        currentEntitlements.append(transaction.productID)
                    }
                } catch {
                    // Silently handle verification errors - common in sandbox
                    continue
                }
            }
        } catch let error as NSError {
            // Silently handle authentication errors in sandbox mode
            // These are expected when StoreKit can't authenticate silently
            if error.domain == "ASDErrorDomain" || error.domain == "AMSErrorDomain" {
                // Sandbox authentication error - ignore
            } else {
                // Log unexpected errors for debugging
                print("Unexpected error enumerating transactions: \(error)")
            }
        } catch {
            // Handle any other errors silently
        }

        // Update subscription status
        isSubscribed = !currentEntitlements.isEmpty
    }

    /// Syncs the subscription status with the backend immediately after purchase
    /// This ensures usage stats update without waiting for Apple webhooks
    func syncSubscriptionWithBackend() async {
        do {
            print("🔄 Syncing subscription status with backend...")

            let storage = AppGroupStorage.shared
            guard let token = storage.getAuthToken() else {
                print("⚠️ No auth token available for sync")
                return
            }

            let backendURL = "https://instareply-backend.vercel.app"
            guard let url = URL(string: "\(backendURL)/api/sync-subscription") else {
                print("⚠️ Invalid sync URL")
                return
            }

            let requestBody = ["hasActiveSubscription": isSubscribed]

            var urlRequest = URLRequest(url: url)
            urlRequest.httpMethod = "POST"
            urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            urlRequest.httpBody = try JSONEncoder().encode(requestBody)

            let (_, response) = try await URLSession.shared.data(for: urlRequest)

            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
                print("✅ Subscription synced successfully with backend")
            } else {
                print("⚠️ Backend sync returned non-200 status")
            }
        } catch {
            // Log but don't throw - Apple webhooks will eventually sync
            print("⚠️ Failed to sync subscription with backend: \(error)")
            print("   Webhooks will update the backend tier asynchronously")
        }
    }

    /// Alias for updateSubscriptionStatus() - used by AuthService
    func refreshSubscriptionStatus() async {
        await updateSubscriptionStatus()
    }

    // MARK: - Transaction Verification
    
    nonisolated private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw SubscriptionError.transactionVerificationFailed
        case .verified(let safe):
            return safe
        }
    }
    
    // MARK: - Transaction Listener

    private func listenForTransactions() -> Task<Void, Error> {
        return Task.detached {
            do {
                // Listen for transaction updates
                for await result in Transaction.updates {
                    do {
                        let transaction = try self.checkVerified(result)

                        await self.updateSubscriptionStatus()

                        await transaction.finish()
                    } catch {
                        // Silently handle verification errors - common in sandbox
                        continue
                    }
                }
            } catch let error as NSError {
                // Silently handle authentication errors in sandbox mode
                if error.domain == "ASDErrorDomain" || error.domain == "AMSErrorDomain" {
                    // Sandbox authentication error - ignore
                    // Task will exit, but app continues to function
                } else {
                    // Log unexpected errors for debugging
                    print("Unexpected error listening for transactions: \(error)")
                }
            } catch {
                // Handle any other errors silently
            }
        }
    }
}

// MARK: - Subscription Error

enum SubscriptionError: LocalizedError, Equatable {
    case purchaseFailed
    case purchaseCancelled
    case purchasePending
    case noActiveSubscription
    case transactionVerificationFailed
    
    var errorDescription: String? {
        switch self {
        case .purchaseFailed:
            return "Purchase failed. Please try again."
        case .purchaseCancelled:
            return "Purchase was cancelled."
        case .purchasePending:
            return "Purchase is pending approval."
        case .noActiveSubscription:
            return "No active subscription found."
        case .transactionVerificationFailed:
            return "Transaction verification failed."
        }
    }
}

// MARK: - Product Extensions

extension Product {
    var isMonthly: Bool {
        return id.contains("monthly")
    }
    
    var isYearly: Bool {
        return id.contains("yearly")
    }
    
    var localizedPeriodString: String {
        if isMonthly {
            return "per month"
        } else if isYearly {
            return "per year"
        } else {
            return ""
        }
    }
}