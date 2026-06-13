//
//  OnboardingAnalyticsFunnel.swift
//  Instarep.ly
//
//  Typed helpers for privacy-safe onboarding/freemium instrumentation.
//

import Foundation

nonisolated struct OnboardingAnalyticsQuotaState: Equatable, Sendable {
    let freeGenerationsUsed: Int
    let freeGenerationsRemaining: Int
    let freeGenerationLimit: Int
}

extension FreemiumAccessSnapshot {
    nonisolated var onboardingAnalyticsQuotaState: OnboardingAnalyticsQuotaState {
        OnboardingAnalyticsQuotaState(
            freeGenerationsUsed: usedFreeGenerationsForDisplay,
            freeGenerationsRemaining: hasUnlockedUnlimited
                ? freeGenerationLimit
                : min(max(remainingFreeGenerations, 0), freeGenerationLimit),
            freeGenerationLimit: freeGenerationLimit
        )
    }
}

extension OnboardingAnalyticsClient {
    func trackOnboardingStarted(initialStep: OnboardingAnalyticsStep) {
        track(OnboardingAnalyticsEvent(
            name: .onboardingStarted,
            properties: OnboardingAnalyticsProperties(onboardingStep: initialStep)
        ))
    }

    func trackOnboardingStepViewed(
        step: OnboardingAnalyticsStep,
        stepIndex: Int,
        stepCount: Int
    ) {
        track(OnboardingAnalyticsEvent(
            name: .onboardingStepViewed,
            properties: OnboardingAnalyticsProperties(
                onboardingStep: step,
                onboardingStepIndex: stepIndex,
                onboardingStepCount: stepCount
            )
        ))
    }

    func trackOnboardingSettingsOpened(step: OnboardingAnalyticsStep) {
        track(OnboardingAnalyticsEvent(
            name: .onboardingSettingsOpened,
            properties: OnboardingAnalyticsProperties(onboardingStep: step)
        ))
    }

    func trackOnboardingCompleted(quotaState: OnboardingAnalyticsQuotaState) {
        track(OnboardingAnalyticsEvent(
            name: .onboardingCompleted,
            properties: properties(quotaState: quotaState)
        ))
    }

    func trackKeyboardPermissionRecorded(status: OnboardingAnalyticsPermissionStatus) {
        track(OnboardingAnalyticsEvent(
            name: .keyboardPermissionRecorded,
            properties: OnboardingAnalyticsProperties(permissionStatus: status)
        ))
    }

    func trackGenerationStarted(
        surface: OnboardingAnalyticsGenerationSurface,
        quotaState: OnboardingAnalyticsQuotaState? = nil
    ) {
        track(OnboardingAnalyticsEvent(
            name: .generationStarted,
            properties: properties(surface: surface, quotaState: quotaState)
        ))
    }

