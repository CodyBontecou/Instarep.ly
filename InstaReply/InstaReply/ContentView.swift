//
//  ContentView.swift
//  Instarep.ly
//
//  Main app view
//

import SwiftUI

struct ContentView: View {
    @State private var showingSettings = false
    @State private var testComment = ""
    @State private var generatedReply = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var isAuthenticated = false

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared
    private let authService = AuthService.shared

    private var canGenerateReply: Bool {
        if openAI.isAPIKeyRequired {
            return storage.hasAPIKey()
        } else {
            return storage.hasAuthToken()
        }
    }

    var body: some View {
        Group {
            if !openAI.isAPIKeyRequired && !isAuthenticated {
                // Backend mode requires authentication
                AuthView(isAuthenticated: $isAuthenticated)
            } else {
                mainView
            }
        }
        .onAppear {
            // Check if user is already authenticated
            if !openAI.isAPIKeyRequired {
                isAuthenticated = storage.hasAuthToken()
            } else {
                isAuthenticated = true // Direct mode doesn't need auth
            }
        }
    }

    private var mainView: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    VStack(spacing: 8) {
                        Image(systemName: "keyboard.badge.ellipsis")
                            .font(.system(size: 60))
                            .foregroundColor(.blue)

                        Text("Instarep.ly")
                            .font(.title)
                            .fontWeight(.bold)

                        Text("AI-Powered Reply Keyboard")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 20)

                    // Status Card
                    StatusCard()

                    // Test Section
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Test Your Keyboard")
                            .font(.headline)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Comment to Reply To:")
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            TextEditor(text: $testComment)
                                .frame(height: 100)
                                .padding(8)
                                .background(Color(.systemGray6))
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color(.systemGray4), lineWidth: 1)
                                )
                        }

                        Button(action: generateTestReply) {
                            HStack {
                                if isGenerating {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                } else {
                                    Image(systemName: "sparkles")
                                }
                                Text(isGenerating ? "Generating..." : "Generate Reply")
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(canGenerateReply ? Color.blue : Color.gray)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                        }
                        .disabled(!canGenerateReply || testComment.isEmpty || isGenerating)

                        if let error = errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                                .padding(8)
                                .background(Color.red.opacity(0.1))
                                .cornerRadius(8)
                        }

                        if !generatedReply.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Generated Reply:")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)

                                Text(generatedReply)
                                    .padding()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.blue.opacity(0.1))
                                    .cornerRadius(8)

                                Button(action: {
                                    UIPasteboard.general.string = generatedReply
                                }) {
                                    Label("Copy to Clipboard", systemImage: "doc.on.doc")
                                        .font(.subheadline)
                                }
                            }
                        }
                    }
                    .padding()
                    .background(Color(.systemBackground))
                    .cornerRadius(12)
                    .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)

                    // Statistics
                    StatisticsCard()

                    Spacer()
                }
                .padding()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showingSettings = true }) {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView(onSignOut: {
                    isAuthenticated = false
                })
            }
        }
    }

    private func generateTestReply() {
        errorMessage = nil
        generatedReply = ""
        isGenerating = true

        Task {
            do {
                let reply = try await openAI.generateReply(for: testComment)
                await MainActor.run {
                    generatedReply = reply
                    isGenerating = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isGenerating = false
                }
            }
        }
    }
}

// MARK: - Status Card

struct StatusCard: View {
    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared

    var isReady: Bool {
        if openAI.isAPIKeyRequired {
            return storage.hasAPIKey()
        } else {
            return storage.hasAuthToken()
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: isReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(isReady ? .green : .orange)
                Text(isReady ? "Keyboard Ready" : "Setup Required")
                    .fontWeight(.semibold)
                Spacer()
            }

            if !isReady {
                Text(openAI.isAPIKeyRequired ? "Add your OpenAI API key in Settings to start generating replies." : "Sign in to start generating replies.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Your keyboard is ready to use! Switch to it in any app.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .background(isReady ? Color.green.opacity(0.1) : Color.orange.opacity(0.1))
        .cornerRadius(12)
    }
}

// MARK: - Statistics Card

struct StatisticsCard: View {
    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared
    private let authService = AuthService.shared

    @ObservedObject private var storeKitService = StoreKitService.shared

    @State private var userStats: UserUsageStats?
    @State private var statsError: String?
    @State private var isLoading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Usage Statistics")
                    .font(.headline)
                Spacer()
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                }
            }

            if let error = statsError, !openAI.isAPIKeyRequired {
                // Show error state
                VStack(spacing: 12) {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.title2)
                        Text(error)
                            .foregroundColor(.secondary)
                    }

                    Button(action: fetchUserStats) {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text("Retry")
                        }
                        .font(.caption)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.blue.opacity(0.1))
                        .foregroundColor(.blue)
                        .cornerRadius(8)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
            } else if let stats = userStats, !openAI.isAPIKeyRequired {
                // Show backend usage stats
                VStack(spacing: 16) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(stats.usageCount)")
                                .font(.title)
                                .fontWeight(.bold)
                            Text("Used This Month")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("\(stats.remainingRequests)")
                                .font(.title)
                                .fontWeight(.bold)
                                .foregroundColor(.blue)
                            Text("Remaining")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    ProgressView(value: Double(stats.usageCount), total: Double(stats.usageLimit))
                        .tint(.blue)

                    HStack {
                        Text("Plan: \(stats.tier.capitalized)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("Resets: \(formatResetDate(stats.resetAt))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            } else {
                // Show local usage count (direct mode)
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(storage.getUsageCount())")
                            .font(.title)
                            .fontWeight(.bold)
                        Text("Replies Generated")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.blue.opacity(0.3))
                }
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
        .onAppear {
            if !openAI.isAPIKeyRequired && storage.hasAuthToken() {
                fetchUserStats()
            }
        }
        .refreshable {
            if !openAI.isAPIKeyRequired && storage.hasAuthToken() {
                await fetchUserStatsAsync()
            }
        }
        .onChange(of: storeKitService.isSubscribed) { oldValue, newValue in
            // Refresh stats when subscription status changes
            if newValue != oldValue && !openAI.isAPIKeyRequired && storage.hasAuthToken() {
                Task {
                    // Add a small delay to allow backend sync to complete
                    try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds
                    await fetchUserStatsAsync()
                }
            }
        }
    }

    private func fetchUserStats() {
        isLoading = true
        Task {
            await fetchUserStatsAsync()
        }
    }

    private func fetchUserStatsAsync() async {
        do {
            userStats = try await authService.getUserStats()
            statsError = nil
            isLoading = false
        } catch {
            isLoading = false
            userStats = nil
            statsError = "Failed to load usage stats"
            print("Failed to fetch user stats: \(error)")
        }
    }

    private func formatResetDate(_ timestamp: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000)
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }
}

#Preview {
    ContentView()
}
