//
//  PaywallView.swift
//  Instarep.ly
//
//  Paywall screen for subscription options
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

    var onSubscribed: (() -> Void)?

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

                ScrollView {
                    VStack(spacing: 30) {
                        // Header
                        VStack(spacing: 12) {
                            Image("AppLogo")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 80, height: 80)
                                .padding(.top, 20)

                            Text("Upgrade to Premium")
                                .font(.largeTitle)
                                .fontWeight(.bold)

                            Text("Unlock unlimited AI-powered replies")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal)

                        // Features list
                        VStack(alignment: .leading, spacing: 16) {
                            FeatureRow(
                                icon: "bolt.fill",
                                title: "1000 Replies Per Month",
                                description: "20x more than free tier"
                            )

                            FeatureRow(
                                icon: "paintbrush.fill",
                                title: "Custom Prompt Instructions",
                                description: "Personalize AI behavior to match your voice"
                            )

                            FeatureRow(
                                icon: "text.alignleft",
                                title: "Extended Length",
                                description: "Up to 2000 characters per reply"
                            )

                            FeatureRow(
                                icon: "person.badge.shield.checkmark.fill",
                                title: "Priority Support",
                                description: "Get help when you need it"
                            )
                        }
                        .padding()
                        .background(Color(UIColor.secondarySystemBackground))
                        .cornerRadius(12)
                        .padding(.horizontal)

                        // Subscription products
                        if storeKitService.isLoadingProducts {
                            ProgressView("Loading subscription options...")
                                .padding()
                        } else if let errorMessage = storeKitService.productLoadError {
                            VStack(spacing: 16) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 40))
                                    .foregroundColor(.brandLight)

                                Text("Unable to Load Products")
                                    .font(.headline)

                                Text(errorMessage)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal)

                                Button(action: {
                                    Task {
                                        await loadProducts()
                                    }
                                }) {
                                    Text("Retry")
                                        .fontWeight(.semibold)
                                        .padding(.horizontal, 30)
                                        .padding(.vertical, 10)
                                        .background(Color.brandPrimary)
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                }
                            }
                            .padding()
                        } else if !storeKitService.products.isEmpty {
                            VStack(spacing: 12) {
                                ForEach(storeKitService.products, id: \.id) { product in
                                    ProductCard(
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
                            VStack(spacing: 16) {
                                Text("No products available")
                                    .font(.headline)
                                    .foregroundColor(.secondary)

                                Button(action: {
                                    Task {
                                        await loadProducts()
                                    }
                                }) {
                                    Text("Retry")
                                        .fontWeight(.semibold)
                                        .padding(.horizontal, 30)
                                        .padding(.vertical, 10)
                                        .background(Color.brandPrimary)
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                }
                            }
                            .padding()
                        }

                        // Purchase button
                        Button(action: handlePurchase) {
                            HStack {
                                if isPurchasing {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                } else {
                                    Text("Start Premium")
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

                        // Restore purchases
                        Button(action: handleRestore) {
                            HStack {
                                if isRestoring {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .brandPrimary))
                                } else {
                                    Text("Restore Purchases")
                                        .foregroundColor(.brandMedium)
                                }
                            }
                        }
                        .disabled(isRestoring)

                        // Legal text
                        VStack(spacing: 8) {
                            Text("Cancel anytime in App Store settings")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            HStack(spacing: 16) {
                                Button("Terms of Service") {
                                    // Open terms URL
                                }
                                .font(.caption)
                                .foregroundColor(.brandMedium)

                                Button("Privacy Policy") {
                                    // Open privacy URL
                                }
                                .font(.caption)
                                .foregroundColor(.brandMedium)
                            }
                        }
                        .padding(.bottom, 30)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
            .alert("Error", isPresented: $showError, presenting: errorMessage) { _ in
                Button("OK") {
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

        // Auto-select the first product if available
        if let firstProduct = storeKitService.products.first {
            selectedProduct = firstProduct
        }
    }

    private func handlePurchase() {
        guard let product = selectedProduct else { return }

        isPurchasing = true

        Task {
            do {
                _ = try await storeKitService.purchase(product: product)

                await MainActor.run {
                    isPurchasing = false
                    onSubscribed?()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isPurchasing = false
                    if let error = error as? SubscriptionError,
                       error == .purchaseCancelled {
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

                    if storeKitService.isSubscribed {
                        onSubscribed?()
                        dismiss()
                    } else {
                        errorMessage = "No active subscriptions found"
                        showError = true
                    }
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

                Text(description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
    }
}

struct ProductCard: View {
    let product: Product
    let isSelected: Bool
    let onSelect: () -> Void

    // Calculate savings for annual plan
    private var savingsText: String? {
        if product.isYearly {
            return "Save 33%"
        }
        return nil
    }

    private var isPopular: Bool {
        return product.isMonthly
    }

    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(product.displayName)
                            .font(.headline)

                        if isPopular {
                            Text("POPULAR")
                                .font(.caption2)
                                .fontWeight(.bold)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.brandPrimary)
                                .foregroundColor(.white)
                                .cornerRadius(4)
                        }

                        if let savings = savingsText {
                            Text(savings)
                                .font(.caption2)
                                .fontWeight(.bold)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.brandMedium)
                                .foregroundColor(.white)
                                .cornerRadius(4)
                        }
                    }

                    Text(product.displayPrice + " " + product.localizedPeriodString)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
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
