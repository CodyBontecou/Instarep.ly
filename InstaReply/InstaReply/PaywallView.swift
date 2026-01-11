//
//  PaywallView.swift
//  Instarep.ly
//
//  Subscription purchase screen
//

import SwiftUI
import StoreKit

struct PaywallView: View {
    @StateObject private var subscription = SubscriptionService.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var selectedProduct: Product?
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
                        Image(systemName: "sparkles")
                            .font(.system(size: 60))
                            .foregroundColor(.brandPrimary)
                            .padding(.top, 10)

                        Text("Try Premium Free")
                            .font(.title)
                            .fontWeight(.bold)

                        Text("7 days free, then unlimited AI-powered replies")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal)

                    // Features list
                    VStack(alignment: .leading, spacing: 12) {
                        FeatureRow(
                            icon: "infinity.circle.fill",
                            title: "Unlimited Replies",
                            description: "Generate as many AI replies as you need"
                        )

                        FeatureRow(
                            icon: "paintbrush.fill",
                            title: "Custom Instructions",
                            description: "Personalize replies with your unique voice"
                        )

                        FeatureRow(
                            icon: "text.bubble.fill",
                            title: "Extended Length",
                            description: "Create longer, more detailed responses"
                        )
                    }
                    .padding()
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)
                    .padding(.horizontal)

                    // Subscription products
                    if subscription.products.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                                .scaleEffect(1.2)
                            Text("Loading subscription options...")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .frame(height: 150)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(subscription.products, id: \.id) { product in
                                SubscriptionCard(
                                    product: product,
                                    isSelected: selectedProduct?.id == product.id,
                                    onSelect: {
                                        selectedProduct = product
                                    }
                                )
                            }
                        }
                        .padding(.horizontal)
                    }

                    Spacer()

                    // Start trial button
                    Button(action: handlePurchase) {
                        HStack {
                            if subscription.isPurchasing {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Text("Start 7-Day Free Trial")
                                    .fontWeight(.semibold)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(selectedProduct != nil ? Color.brandPrimary : Color.gray)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                    }
                    .disabled(selectedProduct == nil || subscription.isPurchasing)
                    .padding(.horizontal)

                    // Trial disclaimer
                    Text("No charge until your trial ends. Cancel anytime.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    // Footer links
                    VStack(spacing: 8) {
                        Button(action: handleRestore) {
                            Text("Restore Purchases")
                                .foregroundColor(.brandMedium)
                                .font(.subheadline)
                        }
                        .disabled(subscription.isPurchasing)

                        HStack(spacing: 16) {
                            Button("Terms of Use") {
                                if let url = URL(string: "https://instarep.ly/terms") {
                                    openURL(url)
                                }
                            }
                            .font(.caption)
                            .foregroundColor(.secondary)

                            Text("|")
                                .foregroundColor(.secondary)

                            Button("Privacy Policy") {
                                if let url = URL(string: "https://instarep.ly/privacy") {
                                    openURL(url)
                                }
                            }
                            .font(.caption)
                            .foregroundColor(.secondary)
                        }
                    }
                    .padding(.bottom, 10)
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
            await subscription.loadProducts()

            // Auto-select yearly as best value
            if let yearlyProduct = subscription.products.first(where: { $0.id == "premium_yearly" }) {
                selectedProduct = yearlyProduct
            } else if let firstProduct = subscription.products.first {
                selectedProduct = firstProduct
            }
        }
    }

    // MARK: - Actions

    private func handlePurchase() {
        guard let product = selectedProduct else { return }

        Task {
            do {
                try await subscription.purchase(product)

                await MainActor.run {
                    onPurchased?()
                    dismiss()
                }
            } catch let error as SubscriptionError {
                if case .cancelled = error {
                    // User cancelled, don't show error
                    return
                }
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showError = true
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }

    private func handleRestore() {
        Task {
            do {
                try await subscription.restore()

                await MainActor.run {
                    if subscription.isSubscribed {
                        onPurchased?()
                        dismiss()
                    } else {
                        errorMessage = "No previous subscription found"
                        showError = true
                    }
                }
            } catch {
                await MainActor.run {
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

struct SubscriptionCard: View {
    let product: Product
    let isSelected: Bool
    let onSelect: () -> Void

    private var isYearly: Bool {
        return product.id == "premium_yearly"
    }

    private var hasIntroOffer: Bool {
        return product.subscription?.introductoryOffer != nil
    }

    private var introOfferDescription: String? {
        guard let offer = product.subscription?.introductoryOffer else { return nil }
        switch offer.paymentMode {
        case .freeTrial:
            let days = offer.period.value * (offer.period.unit == .day ? 1 : offer.period.unit == .week ? 7 : 30)
            return "\(days)-day free trial"
        default:
            return nil
        }
    }

    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(isYearly ? "Yearly" : "Monthly")
                            .font(.headline)

                        if isYearly {
                            Text("Best Value")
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

                    if let trialText = introOfferDescription {
                        Text(trialText)
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundColor(.green)
                    }

                    Text("then \(product.periodDescription)")
                        .font(.caption)
                        .foregroundColor(.primary.opacity(0.7))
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
