//
//  ModelSettingsView.swift
//  Instarep.ly
//
//  Advanced settings for selecting AI model provider
//

import SwiftUI

struct ModelSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedProvider: String?

    private let storage = AppGroupStorage.shared

    // Available providers with display information
    private var providers: [(id: String, name: String, description: String, icon: String, color: Color)] {
        if FeatureFlags.useOnDeviceAppleIntelligence {
            return [
                ("apple_intelligence", "Apple Intelligence", "On-device generation with Apple's built-in model", "apple.intelligence", .purple)
            ]
        }

        return [
            ("gemini", "Google Gemini", "Fast & efficient AI by Google", "sparkles", .blue),
            ("anthropic", "Claude", "Thoughtful AI by Anthropic", "lightbulb.fill", .orange)
        ]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Header
                VStack(spacing: 8) {
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.purple)
                        .padding(.top, 20)

                    Text("AI Model")
                        .font(.system(size: 28, weight: .bold))

                    Text(FeatureFlags.useOnDeviceAppleIntelligence ? "Replies are generated on device with Apple Intelligence. No third-party LLM service or backend is used." : "Choose your preferred AI provider. All models cost the same and deliver high-quality replies.")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                // Provider Selection
                VStack(spacing: 12) {
                    ForEach(providers, id: \.id) { provider in
                        ProviderCard(
                            id: provider.id,
                            name: provider.name,
                            description: provider.description,
                            icon: provider.icon,
                            color: provider.color,
                            isSelected: selectedProvider == provider.id,
                            isDefault: FeatureFlags.useOnDeviceAppleIntelligence ? provider.id == "apple_intelligence" : provider.id == "gemini",
                            onTap: {
                                selectedProvider = provider.id
                                storage.saveSelectedModelProvider(provider.id)
                            }
                        )
                    }
                }
                .padding(.horizontal, 20)

                // Info Footer
                VStack(spacing: 8) {
                    Text(FeatureFlags.useOnDeviceAppleIntelligence ? "ℹ️ Requires an Apple Intelligence-capable device with Apple Intelligence enabled" : "ℹ️ Default: Google Gemini")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)

                    Text(FeatureFlags.useOnDeviceAppleIntelligence ? "If Apple Intelligence is unavailable, reply generation will explain what needs to be enabled." : "All models are equally powerful and cost the same. Choose based on your preference.")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                .padding(.bottom, 20)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("AI Model")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Load current selection or default based on active generation mode.
            selectedProvider = FeatureFlags.useOnDeviceAppleIntelligence
                ? "apple_intelligence"
                : (storage.getSelectedModelProvider() ?? "gemini")
        }
    }
}

// MARK: - Provider Card
struct ProviderCard: View {
    let id: String
    let name: String
    let description: String
    let icon: String
    let color: Color
    let isSelected: Bool
    let isDefault: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 16) {
                // Icon
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(color.opacity(0.15))
                        .frame(width: 56, height: 56)

                    Image(systemName: icon)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(color)
                }

                // Text content
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.primary)

                        if isDefault {
                            Text("DEFAULT")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.blue)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }

                    Text(description)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                Spacer()

                // Selection indicator
                ZStack {
                    Circle()
                        .strokeBorder(isSelected ? color : Color(.tertiaryLabel), lineWidth: 2)
                        .frame(width: 24, height: 24)

                    if isSelected {
                        Circle()
                            .fill(color)
                            .frame(width: 14, height: 14)
                    }
                }
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? color.opacity(0.3) : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack {
        ModelSettingsView()
    }
}
