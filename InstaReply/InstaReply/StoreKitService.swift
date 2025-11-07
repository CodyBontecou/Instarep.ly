//
//  StoreKitService.swift
//  Instarep.ly
//
//  Service for handling StoreKit operations and credit purchases
//

import Foundation
import StoreKit
import Combine

@MainActor
class StoreKitService: ObservableObject {
    static let shared = StoreKitService()

    @Published var products: [Product] = []
    @Published var isLoadingProducts = false
    @Published var productLoadError: String?

    private var updateListenerTask: Task<Void, Error>?
    private let productIDs: Set<String> = [
        "credits_50",
        "credits_1000"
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
    }

    // MARK: - Product Loading

    func loadProducts() async {
        isLoadingProducts = true
        productLoadError = nil

        #if DEBUG
        print("🔍 Attempting to load products for IDs: \(productIDs)")
        print("🔍 Bundle ID: \(Bundle.main.bundleIdentifier ?? "unknown")")
        #endif

        do {
            let storeProducts = try await Product.products(for: productIDs)

            #if DEBUG
            print("✅ StoreKit returned \(storeProducts.count) products")
            for product in storeProducts {
                print("   - \(product.id): \(product.displayName) - \(product.displayPrice)")
            }
            #endif

            // Sort products by price (lowest first)
            let sortedProducts = storeProducts.sorted { $0.price < $1.price }

            self.products = sortedProducts

            // Check if products are empty (might mean not configured in App Store Connect)
            if sortedProducts.isEmpty {
                productLoadError = "No products found. Ensure products 'credits_50' and 'credits_1000' are configured in App Store Connect for bundle ID: \(Bundle.main.bundleIdentifier ?? "unknown")"
                #if DEBUG
                print("⚠️ No products found for IDs: \(productIDs)")
                print("⚠️ This usually means:")
                print("   1. Product IDs don't match App Store Connect")
                print("   2. Products aren't in 'Ready to Submit' status")
                print("   3. Bundle ID doesn't match")
                print("   4. Paid Apps agreement not signed")
                #endif
            }

            isLoadingProducts = false
        } catch {
            #if DEBUG
            print("❌ Failed to load products: \(error)")
            print("❌ Error details: \((error as NSError).domain) - \((error as NSError).code)")
            print("❌ Description: \(error.localizedDescription)")
            #endif
            productLoadError = "Failed to load credit packs: \(error.localizedDescription)"
            isLoadingProducts = false
        }
    }

    // MARK: - Purchasing

    func purchase(product: Product) async throws -> Transaction {
        let result = try await product.purchase()

        switch result {
        case .success(let verification):
            let transaction = try checkVerified(verification)
            await transaction.finish()
            return transaction

        case .userCancelled:
            throw CreditPurchaseError.purchaseCancelled

        case .pending:
            throw CreditPurchaseError.purchasePending

        @unknown default:
            throw CreditPurchaseError.unknownError
        }
    }

    // MARK: - Restore Purchases

    func restorePurchases() async throws {
        try await AppStore.sync()
    }

    // MARK: - Transaction Verification

    nonisolated private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw CreditPurchaseError.failedVerification
        case .verified(let safe):
            return safe
        }
    }

    // MARK: - Transaction Listener

    private func listenForTransactions() -> Task<Void, Error> {
        return Task.detached {
            // Listen for transaction updates
            for await result in Transaction.updates {
                do {
                    let transaction = try self.checkVerified(result)
                    await transaction.finish()
                } catch {
                    // Silently handle verification errors - common in sandbox
                    continue
                }
            }
        }
    }
}

// MARK: - Credit Purchase Error

enum CreditPurchaseError: LocalizedError, Equatable {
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
            return "Best value"
        default:
            return nil
        }
    }
}
