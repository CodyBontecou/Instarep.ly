//
//  StoreKitService.swift
//  Instarep.ly
//
//  Service for handling native StoreKit2 consumable credit purchases
//

import Foundation
import StoreKit

@MainActor
class StoreKitService: ObservableObject {
    static let shared = StoreKitService()

    // Published properties for UI binding
    @Published var creditBalance: Int = 0
    @Published var products: [Product] = []
    @Published var isLoadingProducts: Bool = false
    @Published var productLoadError: String?

    // Product IDs - must match App Store Connect (consumable credits)
    private let productIds: Set<String> = [
        "credits_50",   // $0.99 for 50 credits
        "credits_1000"  // $9.99 for 1000 credits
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

        // Process any unfinished transactions
        await processUnfinishedTransactions()

        // Retry any pending syncs from previous failures
        await retryPendingSyncs()

        print("[StoreKit] Service configured")
    }

    // MARK: - Retry Pending Syncs

    func retryPendingSyncs() async {
        let pendingSyncs = PendingSyncQueue.shared.getPendingSync()

        guard !pendingSyncs.isEmpty else {
            print("[StoreKit] No pending syncs to retry")
            return
        }

        print("[StoreKit] Retrying \(pendingSyncs.count) pending sync(s)")

        for pendingSync in pendingSyncs {
            // Try to find the transaction in StoreKit's transaction history
            var foundTransaction: Transaction?

            for await result in Transaction.all {
                guard case .verified(let transaction) = result else { continue }

                if String(transaction.id) == pendingSync.transactionId {
                    foundTransaction = transaction
                    break
                }
            }

            if let transaction = foundTransaction {
                // Calculate credit amount from product ID
                let creditAmount: Int
                switch transaction.productID {
                case "credits_50":
                    creditAmount = 50
                case "credits_1000":
                    creditAmount = 1000
                default:
                    print("[StoreKit] Unknown product ID: \(transaction.productID)")
                    PendingSyncQueue.shared.remove(transactionId: pendingSync.transactionId)
                    continue
                }

                // Retry the sync
                await notifyBackendOfPurchase(transaction: transaction, creditAmount: creditAmount)
            } else {
                print("[StoreKit] Could not find transaction \(pendingSync.transactionId) in StoreKit history")
                // Remove from queue if transaction is too old (> 24 hours)
                let age = Date().timeIntervalSince1970 - pendingSync.timestamp
                if age > 86400 { // 24 hours
                    print("[StoreKit] Removing stale pending sync (age: \(Int(age/3600)) hours)")
                    PendingSyncQueue.shared.remove(transactionId: pendingSync.transactionId)
                }
            }
        }
    }

    // MARK: - Load Products

    func loadProducts() async {
        isLoadingProducts = true
        productLoadError = nil

        print("[StoreKit] 📦 Starting to load products: \(productIds)")

        do {
            let products = try await Product.products(for: productIds)
            self.products = products.sorted { $0.price < $1.price }
            isLoadingProducts = false
            print("[StoreKit] ✅ Loaded \(products.count) credit products: \(products.map { $0.id })")
        } catch {
            productLoadError = error.localizedDescription
            isLoadingProducts = false
            print("[StoreKit] Failed to load products: \(error.localizedDescription)")
        }
    }

    // MARK: - Purchase

    func purchase(product: Product) async throws -> Transaction {
        print("[StoreKit] 🛒 Starting purchase for product: \(product.id)")
        print("[StoreKit] Service instance: \(ObjectIdentifier(self))")
        print("[StoreKit] Product details: \(product.displayName) - \(product.displayPrice)")

        // Start the purchase
        print("[StoreKit] About to call product.purchase()...")
        let result = try await product.purchase()
        print("[StoreKit] ✅ Purchase result received: \(result)")

        switch result {
        case .success(let verification):
            // Verify the transaction
            let transaction = try checkVerified(verification)

            // Get credit amount from product
            let creditAmount = getCreditAmount(for: transaction.productID)

            // Notify backend of purchase and credit to account
            await notifyBackendOfPurchase(transaction: transaction, creditAmount: creditAmount)

            // Update local credit balance (will be synced from backend)
            creditBalance += creditAmount

            // Finish the transaction
            await transaction.finish()

            print("[StoreKit] Purchase successful: \(transaction.productID), credits: \(creditAmount)")
            return transaction

        case .userCancelled:
            print("[StoreKit] Purchase cancelled by user")
            throw CreditPurchaseError.purchaseCancelled

        case .pending:
            print("[StoreKit] Purchase pending approval")
            throw CreditPurchaseError.purchasePending

        @unknown default:
            print("[StoreKit] Unknown purchase result")
            throw CreditPurchaseError.unknownError
        }
    }

    // MARK: - Credit Calculation

    private func getCreditAmount(for productID: String) -> Int {
        switch productID {
        case "credits_50":
            return 50
        case "credits_1000":
            return 1000
        default:
            print("[StoreKit] Warning: Unknown product ID \(productID), defaulting to 0 credits")
            return 0
        }
    }

    // MARK: - Restore Purchases

    func restorePurchases() async throws {
        // Sync with App Store
        try await AppStore.sync()

        // Process any unfinished transactions
        await processUnfinishedTransactions()

        print("[StoreKit] Purchases restored and processed")
    }

    // MARK: - Process Unfinished Transactions

