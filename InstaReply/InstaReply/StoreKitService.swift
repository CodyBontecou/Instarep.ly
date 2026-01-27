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

    // MARK: - Receipt URL Helper

    /// Legacy receipt URL accessor for server-side validation
    /// Note: appStoreReceiptURL is deprecated in iOS 18, but still needed for server-side receipt validation
    /// TODO: Consider migrating to AppTransaction.shared and Transaction.all for iOS 18+
    @available(iOS, deprecated: 18.0, message: "Receipt-based validation maintained for server-side verification")
    private var legacyReceiptURL: URL? {
        return Bundle.main.appStoreReceiptURL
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
        print("[StoreKit] 🛒 Starting purchase for: \(product.id)")
        let result = try await product.purchase()

        switch result {
        case .success(let verification):
            let transaction = try checkVerified(verification)

            // Notify backend of purchase BEFORE finishing transaction
            print("[StoreKit] Notifying backend of purchase...")
            await notifyBackendOfPurchase(transaction: transaction, creditAmount: product.creditAmount)

            await transaction.finish()
            print("[StoreKit] ✅ Purchase completed: \(transaction.id)")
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

        // Check receipt URL immediately
        if let receiptURL = legacyReceiptURL {
            print("[StoreKit] Receipt URL: \(receiptURL.path)")
            let fileExists = FileManager.default.fileExists(atPath: receiptURL.path)
            print("[StoreKit] Receipt file exists: \(fileExists)")
            if fileExists {
                if let attrs = try? FileManager.default.attributesOfItem(atPath: receiptURL.path),
                   let size = attrs[.size] as? Int {
                    print("[StoreKit] Receipt file size BEFORE sync: \(size) bytes")
                }
            }
        } else {
            print("[StoreKit] ⚠️ Receipt URL is nil")
        }

        // Wait a moment for receipt to be written to disk after sync
        print("[StoreKit] Waiting for receipt to be written to disk...")
        try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second delay

        // Get the receipt data with retry mechanism
        var receiptData: Data?
        var receiptAttempt = 0
        let maxReceiptAttempts = 6

        while receiptAttempt < maxReceiptAttempts && receiptData == nil {
            if let appStoreReceiptURL = legacyReceiptURL {
                let fileExists = FileManager.default.fileExists(atPath: appStoreReceiptURL.path)
                print("[StoreKit] Attempt \(receiptAttempt + 1): Receipt file exists: \(fileExists)")

                if fileExists, let attrs = try? FileManager.default.attributesOfItem(atPath: appStoreReceiptURL.path),
                   let size = attrs[.size] as? Int {
                    print("[StoreKit] Attempt \(receiptAttempt + 1): Receipt file size: \(size) bytes")
                }

                if let data = try? Data(contentsOf: appStoreReceiptURL), data.count > 0 {
                    receiptData = data
                    print("[StoreKit] ✅ Receipt data loaded (\(data.count) bytes) on attempt \(receiptAttempt + 1)")
                    break
                }
            }

            receiptAttempt += 1
            if receiptAttempt < maxReceiptAttempts {
                print("[StoreKit] ⏳ Receipt not available yet (attempt \(receiptAttempt)/\(maxReceiptAttempts)), retrying...")
                // Exponential backoff: 1s, 2s, 4s, 8s, 16s
                let delay = UInt64(pow(2.0, Double(receiptAttempt - 1)) * 1_000_000_000)
                print("[StoreKit] Waiting \(Double(delay) / 1_000_000_000)s before retry...")
                try? await Task.sleep(nanoseconds: delay)
            }
        }

        var receiptString = ""
        if let receiptData = receiptData {
            receiptString = receiptData.base64EncodedString()
            print("[StoreKit] Receipt string length: \(receiptString.count) characters")
            print("[StoreKit] Receipt will \(receiptString.count < 100 ? "NOT be validated (too short)" : "be validated") by backend")
        } else {
            print("[StoreKit] ❌ No receipt data available after \(maxReceiptAttempts) attempts")
        }

        // Get user ID - either from currentUser or extract from token
        var userId: String?

        if let user = AuthService.shared.currentUser {
            userId = user.id
        } else {
            // Extract user ID from JWT token if currentUser is nil
            do {
                let token = try await TokenManager.shared.getValidToken()
                userId = extractUserIdFromJWT(token)
            } catch {
                print("[StoreKit] ⚠️ Failed to get token: \(error)")
            }
        }

        guard let userId = userId else {
            print("[StoreKit] ⚠️ No user ID available")
            return
        }

        // Get valid auth token (handles refresh automatically)
        let token: String
        do {
            token = try await TokenManager.shared.getValidToken()
        } catch {
            print("[StoreKit] ⚠️ Failed to get auth token: \(error)")
            return
        }

        do {
            let url = URL(string: "https://instareply-backend.vercel.app/api/credit-purchase")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let body: [String: Any] = [
                "userId": userId,
                "transactionJWS": String(data: transaction.jsonRepresentation, encoding: .utf8) ?? "",  // StoreKit 2 JWS token (modern)
                "receipt": receiptString,                         // Legacy receipt (fallback)
                "transactionId": String(transaction.id),
                "productId": transaction.productID,
                "creditAmount": creditAmount
            ]

            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            print("[StoreKit] Sending purchase to backend - Transaction: \(transaction.id), Product: \(transaction.productID), Credits: \(creditAmount)")
            let (data, response) = try await URLSession.shared.data(for: request)

            if let httpResponse = response as? HTTPURLResponse {
                print("[StoreKit] Backend response status: \(httpResponse.statusCode)")

                if let responseString = String(data: data, encoding: .utf8) {
                    print("[StoreKit] Backend response: \(responseString)")
                }

                if httpResponse.statusCode == 200 {
                    print("[StoreKit] ✅ Backend credited \(creditAmount) credits")
                } else {
                    print("[StoreKit] ❌ Backend returned error status: \(httpResponse.statusCode)")
                }
            }
        } catch {
            print("[StoreKit] ❌ Failed to notify backend: \(error)")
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

    // MARK: - Helper Methods

    private func extractUserIdFromJWT(_ token: String) -> String? {
        let segments = token.split(separator: ".")
        guard segments.count > 1 else { return nil }

        let payloadSegment = String(segments[1])

        // Add padding if needed
        var base64 = payloadSegment
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let padLength = (4 - base64.count % 4) % 4
        base64 += String(repeating: "=", count: padLength)

        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let userId = json["userId"] as? String else {
            return nil
        }

        return userId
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
