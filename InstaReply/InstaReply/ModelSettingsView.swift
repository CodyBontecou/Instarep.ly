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
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Apple Intelligence")
                            .font(.system(.title2, weight: .semibold))
                            .foregroundStyle(.primary)

                        Text("On-device replies")
                            .font(.system(.callout))
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    Text("Hugging Face models are on their way.")
                        .font(.system(.subheadline))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Text("Requires Apple Intelligence on a compatible device.")
                    .font(.system(.footnote))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("AI Model")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        ModelSettingsView()
    }
}
