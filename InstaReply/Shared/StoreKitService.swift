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

        print("[StoreKit] Service configured")
    }

    // MARK: - Load Products

    func loadProducts() async {
        isLoadingProducts = true
        productLoadError = nil

        do {
            let products = try await Product.products(for: productIds)
            self.products = products.sorted { $0.price < $1.price }
            isLoadingProducts = false
            print("[StoreKit] Loaded \(products.count) credit products")
        } catch {
            productLoadError = error.localizedDescription
            isLoadingProducts = false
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
            let url = URL(string: "\(AppConfig.apiBaseURL)/api/credit-purchase")!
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
                "productId": transaction.productID,
                "creditAmount": creditAmount
            ]

            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (_, response) = try await URLSession.shared.data(for: request)

            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
                print("[StoreKit] Backend credited \(creditAmount) credits for purchase")
            } else {
                print("[StoreKit] Backend credit notification failed")
            }
        } catch {
            print("[StoreKit] Failed to notify backend: \(error)")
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
