//
//  PaywallView.swift
//  Instarep.ly
//
//  One-time unlimited replies unlock paywall.
//

import SwiftUI

struct PaywallView: View {
    let context: OnboardingAnalyticsPaywallContext

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var purchaseManager: PurchaseManager
    @State private var didTrackPaywallShown = false

    init(context: OnboardingAnalyticsPaywallContext = .settings) {
        self.context = context
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    header
                    usageCard
                    benefitsCard
                    purchaseActions
                    finePrint
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Unlimited Replies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task {
                await purchaseManager.configure()
            }
            .onAppear {
                trackPaywallShownIfNeeded()
            }
            .onChange(of: purchaseManager.hasUnlockedUnlimited) {
                if purchaseManager.hasUnlockedUnlimited {
                    dismiss()
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.brandPrimary, Color.brandMedium],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 78, height: 78)

                Image(systemName: "infinity")
                    .font(.system(.largeTitle, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 8) {
                Text("Unlock unlimited replies forever")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .multilineTextAlignment(.center)

                Text("Start with 20 free successful generations. When you're ready, unlock every future reply with one purchase — no subscription.")
                    .font(.system(.callout))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
        }
        .padding(.top, 10)
    }

    private var usageCard: some View {
        let access = purchaseManager.accessSnapshot

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(
                    access.hasUnlockedUnlimited ? "Unlimited unlocked" : "Free replies",
                    systemImage: access.hasUnlockedUnlimited ? "checkmark.seal.fill" : "sparkles"
                )
                .font(.system(.callout, weight: .semibold))
                .foregroundStyle(access.hasUnlockedUnlimited ? Color.green : Color.brandPrimary)

                Spacer()

                if access.hasUnlockedUnlimited {
                    Text("∞")
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .foregroundStyle(Color.green)
                } else {
                    Text("\(access.usedFreeGenerationsForDisplay)/\(access.freeGenerationLimit)")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)
                }
            }

            if access.hasUnlockedUnlimited {
                Text("You can generate as many replies as you want.")
                    .font(.system(.subheadline))
                    .foregroundStyle(.secondary)
            } else if access.isPersistentStoreAvailable {
                ProgressView(
                    value: Double(access.usedFreeGenerationsForDisplay),
                    total: Double(access.freeGenerationLimit)
                )
                .tint(Color.brandPrimary)

                Text("\(access.remainingFreeGenerations) free replies remaining before unlock is required.")
                    .font(.system(.subheadline))
                    .foregroundStyle(.secondary)
            } else {
                Text(access.persistentStoreError ?? "Instarep.ly couldn't verify your free reply counter.")
                    .font(.system(.subheadline))
                    .foregroundStyle(.red)
            }
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var benefitsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            PaywallBenefitRow(icon: "sparkles", title: "Unlimited generations", subtitle: "Generate replies from the app or keyboard without limits.")
            PaywallBenefitRow(icon: "apple.intelligence", title: "On-device Apple Intelligence", subtitle: "Replies stay local with no third-party LLM calls.")
            PaywallBenefitRow(icon: "creditcard.fill", title: "One-time purchase", subtitle: "Pay once. No credits, subscriptions, or recurring fees.")
        }
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var purchaseActions: some View {
        VStack(spacing: 12) {
            Button {
                OnboardingAnalyticsClient.shared.trackPaywallCTATapped(
                    context: context,
                    quotaState: purchaseManager.analyticsQuotaState
                )
                Task {
                    await purchaseManager.purchaseUnlimited(context: context)
                }
            } label: {
                HStack(spacing: 10) {
                    if purchaseManager.isPurchasing || purchaseManager.isLoadingProducts {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "lock.open.fill")
                    }

                    Text(purchaseButtonTitle)
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(.white)
                .background(canPurchase ? Color.brandPrimary : Color.gray)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(!canPurchase)

            Button {
                Task {
                    await purchaseManager.restorePurchases(context: context)
                }
            } label: {
                HStack(spacing: 8) {
                    if purchaseManager.isRestoring {
                        ProgressView()
                    }
                    Text("Restore Purchase")
                }
                .font(.system(.subheadline, weight: .medium))
            }
            .disabled(purchaseManager.isRestoring)

            if let errorMessage = purchaseManager.errorMessage {
                Text(errorMessage)
                    .font(.system(.footnote))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
        }
    }

    private var finePrint: some View {
        Text("Uses the App Store's secure purchase system. The free reply counter is stored in the device Keychain so reinstalling the app does not reset the 20 free generations.")
            .font(.system(.caption))
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .padding(.horizontal, 8)
    }

    private func trackPaywallShownIfNeeded() {
        guard !didTrackPaywallShown else { return }
        didTrackPaywallShown = true
        OnboardingAnalyticsClient.shared.trackPaywallShown(
            context: context,
            quotaState: purchaseManager.analyticsQuotaState
        )
    }

    private var canPurchase: Bool {
        !purchaseManager.hasUnlockedUnlimited &&
        purchaseManager.unlimitedProductPrice != nil &&
        !purchaseManager.isPurchasing &&
        !purchaseManager.isLoadingProducts
    }

    private var purchaseButtonTitle: String {
        if purchaseManager.hasUnlockedUnlimited {
            return "Already Unlocked"
        }

        return "Unlock Forever — \(purchaseManager.unlockPriceText)"
    }
}

private struct PaywallBenefitRow: View {
    @ScaledMetric(relativeTo: .callout) private var badgeSize: CGFloat = 30
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(.callout, weight: .semibold))
                .foregroundStyle(Color.brandPrimary)
                .frame(width: badgeSize, height: badgeSize)
                .background(Color.brandPrimary.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.system(.footnote))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
    }
}

#Preview {
    PaywallView()
        .environmentObject(PurchaseManager.shared)
}