    func trackGenerationSucceeded(
        surface: OnboardingAnalyticsGenerationSurface,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .generationSucceeded,
            properties: properties(surface: surface, quotaState: quotaState)
        ))
    }

    func trackGenerationFailed(
        surface: OnboardingAnalyticsGenerationSurface,
        errorCategory: OnboardingAnalyticsErrorCategory,
        quotaState: OnboardingAnalyticsQuotaState? = nil
    ) {
        track(OnboardingAnalyticsEvent(
            name: .generationFailed,
            properties: properties(
                surface: surface,
                quotaState: quotaState,
                errorCategory: errorCategory
            )
        ))
    }

    func trackGenerationBlockedByQuota(
        surface: OnboardingAnalyticsGenerationSurface,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .generationBlockedByQuota,
            properties: properties(
                surface: surface,
                quotaState: quotaState,
                paywallContext: surface == .keyboardExtension ? .keyboard : .generationQuota,
                errorCategory: .quotaExhausted
            )
        ))
    }

    func trackFreeGenerationUsed(
        surface: OnboardingAnalyticsGenerationSurface,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .freeGenerationUsed,
            properties: properties(surface: surface, quotaState: quotaState)
        ))
    }

    func trackPaywallShown(
        context: OnboardingAnalyticsPaywallContext,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .paywallShown,
            properties: properties(
                quotaState: quotaState,
                paywallContext: context
            )
        ))
    }

    func trackPaywallCTATapped(
        context: OnboardingAnalyticsPaywallContext,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .paywallCTATapped,
            properties: properties(
                quotaState: quotaState,
                paywallContext: context,
                productId: .unlimitedReplies
            )
        ))
    }

    func trackPurchaseStarted(
        context: OnboardingAnalyticsPaywallContext,
        productId: OnboardingAnalyticsProductID = .unlimitedReplies,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .purchaseStarted,
            properties: properties(
                quotaState: quotaState,
                paywallContext: context,
                productId: productId,
                purchaseOutcome: .started
            )
        ))
    }

    func trackPurchaseFinished(
        outcome: OnboardingAnalyticsPurchaseOutcome,
        context: OnboardingAnalyticsPaywallContext,
        errorCategory: OnboardingAnalyticsErrorCategory? = nil,
        productId: OnboardingAnalyticsProductID = .unlimitedReplies,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .purchaseFinished,
            properties: properties(
                quotaState: quotaState,
                paywallContext: context,
                productId: productId,
                purchaseOutcome: outcome,
                errorCategory: errorCategory
            )
        ))
    }

    func trackRestoreStarted(
        context: OnboardingAnalyticsPaywallContext,
        productId: OnboardingAnalyticsProductID = .unlimitedReplies,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .restoreStarted,
            properties: properties(
                quotaState: quotaState,
                paywallContext: context,
                productId: productId,
                purchaseOutcome: .started
            )
        ))
    }

    func trackRestoreFinished(
        outcome: OnboardingAnalyticsPurchaseOutcome,
        context: OnboardingAnalyticsPaywallContext,
        errorCategory: OnboardingAnalyticsErrorCategory? = nil,
        productId: OnboardingAnalyticsProductID = .unlimitedReplies,
        quotaState: OnboardingAnalyticsQuotaState
    ) {
        track(OnboardingAnalyticsEvent(
            name: .restoreFinished,
            properties: properties(
                quotaState: quotaState,
                paywallContext: context,
                productId: productId,
                purchaseOutcome: outcome,
                errorCategory: errorCategory
            )
        ))
    }

    private func properties(
        surface: OnboardingAnalyticsGenerationSurface? = nil,
        quotaState: OnboardingAnalyticsQuotaState? = nil,
        paywallContext: OnboardingAnalyticsPaywallContext? = nil,
        productId: OnboardingAnalyticsProductID? = nil,
        purchaseOutcome: OnboardingAnalyticsPurchaseOutcome? = nil,
        permissionStatus: OnboardingAnalyticsPermissionStatus? = nil,
        errorCategory: OnboardingAnalyticsErrorCategory? = nil
    ) -> OnboardingAnalyticsProperties {
        OnboardingAnalyticsProperties(
            generationSurface: surface,
            paywallContext: paywallContext,
            freeGenerationsUsed: quotaState?.freeGenerationsUsed,
            freeGenerationsRemaining: quotaState?.freeGenerationsRemaining,
            freeGenerationLimit: quotaState?.freeGenerationLimit,
            productId: productId,
            purchaseOutcome: purchaseOutcome,
            permissionStatus: permissionStatus,
            errorCategory: errorCategory
        )
    }
}

extension OnboardingAnalyticsErrorCategory {
    nonisolated init(error: Error) {
        if let instaReplyError = error as? InstaReplyError {
            switch instaReplyError {
            case .emptyResponse:
                self = .emptyResponse
            case .rateLimitExceeded:
                self = .rateLimited
            case .appleIntelligenceUnavailable:
                self = .appleIntelligenceUnavailable
            case .appleIntelligenceGenerationFailed:
                self = .generationFailed
            case .freeGenerationLimitReached:
                self = .quotaExhausted
            case .purchaseStateUnavailable:
                self = .purchaseStateUnavailable
            case .unknownError:
                self = .unknown
            }
            return
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            self = .networkUnavailable
        } else {
            self = .unknown
        }
    }
}
