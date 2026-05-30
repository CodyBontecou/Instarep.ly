//
//  ModelSettingsView.swift
//  Instarep.ly
//
//  Local AI model information
//

import SwiftUI

struct ModelSettingsView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.purple)
                        .padding(.top, 20)

                    Text("AI Model")
                        .font(.system(size: 28, weight: .bold))

                    Text("Replies are generated on device with Apple Intelligence. No backend, third-party LLM service, account, or credit system is used.")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                ProviderCard(
                    name: "Apple Intelligence",
                    description: "On-device generation with Apple's built-in model",
                    icon: "apple.intelligence",
                    color: .purple
                )
                .padding(.horizontal, 20)

                VStack(spacing: 8) {
                    Text("ℹ️ Requires an Apple Intelligence-capable device with Apple Intelligence enabled")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)

                    Text("If Apple Intelligence is unavailable, reply generation will explain what needs to be enabled.")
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
    }
}

// MARK: - Provider Card
struct ProviderCard: View {
    let name: String
    let description: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(0.15))
                    .frame(width: 56, height: 56)

                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(color)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)

                    Text("LOCAL")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.purple)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }

                Text(description)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 24))
                .foregroundColor(color)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(color.opacity(0.3), lineWidth: 2)
        )
    }
}

#Preview {
    NavigationStack {
        ModelSettingsView()
    }
}
