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
    
    private var updateListenerTask: Task<Void, Error>?
    private let productIDs: Set<String> = [
        "com.instarep.ly.monthly",
        "com.instarep.ly.yearly"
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
        do {
            let storeProducts = try await Product.products(for: productIDs)
            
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
        } catch {
            print("Failed to load products: \(error)")
        }
    }
    
    // MARK: - Purchasing
    
    func purchase(product: Product) async throws -> Transaction {
        let result = try await product.purchase()
        
        switch result {
        case .success(let verification):
            let transaction = try checkVerified(verification)
            await updateSubscriptionStatus()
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
                    print("Failed to verify transaction: \(error)")
                }
            }
        } catch {
            // Handle authentication errors gracefully
            print("Failed to enumerate transactions: \(error)")
            // Don't crash, just continue with empty entitlements
        }

        // Update subscription status
        isSubscribed = !currentEntitlements.isEmpty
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
                        print("Transaction verification failed: \(error)")
                    }
                }
            } catch {
                // Handle authentication errors gracefully
                print("Failed to listen for transactions: \(error)")
                // Task will exit, but app continues to function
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