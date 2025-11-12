//
//  SkeletonView.swift
//  Instarep.ly
//
//  Reusable skeleton loader components for loading states
//  Uses native iOS redacted modifier for efficient, battery-friendly skeleton screens
//

import SwiftUI

// MARK: - Skeleton Base View

/// A lightweight skeleton loader using native iOS redacted modifier
/// This is much more efficient than custom gradient animations
struct SkeletonView: View {
    let width: CGFloat?
    let height: CGFloat
    let cornerRadius: CGFloat

    init(
        width: CGFloat? = nil,
        height: CGFloat = 20,
        cornerRadius: CGFloat = 4
    ) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        Rectangle()
            .fill(Color(.systemGray5))
            .frame(width: width, height: height)
            .cornerRadius(cornerRadius)
            .redacted(reason: .placeholder)
    }
}

// MARK: - Profile Skeleton Card

/// Skeleton loader for a profile row
struct ProfileSkeletonRow: View {
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                // Profile name
                Text("Loading Profile Name")
                    .font(.headline)
                    .frame(width: 150, alignment: .leading)

                // Preset and language info
                HStack(spacing: 8) {
                    Text("Loading Preset")
                        .font(.caption)
                        .frame(width: 100, alignment: .leading)
                    Text("Language")
                        .font(.caption)
                        .frame(width: 80, alignment: .leading)
                }
            }

            Spacer()

            // Menu button placeholder
            Circle()
                .fill(Color(.systemGray5))
                .frame(width: 30, height: 30)
        }
        .padding(.vertical, 8)
        .redacted(reason: .placeholder)
    }
}

// MARK: - Statistics Card Skeleton

/// Skeleton loader for the statistics card
struct StatisticsCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Title
            Text("Statistics Title")
                .font(.headline)
                .frame(width: 120, alignment: .leading)

            // Main stat number
            Text("1234")
                .font(.largeTitle)
                .fontWeight(.bold)
                .frame(width: 80, alignment: .leading)

            // Breakdown items
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Circle()
                        .frame(width: 12, height: 12)
                    Text("Breakdown item one")
                        .font(.caption)
                        .frame(width: 140, alignment: .leading)
                }

                HStack {
                    Circle()
                        .frame(width: 12, height: 12)
                    Text("Breakdown item two text")
                        .font(.caption)
                        .frame(width: 160, alignment: .leading)
                }
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: 2)
        .redacted(reason: .placeholder)
    }
}

// MARK: - Product Card Skeleton

/// Skeleton loader for a paywall product card
struct ProductCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    // Product title
                    Text("Product Name")
                        .font(.headline)
                        .frame(width: 100, alignment: .leading)

                    // Price
                    Text("$9.99")
                        .font(.title3)
                        .fontWeight(.bold)
                        .frame(width: 60, alignment: .leading)
                }

                Spacer()

                // Selection indicator
                Circle()
                    .frame(width: 24, height: 24)
            }

            // Description or additional info
            Text("Product description text here")
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
        .redacted(reason: .placeholder)
    }
}

// MARK: - List Skeleton

/// A skeleton loader for a list of items
struct SkeletonList<SkeletonRow: View>: View {
    let count: Int
    let skeletonRow: () -> SkeletonRow

    init(count: Int = 3, @ViewBuilder skeletonRow: @escaping () -> SkeletonRow) {
        self.count = count
        self.skeletonRow = skeletonRow
    }

    var body: some View {
        ForEach(0..<count, id: \.self) { _ in
            skeletonRow()
        }
    }
}

// MARK: - Previews

#Preview("Skeleton View") {
    VStack(spacing: 20) {
        SkeletonView(width: 200, height: 20)
        SkeletonView(width: 150, height: 16)
        SkeletonView(width: 100, height: 12)
    }
    .padding()
}

#Preview("Profile Skeleton") {
    List {
        SkeletonList(count: 3) {
            ProfileSkeletonRow()
        }
    }
    .listStyle(.insetGrouped)
}

#Preview("Statistics Skeleton") {
    StatisticsCardSkeleton()
        .padding()
}

#Preview("Product Skeleton") {
    VStack(spacing: 12) {
        ProductCardSkeleton()
        ProductCardSkeleton()
    }
    .padding()
}
