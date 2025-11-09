//
//  PaywallView.swift
//  Instarep.ly
//
//  Credit purchase screen
//

import SwiftUI
import StoreKit
import Combine

struct PaywallView: View {
    @StateObject private var storeKitService = StoreKitService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedProduct: Product?
    @State private var isPurchasing = false
    @State private var isRestoring = false
    @State private var errorMessage: String?
    @State private var showError = false

    var onPurchased: (() -> Void)?

    var body: some View {
        NavigationView {
            ZStack {
                // Background gradient
                LinearGradient(
                    colors: [Color.brandLight.opacity(0.1), Color.brandMedium.opacity(0.05)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                VStack(spacing: 20) {
                    // Header
                    VStack(spacing: 8) {
                        Image("AppLogoSubtle")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 60, height: 60)
                            .padding(.top, 10)

                        Text("paywall.title".localized)
                            .font(.title)
                            .fontWeight(.bold)

                        Text("paywall.subtitle".localized)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal)

                    // Features list
                    VStack(alignment: .leading, spacing: 12) {
                        FeatureRow(
                            icon: "infinity.circle.fill",
                            title: "paywall.feature1.title".localized,
                            description: "paywall.feature1.description".localized
                        )

                        FeatureRow(
                            icon: "paintbrush.fill",
                            title: "paywall.feature2.title".localized,
                            description: "paywall.feature2.description".localized
                        )

                        FeatureRow(
                            icon: "plus.circle.fill",
                            title: "paywall.feature4.title".localized,
                            description: "paywall.feature4.description".localized
                        )
                    }
                    .padding()
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)
                    .padding(.horizontal)

                    // Credit pack products
                    if storeKitService.isLoadingProducts {
                        VStack(spacing: 10) {
                            ProductCardSkeleton()
                            ProductCardSkeleton()
                        }
                        .padding(.horizontal)
                    } else if let errorMessage = storeKitService.productLoadError {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 30))
                                .foregroundColor(.brandLight)

                            Text("paywall.unable_to_load".localized)
                                .font(.headline)

                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)

                            Button(action: {
                                Task {
                                    await loadProducts()
                                }
                            }) {
                                Text("paywall.retry".localized)
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 30)
                                    .padding(.vertical, 8)
                                    .background(Color.brandPrimary)
                                    .foregroundColor(.white)
                                    .cornerRadius(8)
                            }
                        }
                        .padding(.horizontal)
                    } else if !storeKitService.products.isEmpty {
                        VStack(spacing: 10) {
                            ForEach(storeKitService.products, id: \.id) { product in
                                CreditPackCard(
                                    product: product,
                                    isSelected: selectedProduct?.id == product.id,
                                    onSelect: {
                                        selectedProduct = product
                                    }
                                )
                            }
                        }
                        .padding(.horizontal)
                    } else {
                        VStack(spacing: 12) {
                            Text("paywall.no_products".localized)
                                .font(.headline)
                                .foregroundColor(.secondary)

                            Button(action: {
                                Task {
                                    await loadProducts()
                                }
                            }) {
                                Text("paywall.retry".localized)
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 30)
                                    .padding(.vertical, 8)
                                    .background(Color.brandPrimary)
                                    .foregroundColor(.white)
                                    .cornerRadius(8)
                            }
                        }
                        .padding(.horizontal)
                    }

                    Spacer()

                    // Purchase button
                    Button(action: handlePurchase) {
                        HStack {
                            if isPurchasing {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Text("paywall.buy_button".localized)
                                    .fontWeight(.semibold)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(selectedProduct != nil ? Color.brandPrimary : Color.gray)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                    }
                    .disabled(selectedProduct == nil || isPurchasing)
                    .padding(.horizontal)

                    // Restore purchases and free tier info
                    VStack(spacing: 6) {
                        Button(action: handleRestore) {
                            HStack {
                                if isRestoring {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .brandPrimary))
                                } else {
                                    Text("paywall.restore".localized)
                                        .foregroundColor(.brandMedium)
                                        .font(.subheadline)
                                }
                            }
                        }
                        .disabled(isRestoring)

                        Text("paywall.free_tier_info".localized)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    .padding(.bottom, 10)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("paywall.close".localized) {
                        dismiss()
                    }
                }
            }
            .alert("paywall.error".localized, isPresented: $showError, presenting: errorMessage) { _ in
                Button("paywall.ok".localized) {
                    errorMessage = nil
                }
            } message: { message in
                Text(message)
            }
        }
        .task {
            await loadProducts()
        }
    }

    // MARK: - Actions

    private func loadProducts() async {
        await storeKitService.loadProducts()

        // Auto-select the best value product (1000 credits)
        if let bestValueProduct = storeKitService.products.first(where: { $0.id == "credits_1000" }) {
            selectedProduct = bestValueProduct
        } else if let firstProduct = storeKitService.products.first {
            selectedProduct = firstProduct
        }
    }

    private func handlePurchase() {
        guard let product = selectedProduct else {
            print("[PaywallView] ⚠️ No product selected")
            return
        }

        print("[PaywallView] 🎯 User tapped purchase button for: \(product.id)")
        print("[PaywallView] Using StoreKitService instance: \(ObjectIdentifier(storeKitService))")
        print("[PaywallView] StoreKitService.shared: \(ObjectIdentifier(StoreKitService.shared))")
        isPurchasing = true

        Task {
            do {
                print("[PaywallView] Calling storeKitService.purchase...")
                let transaction = try await storeKitService.purchase(product: product)
                print("[PaywallView] ✅ Purchase completed successfully, transaction: \(transaction.id)")

                await MainActor.run {
                    isPurchasing = false
                    onPurchased?()
                    dismiss()
                }
            } catch {
                print("[PaywallView] ❌ Purchase failed with error: \(error)")
                print("[PaywallView] Error type: \(type(of: error))")
                print("[PaywallView] Error description: \(error.localizedDescription)")

                await MainActor.run {
                    isPurchasing = false
                    if let error = error as? CreditPurchaseError,
                       error == .purchaseCancelled {
                        print("[PaywallView] User cancelled purchase")
                        // User cancelled, don't show error
                        return
                    }
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }

    private func handleRestore() {
        isRestoring = true

        Task {
            do {
                try await storeKitService.restorePurchases()

                await MainActor.run {
                    isRestoring = false
                    onPurchased?()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isRestoring = false
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }
}

// MARK: - Supporting Views

struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.brandMedium)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                Text(description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
        }
    }
}

struct CreditPackCard: View {
    let product: Product
    let isSelected: Bool
    let onSelect: () -> Void

    private var isBestValue: Bool {
        return product.id == "credits_1000"
    }

    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(product.creditDisplayName)
                            .font(.headline)

                        if isBestValue {
                            Text("paywall.best_value".localized)
                                .font(.caption2)
                                .fontWeight(.bold)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.brandPrimary)
                                .foregroundColor(.white)
                                .cornerRadius(4)
                        }
                    }

                    Text(product.displayPrice)
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.primary)

                    if isBestValue {
                        Text("paywall.per_credit_low".localized)
                            .font(.caption)
                            .foregroundColor(.primary.opacity(0.7))
                    } else {
                        Text("paywall.per_credit_high".localized)
                            .font(.caption)
                            .foregroundColor(.primary.opacity(0.7))
                    }
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? .brandPrimary : .gray)
                    .font(.title2)
            }
            .padding()
            .background(isSelected ? Color.brandLight.opacity(0.2) : Color(UIColor.secondarySystemBackground))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.brandPrimary : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Preview

struct PaywallView_Previews: PreviewProvider {
    static var previews: some View {
        PaywallView()
    }
}
