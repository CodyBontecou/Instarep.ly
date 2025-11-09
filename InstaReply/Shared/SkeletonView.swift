//
//  SkeletonView.swift
//  Instarep.ly
//
//  Reusable skeleton loader components for loading states
//

import SwiftUI

// MARK: - Skeleton Base View

/// A shimmering skeleton loader view with customizable shape
struct SkeletonView: View {
    let width: CGFloat?
    let height: CGFloat
    let cornerRadius: CGFloat

    @State private var isAnimating = false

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
            .fill(
                LinearGradient(
                    colors: [
                        Color(.systemGray5),
                        Color(.systemGray6),
                        Color(.systemGray5)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: width, height: height)
            .cornerRadius(cornerRadius)
            .overlay(
                GeometryReader { geometry in
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0),
                                    Color.white.opacity(0.3),
                                    Color.white.opacity(0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geometry.size.width * 0.5)
                        .offset(x: isAnimating ? geometry.size.width : -geometry.size.width * 0.5)
                }
            )
            .cornerRadius(cornerRadius)
            .onAppear {
                withAnimation(
                    .linear(duration: 1.5)
                    .repeatForever(autoreverses: false)
                ) {
                    isAnimating = true
                }
            }
    }
}

// MARK: - Profile Skeleton Card

/// Skeleton loader for a profile row
struct ProfileSkeletonRow: View {
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                // Profile name
                SkeletonView(width: 150, height: 20, cornerRadius: 4)

                // Preset and language info
                HStack(spacing: 8) {
                    SkeletonView(width: 100, height: 14, cornerRadius: 3)
                    SkeletonView(width: 80, height: 14, cornerRadius: 3)
                }
            }

            Spacer()

            // Menu button placeholder
            SkeletonView(width: 30, height: 30, cornerRadius: 15)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Statistics Card Skeleton

/// Skeleton loader for the statistics card
struct StatisticsCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Title
            SkeletonView(width: 120, height: 18, cornerRadius: 4)

            // Main stat number
            SkeletonView(width: 80, height: 32, cornerRadius: 6)

            // Breakdown items
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SkeletonView(width: 12, height: 12, cornerRadius: 6)
                    SkeletonView(width: 140, height: 14, cornerRadius: 3)
                }

                HStack {
                    SkeletonView(width: 12, height: 12, cornerRadius: 6)
                    SkeletonView(width: 160, height: 14, cornerRadius: 3)
                }
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: 2)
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
                    SkeletonView(width: 100, height: 20, cornerRadius: 4)

                    // Price
                    SkeletonView(width: 60, height: 24, cornerRadius: 4)
                }

                Spacer()

                // Selection indicator
                SkeletonView(width: 24, height: 24, cornerRadius: 12)
            }

            // Description or additional info
            SkeletonView(width: nil, height: 14, cornerRadius: 3)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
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
