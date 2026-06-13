//
//  OnboardingExperimentAssignment.swift
//  Instarep.ly
//
//  Sticky install-local assignment for onboarding/freemium analytics.
//

import Foundation

nonisolated struct OnboardingExperimentAssignment: Codable, Equatable, Sendable {
    let experimentId: String
    let variantId: String
    let assignedAt: Date
}

nonisolated final class OnboardingExperimentAssignmentStore: @unchecked Sendable {
    static let currentExperimentId = "onboarding_freemium_activation"
    static let baselineVariantId = "baseline_20_free"

    private static let defaultKey = "onboarding.analytics.experiment.assignment.v1"

    private let defaults: OnboardingAnalyticsDefaultsStoring
    private let key: String
    private let now: @Sendable () -> Date
    private let queue = DispatchQueue(label: "com.bontecou.InstaReply.onboarding-experiment-assignment")

    init(
        defaults: OnboardingAnalyticsDefaultsStoring = SystemOnboardingAnalyticsDefaults(),
        key: String = OnboardingExperimentAssignmentStore.defaultKey,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.defaults = defaults
        self.key = key
        self.now = now
    }

    func assignment() -> OnboardingExperimentAssignment {
        queue.sync {
            if let persistedAssignment = loadAssignment(), isValid(persistedAssignment) {
                return persistedAssignment
            }

            let assignment = OnboardingExperimentAssignment(
                experimentId: Self.currentExperimentId,
                variantId: Self.baselineVariantId,
                assignedAt: now()
            )
            save(assignment)
            return assignment
        }
    }

    private func loadAssignment() -> OnboardingExperimentAssignment? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(OnboardingExperimentAssignment.self, from: data)
    }

    private func save(_ assignment: OnboardingExperimentAssignment) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        guard let data = try? encoder.encode(assignment) else { return }
        defaults.set(data, forKey: key)
    }

    private func isValid(_ assignment: OnboardingExperimentAssignment) -> Bool {
        assignment.experimentId == Self.currentExperimentId
            && assignment.variantId == Self.baselineVariantId
    }
}