    private func processUnfinishedTransactions() async {
        // Check all current entitlements for consumables
        for await result in Transaction.currentEntitlements {
            do {
                let transaction = try checkVerified(result)

                // Only process consumable purchases (our credit packs)
                if transaction.productType == .consumable {
                    let creditAmount = getCreditAmount(for: transaction.productID)

                    // Notify backend to ensure credits are added
                    await notifyBackendOfPurchase(transaction: transaction, creditAmount: creditAmount)

                    // Finish the transaction
                    await transaction.finish()

                    print("[StoreKit] Processed unfinished transaction: \(transaction.productID), credits: \(creditAmount)")
                }
            } catch {
                print("[StoreKit] Failed to process transaction: \(error)")
            }
        }
    }

    // MARK: - Reset Credit Balance

    /// Reset credit balance. Call this when user signs out.
    func resetCreditBalance() {
        self.creditBalance = 0
        print("[StoreKit] Credit balance reset")
    }

    // MARK: - Transaction Listener

    private func listenForTransactions() -> Task<Void, Error> {
        return Task.detached {
            // Listen for transaction updates
            for await result in Transaction.updates {
                do {
                    let transaction = try self.checkVerified(result)

                    // Only process consumable purchases
                    if transaction.productType == .consumable {
                        let creditAmount = self.getCreditAmount(for: transaction.productID)

                        // Notify backend
                        await self.notifyBackendOfPurchase(transaction: transaction, creditAmount: creditAmount)

                        // Update local credit balance on main actor
                        await MainActor.run {
                            self.creditBalance += creditAmount
                        }

                        // Finish the transaction
                        await transaction.finish()

                        print("[StoreKit] Transaction update processed: \(transaction.productID), credits: \(creditAmount)")
                    }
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
            throw CreditPurchaseError.failedVerification

        case .verified(let safe):
            // Transaction is verified
            return safe
        }
    }

    // MARK: - Backend Notification

    private func notifyBackendOfPurchase(transaction: Transaction, creditAmount: Int) async {
        // Sync with App Store to refresh receipt with latest transactions
        print("[StoreKit] Syncing receipt with App Store...")
        do {
            try await AppStore.sync()
            print("[StoreKit] Receipt synced successfully")
        } catch {
            print("[StoreKit] ⚠️ Receipt sync failed: \(error)")
            // Continue anyway - receipt might still be valid
        }

        // Get the receipt data
        guard let appStoreReceiptURL = Bundle.main.appStoreReceiptURL,
              let receiptData = try? Data(contentsOf: appStoreReceiptURL) else {
            print("[StoreKit] No receipt data available")
            await persistFailedSync(transaction)
            return
        }

        let receiptString = receiptData.base64EncodedString()

        // Get user ID from AuthService
        guard let userId = AuthService.shared.currentUser?.id else {
            print("[StoreKit] No user ID available")
            await persistFailedSync(transaction)
            return
        }

        // Retry logic with exponential backoff
        let maxRetries = 3
        var attempt = 0

        while attempt < maxRetries {
            do {
                let url = APIConfig.endpoint("/api/credit-purchase")
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")

                // Get valid auth token (will refresh if expired)
                let token = try await TokenManager.shared.getValidToken()
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

                let body: [String: Any] = [
                    "userId": userId,
                    "receipt": receiptString,
                    "transactionId": String(transaction.id),
                    "productId": transaction.productID,
                    "creditAmount": creditAmount
                ]

                request.httpBody = try JSONSerialization.data(withJSONObject: body)

                let (data, response) = try await APIClient.shared.dataTask(for: request, retries: 1)

                if let httpResponse = response as? HTTPURLResponse {
                    print("[StoreKit] Backend response status: \(httpResponse.statusCode)")

                    if let responseString = String(data: data, encoding: .utf8) {
                        print("[StoreKit] Backend response: \(responseString)")
                    }

                    if httpResponse.statusCode == 200 {
                        print("[StoreKit] Backend credited \(creditAmount) credits for purchase")
                        // Success - remove from pending queue if it was there
                        PendingSyncQueue.shared.remove(transactionId: String(transaction.id))
                        return
                    } else {
                        throw CreditPurchaseError.networkError
                    }
                } else {
                    throw CreditPurchaseError.networkError
                }
            } catch {
                attempt += 1
                print("[StoreKit] Backend notification failed (attempt \(attempt)/\(maxRetries)): \(error)")

                if attempt < maxRetries {
                    // Exponential backoff: 2s, 4s, 8s
                    let delay = UInt64(pow(2.0, Double(attempt)) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: delay)
                } else {
                    // Final failure - persist for later retry
                    print("[StoreKit] All retry attempts failed, persisting sync for later")
                    await persistFailedSync(transaction)
                }
            }
        }
    }

    private func persistFailedSync(_ transaction: Transaction) async {
        PendingSyncQueue.shared.add(transaction)

        await MainActor.run {
            // Show user-friendly notification
            NotificationCenter.default.post(
                name: NSNotification.Name("SubscriptionSyncFailed"),
                object: nil,
                userInfo: ["transactionId": String(transaction.id)]
            )
        }
    }
}

// MARK: - Models

/// Credit pack product information
struct CreditPack {
    let productId: String
    let credits: Int
    let price: String

    static let packs: [CreditPack] = [
        CreditPack(productId: "credits_50", credits: 50, price: "$0.99"),
        CreditPack(productId: "credits_1000", credits: 1000, price: "$9.99")
    ]
}

enum CreditPurchaseError: LocalizedError {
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

// MARK: - Product Extension for Credit Packs

extension Product {
    /// Get the credit amount for this product
    var creditAmount: Int {
        switch self.id {
        case "credits_50":
            return 50
        case "credits_1000":
            return 1000
        default:
            return 0
        }
    }

    /// Display name for credit pack
    var creditDisplayName: String {
        let credits = self.creditAmount
        return "\(credits) Credits"
    }

    /// Value proposition text
    var valueText: String? {
        switch self.id {
        case "credits_1000":
            return "Best Value"
        default:
            return nil
        }
    }
}
