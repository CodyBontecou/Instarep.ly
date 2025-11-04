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

    private let storage = AppGroupStorage.shared
    private let openAI = OpenAIService.shared

    var body: some View {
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
                            .background(storage.hasAPIKey() ? Color.blue : Color.gray)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                        }
                        .disabled(!storage.hasAPIKey() || testComment.isEmpty || isGenerating)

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
                SettingsView()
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

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: storage.hasAPIKey() ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(storage.hasAPIKey() ? .green : .orange)
                Text(storage.hasAPIKey() ? "Keyboard Ready" : "Setup Required")
                    .fontWeight(.semibold)
                Spacer()
            }

            if !storage.hasAPIKey() {
                Text("Add your OpenAI API key in Settings to start generating replies.")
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
        .background(storage.hasAPIKey() ? Color.green.opacity(0.1) : Color.orange.opacity(0.1))
        .cornerRadius(12)
    }
}

// MARK: - Statistics Card

struct StatisticsCard: View {
    private let storage = AppGroupStorage.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Usage Statistics")
                .font(.headline)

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
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

#Preview {
    ContentView()
}
