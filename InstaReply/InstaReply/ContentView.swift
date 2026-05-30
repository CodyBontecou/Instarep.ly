//
//  ContentView.swift
//  Instarep.ly
//
//  Main app view
//

import SwiftUI

struct ContentView: View {
    @Binding var showSettingsFromDeepLink: Bool
    @Binding var showCreateProfileFromDeepLink: Bool
    @Binding var showProfilesFromDeepLink: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var showingSettings = false
    @State private var testComment = ""
    @State private var generatedReply = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var showKeyboardReadyToast = false
    @State private var isInitialLoading = true
    @FocusState private var isTextEditorFocused: Bool

    private let storage = AppGroupStorage.shared
    private let llmService = LLMService.shared
    private let profileService = ProfileService.shared

    var body: some View {
        ZStack {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 24) {
                        header
                        StatisticsCard()
                        replyTester
                        Spacer()
                    }
                    .padding()
                    .frame(maxWidth: horizontalSizeClass == .regular ? 600 : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.immediately)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: { showingSettings = true }) {
                            Image(systemName: "gearshape.fill")
                        }
                    }
                }
                .sheet(isPresented: $showingSettings) {
                    SettingsView(
                        showCreateProfileFromDeepLink: $showCreateProfileFromDeepLink,
                        showProfilesFromDeepLink: $showProfilesFromDeepLink
                    )
                    .presentationDetents(horizontalSizeClass == .regular ? [.large] : [.large])
                    .presentationDragIndicator(.visible)
                }
                .toast(isShowing: $showKeyboardReadyToast, message: "content.toast.keyboard_ready".localized, icon: "checkmark.circle.fill", duration: 3.0)
                .onChange(of: showSettingsFromDeepLink) {
                    if showSettingsFromDeepLink {
                        showingSettings = true
                        showSettingsFromDeepLink = false
                    }
                }
                .onChange(of: showCreateProfileFromDeepLink) {
                    if showCreateProfileFromDeepLink {
                        showingSettings = true
                    }
                }
                .onChange(of: showProfilesFromDeepLink) {
                    if showProfilesFromDeepLink {
                        showingSettings = true
                    }
                }
            }

            if isInitialLoading {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()

                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.5)
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))

                    Text("Loading...")
                        .foregroundColor(.white)
                        .font(.subheadline)
                }
            }
        }
        .task {
            try? await profileService.ensureDefaultProfileExists()
            isInitialLoading = false

            if !storage.hasShownKeyboardReadyToast() {
                try? await Task.sleep(nanoseconds: 200_000_000)
                showKeyboardReadyToast = true
                storage.markKeyboardReadyToastAsShown()
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 80, height: 80)

            Text("Instarep.ly")
                .font(.title)
                .fontWeight(.bold)

            Text("content.app_subtitle".localized)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding(.top, 20)
    }

    private var replyTester: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("content.test_section.title".localized)
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                Text("content.test_section.comment_label".localized)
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
                    .focused($isTextEditorFocused)
            }

            Button(action: generateTestReply) {
                HStack {
                    if isGenerating {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "sparkles")
                    }
                    Text(isGenerating ? "content.test_section.generating".localized : "content.test_section.generate_button".localized)
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(testComment.isEmpty || isGenerating ? Color.gray : Color.brandPrimary)
                .foregroundColor(.white)
                .cornerRadius(10)
            }
            .disabled(testComment.isEmpty || isGenerating)

            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.brandError)
                    .padding(8)
                    .background(Color.brandError.opacity(0.1))
                    .cornerRadius(8)
            }

            if !generatedReply.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("content.test_section.generated_reply_label".localized)
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    Text(generatedReply)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.brandLight.opacity(0.2))
                        .cornerRadius(8)

                    Button(action: {
                        UIPasteboard.general.string = generatedReply
                    }) {
                        Label("content.test_section.copy_button".localized, systemImage: "doc.on.doc")
                            .font(.subheadline)
                    }
                }
            }
        }
        .padding()
        .background(Color.brandBackground)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }

    private func generateTestReply() {
        errorMessage = nil
        generatedReply = ""
        isGenerating = true

        Task {
            do {
                let reply = try await llmService.generateReply(for: testComment)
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

// MARK: - Statistics Card

struct StatisticsCard: View {
    private let storage = AppGroupStorage.shared

    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("On-device AI")
                .font(.headline)

            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(storage.getUsageCount())")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundColor(colorScheme == .dark ? .white : .brandPrimary)

                    Text("Replies generated locally")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text("Powered by Apple Intelligence")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    Text("No backend, credits, or third-party LLM calls")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    Text("Requires an Apple Intelligence-capable device")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Image(systemName: "apple.intelligence")
                    .font(.system(size: 40))
                    .foregroundColor(.brandLight.opacity(0.7))
            }
        }
        .padding()
        .background(Color.brandBackground)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

// MARK: - Toast View

struct ToastView: View {
    let message: String
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(.white)
            Text(message)
                .foregroundColor(.white)
                .fontWeight(.medium)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.brandMedium)
        .cornerRadius(10)
        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
    }
}

// MARK: - Toast Modifier

struct ToastModifier: ViewModifier {
    @Binding var isShowing: Bool
    let message: String
    let icon: String
    let duration: Double

    func body(content: Content) -> some View {
        ZStack {
            content

            if isShowing {
                VStack {
                    ToastView(message: message, icon: icon)
                        .padding(.top, 50)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.5, dampingFraction: 0.7), value: isShowing)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                        withAnimation {
                            isShowing = false
                        }
                    }
                }
            }
        }
    }
}

extension View {
    func toast(isShowing: Binding<Bool>, message: String, icon: String = "checkmark.circle.fill", duration: Double = 3.0) -> some View {
        self.modifier(ToastModifier(isShowing: isShowing, message: message, icon: icon, duration: duration))
    }
}

#Preview {
    ContentView(
        showSettingsFromDeepLink: .constant(false),
        showCreateProfileFromDeepLink: .constant(false),
        showProfilesFromDeepLink: .constant(false)
    )
}
