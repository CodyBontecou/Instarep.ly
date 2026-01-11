//
//  OnboardingPaywallView.swift
//  Instarep.ly
//
//  Integrated onboarding paywall - gates users until subscription
//

import SwiftUI
import StoreKit

struct OnboardingPaywallView: View {
    @Binding var hasCompletedOnboarding: Bool
    @StateObject private var subscription = SubscriptionService.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedProduct: Product?
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var animateContent = false
    @State private var animateFeatures = false
    @State private var animateCTA = false

    private var monthlyProduct: Product? {
        subscription.products.first { $0.id == "premium_monthly" }
    }

    private var yearlyProduct: Product? {
        subscription.products.first { $0.id == "premium_yearly" }
    }

    var body: some View {
        ZStack {
            // Background
            backgroundGradient

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    // Hero section
                    heroSection
                        .padding(.top, 60)
                        .opacity(animateContent ? 1 : 0)
                        .offset(y: animateContent ? 0 : 20)

                    // Value proposition
                    valueProposition
                        .padding(.top, 40)
                        .opacity(animateFeatures ? 1 : 0)
                        .offset(y: animateFeatures ? 0 : 30)

                    // Pricing section
                    pricingSection
                        .padding(.top, 32)
                        .opacity(animateCTA ? 1 : 0)
                        .offset(y: animateCTA ? 0 : 20)

                    // CTA section
                    ctaSection
                        .padding(.top, 24)
                        .padding(.bottom, 40)
                        .opacity(animateCTA ? 1 : 0)
                }
                .padding(.horizontal, 24)
            }
        }
        .alert("Error", isPresented: $showError, presenting: errorMessage) { _ in
            Button("OK") { errorMessage = nil }
        } message: { message in
            Text(message)
        }
        .task {
            await subscription.loadProducts()

            // Auto-select monthly
            if let monthly = monthlyProduct {
                selectedProduct = monthly
            }

            // Staggered entrance animations
            withAnimation(.easeOut(duration: 0.6)) {
                animateContent = true
            }
            withAnimation(.easeOut(duration: 0.6).delay(0.2)) {
                animateFeatures = true
            }
            withAnimation(.easeOut(duration: 0.5).delay(0.4)) {
                animateCTA = true
            }
        }
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        ZStack {
            Color.brandBackground
                .ignoresSafeArea()

            // Subtle gradient overlay
            LinearGradient(
                colors: [
                    Color.brandDark.opacity(colorScheme == .dark ? 0.3 : 0.02),
                    Color.clear,
                    Color.brandMedium.opacity(colorScheme == .dark ? 0.15 : 0.03)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            // Decorative circles
            GeometryReader { geo in
                Circle()
                    .fill(Color.brandMedium.opacity(0.05))
                    .frame(width: 300, height: 300)
                    .blur(radius: 60)
                    .offset(x: -100, y: -50)

                Circle()
                    .fill(Color.brandLight.opacity(0.08))
                    .frame(width: 200, height: 200)
                    .blur(radius: 40)
                    .offset(x: geo.size.width - 80, y: geo.size.height - 200)
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - Hero Section

    private var heroSection: some View {
        VStack(spacing: 20) {
            // App icon with glow effect
            ZStack {
                Circle()
                    .fill(Color.brandMedium.opacity(0.1))
                    .frame(width: 120, height: 120)
                    .blur(radius: 20)

                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 88, height: 88)
            }

            VStack(spacing: 12) {
                Text("Stop typing.")
                    .font(.system(size: 34, weight: .bold, design: .default))
                    .foregroundColor(.primary)

                Text("Start creating.")
                    .font(.system(size: 34, weight: .bold, design: .default))
                    .foregroundColor(.brandMedium)
            }

            Text("AI-powered replies in seconds, not minutes")
                .font(.system(size: 17, weight: .regular))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Value Proposition

    private var valueProposition: some View {
        VStack(spacing: 16) {
            PaywallFeatureRow(
                icon: "infinity",
                title: "Unlimited AI Replies",
                subtitle: "Generate as many responses as you need"
            )

            PaywallFeatureRow(
                icon: "person.2.fill",
                title: "Multiple Profiles",
                subtitle: "Switch voices for work, friends, and more"
            )

            PaywallFeatureRow(
                icon: "keyboard.fill",
                title: "Works Everywhere",
                subtitle: "Use in any app with our custom keyboard"
            )

            PaywallFeatureRow(
                icon: "lock.shield.fill",
                title: "Private & Secure",
                subtitle: "Your data is never stored or shared"
            )
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(colorScheme == .dark
                    ? Color.white.opacity(0.05)
                    : Color.black.opacity(0.02))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.brandMedium.opacity(0.1), lineWidth: 1)
        )
    }

    // MARK: - Pricing Section

    private var pricingSection: some View {
        VStack(spacing: 16) {
            // Monthly option
            if let monthly = monthlyProduct {
                PricingCard(
                    product: monthly,
                    isSelected: selectedProduct?.id == monthly.id,
                    badge: nil,
                    priceLabel: "$9.99/month",
                    onSelect: { selectedProduct = monthly }
                )
            }

            // Yearly option
            if let yearly = yearlyProduct {
                PricingCard(
                    product: yearly,
                    isSelected: selectedProduct?.id == yearly.id,
                    badge: "Save 50%",
                    priceLabel: "$59.99/year",
                    onSelect: { selectedProduct = yearly }
                )
            }

            if subscription.products.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Loading plans...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(height: 120)
            }
        }
    }

    // MARK: - CTA Section

    private var ctaSection: some View {
        VStack(spacing: 16) {
            // Primary CTA
            Button(action: handlePurchase) {
                HStack(spacing: 8) {
                    if subscription.isPurchasing {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text("Start 7-Day Free Trial")
                            .font(.system(size: 17, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(
                    Group {
                        if selectedProduct != nil && !subscription.isPurchasing {
                            Color.brandDark
                        } else {
                            Color.brandLight
                        }
                    }
                )
                .foregroundColor(.white)
                .cornerRadius(14)
            }
            .disabled(selectedProduct == nil || subscription.isPurchasing)
            .scaleEffect(subscription.isPurchasing ? 0.98 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: subscription.isPurchasing)

            // Trial info
            Text("No payment today. Cancel anytime during trial.")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            // Restore purchases
            Button(action: handleRestore) {
                Text("Restore Purchases")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.brandMedium)
            }
            .disabled(subscription.isPurchasing)
            .padding(.top, 8)

            // Legal links
            HStack(spacing: 20) {
                Link("Terms of Use", destination: URL(string: "https://instarep.ly/terms")!)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)

                Text("•")
                    .foregroundColor(.secondary.opacity(0.5))

                Link("Privacy Policy", destination: URL(string: "https://instarep.ly/privacy")!)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Actions

    private func handlePurchase() {
        guard let product = selectedProduct else { return }

        Task {
            do {
                try await subscription.purchase(product)

                await MainActor.run {
                    hasCompletedOnboarding = true
                }
            } catch let error as SubscriptionError {
                if case .cancelled = error { return }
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
                        hasCompletedOnboarding = true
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

// MARK: - Feature Row

struct PaywallFeatureRow: View {
    let icon: String
    let title: String
    let subtitle: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            // Icon container
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.brandDark.opacity(colorScheme == .dark ? 0.3 : 0.08))
                    .frame(width: 44, height: 44)

                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : .brandDark)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)

                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
    }
}

// MARK: - Pricing Card

struct PricingCard: View {
    let product: Product
    let isSelected: Bool
    let badge: String?
    let priceLabel: String
    let onSelect: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var hasFreeTrial: Bool {
        product.subscription?.introductoryOffer?.paymentMode == .freeTrial
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 16) {
                // Selection indicator
                ZStack {
                    Circle()
                        .stroke(isSelected ? Color.brandDark : Color.brandLight.opacity(0.5), lineWidth: 2)
                        .frame(width: 24, height: 24)

                    if isSelected {
                        Circle()
                            .fill(Color.brandDark)
                            .frame(width: 14, height: 14)
                    }
                }

                // Plan details
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(product.id == "premium_yearly" ? "Yearly" : "Monthly")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.primary)

                        if let badge = badge {
                            Text(badge)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.brandDark)
                                .cornerRadius(4)
                        }
                    }

                    if hasFreeTrial {
                        Text("7-day free trial")
                            .font(.system(size: 13))
                            .foregroundColor(.green)
                    }
                }

                Spacer()

                // Price
                VStack(alignment: .trailing, spacing: 2) {
                    Text(product.displayPrice)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.primary)

                    Text(product.id == "premium_yearly" ? "per year" : "per month")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isSelected
                        ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.brandDark.opacity(0.04))
                        : (colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.02)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? Color.brandDark : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Subscription Check View (Loading)

struct SubscriptionCheckView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color.brandBackground
                .ignoresSafeArea()

            VStack(spacing: 24) {
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 80, height: 80)

                ProgressView()
                    .scaleEffect(1.2)

                Text("Loading...")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Expired Subscription Paywall

struct ExpiredSubscriptionPaywallView: View {
    @StateObject private var subscription = SubscriptionService.shared
    @Environment(\.colorScheme) private var colorScheme

    var onSubscribed: () -> Void

    @State private var selectedProduct: Product?
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var animateContent = false

    private var monthlyProduct: Product? {
        subscription.products.first { $0.id == "premium_monthly" }
    }

    private var yearlyProduct: Product? {
        subscription.products.first { $0.id == "premium_yearly" }
    }

    var body: some View {
        ZStack {
            // Background
            Color.brandBackground
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    // Header
                    VStack(spacing: 20) {
                        Image("AppLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 80, height: 80)
                            .padding(.top, 60)

                        VStack(spacing: 8) {
                            Text("Welcome Back")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundColor(.primary)

                            Text("Your subscription has ended")
                                .font(.system(size: 17))
                                .foregroundColor(.secondary)
                        }
                    }
                    .opacity(animateContent ? 1 : 0)
                    .offset(y: animateContent ? 0 : 20)

                    // Features reminder
                    VStack(spacing: 12) {
                        Text("Resubscribe to unlock:")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(spacing: 10) {
                            MiniFeatureRow(icon: "infinity", text: "Unlimited AI replies")
                            MiniFeatureRow(icon: "person.2.fill", text: "Multiple profiles")
                            MiniFeatureRow(icon: "keyboard.fill", text: "Custom keyboard")
                        }
                    }
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(colorScheme == .dark
                                ? Color.white.opacity(0.05)
                                : Color.black.opacity(0.02))
                    )
                    .padding(.horizontal, 24)
                    .padding(.top, 32)

                    // Pricing
                    VStack(spacing: 12) {
                        if let monthly = monthlyProduct {
                            CompactPricingCard(
                                product: monthly,
                                isSelected: selectedProduct?.id == monthly.id,
                                badge: nil,
                                onSelect: { selectedProduct = monthly }
                            )
                        }

                        if let yearly = yearlyProduct {
                            CompactPricingCard(
                                product: yearly,
                                isSelected: selectedProduct?.id == yearly.id,
                                badge: "Save 50%",
                                onSelect: { selectedProduct = yearly }
                            )
                        }

                        if subscription.products.isEmpty {
                            HStack(spacing: 12) {
                                ProgressView()
                                Text("Loading plans...")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            .frame(height: 100)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 24)

                    // CTA
                    VStack(spacing: 16) {
                        Button(action: handlePurchase) {
                            HStack(spacing: 8) {
                                if subscription.isPurchasing {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                } else {
                                    Text("Continue with Premium")
                                        .font(.system(size: 17, weight: .semibold))
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(selectedProduct != nil ? Color.brandDark : Color.brandLight)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                        }
                        .disabled(selectedProduct == nil || subscription.isPurchasing)

                        Button(action: handleRestore) {
                            Text("Restore Purchases")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.brandMedium)
                        }
                        .disabled(subscription.isPurchasing)

                        HStack(spacing: 20) {
                            Link("Terms", destination: URL(string: "https://instarep.ly/terms")!)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)

                            Text("•")
                                .foregroundColor(.secondary.opacity(0.5))

                            Link("Privacy", destination: URL(string: "https://instarep.ly/privacy")!)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 40)
                }
            }
        }
        .alert("Error", isPresented: $showError, presenting: errorMessage) { _ in
            Button("OK") { errorMessage = nil }
        } message: { message in
            Text(message)
        }
        .task {
            await subscription.loadProducts()
            if let monthly = monthlyProduct {
                selectedProduct = monthly
            }

            withAnimation(.easeOut(duration: 0.5)) {
                animateContent = true
            }
        }
    }

    private func handlePurchase() {
        guard let product = selectedProduct else { return }

        Task {
            do {
                try await subscription.purchase(product)
                await MainActor.run {
                    onSubscribed()
                }
            } catch let error as SubscriptionError {
                if case .cancelled = error { return }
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
                        onSubscribed()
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

// MARK: - Mini Feature Row

struct MiniFeatureRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.brandMedium)
                .frame(width: 24)

            Text(text)
                .font(.system(size: 15))
                .foregroundColor(.primary)

            Spacer()

            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.green)
        }
    }
}

// MARK: - Compact Pricing Card

struct CompactPricingCard: View {
    let product: Product
    let isSelected: Bool
    let badge: String?
    let onSelect: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(isSelected ? Color.brandDark : Color.brandLight.opacity(0.5), lineWidth: 2)
                        .frame(width: 22, height: 22)

                    if isSelected {
                        Circle()
                            .fill(Color.brandDark)
                            .frame(width: 12, height: 12)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(product.id == "premium_yearly" ? "Yearly" : "Monthly")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)

                        if let badge = badge {
                            Text(badge)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.brandDark)
                                .cornerRadius(4)
                        }
                    }
                }

                Spacer()

                Text(product.displayPrice)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.primary)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected
                        ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.brandDark.opacity(0.04))
                        : (colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.02)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.brandDark : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Preview

#Preview("Onboarding Paywall") {
    OnboardingPaywallView(hasCompletedOnboarding: .constant(false))
}

#Preview("Expired Subscription") {
    ExpiredSubscriptionPaywallView(onSubscribed: {})
}

#Preview("Subscription Check") {
    SubscriptionCheckView()
}
