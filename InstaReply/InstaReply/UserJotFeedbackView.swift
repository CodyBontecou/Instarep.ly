import SwiftUI
import WebKit
import os

/// A view that displays the Userjot feedback widget with authenticated user context
struct UserJotFeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isLoading = true
    @State private var currentURL: URL?
    @State private var showError = false
    @State private var errorMessage = ""

    private let logger = Logger(subsystem: "com.bontecou.InstaReply", category: "UserJotFeedback")

    private let baseURL = "https://instareply.userjot.com"

    var body: some View {
        NavigationStack {
            ZStack {
                if let feedbackURL = buildFeedbackURL() {
                    WebView(
                        url: feedbackURL,
                        onNavigationChange: { url in
                            currentURL = url
                            isLoading = false
                        },
                        injectUserScript: buildUserIdentificationScript()
                    )
                    .ignoresSafeArea(.all, edges: .bottom)

                    if isLoading {
                        LoadingOverlay()
                    }
                } else {
                    ErrorStateView(
                        message: "Unable to load feedback page. Please try again.",
                        action: {
                            dismiss()
                        }
                    )
                }
            }
            .navigationTitle("Give Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") {
                    dismiss()
                }
            } message: {
                Text(errorMessage)
            }
        }
    }

    /// Builds the feedback URL with user identification parameters
    private func buildFeedbackURL() -> URL? {
        guard var components = URLComponents(string: baseURL) else {
            logger.error("Failed to create URL components from base URL")
            return nil
        }

        // Try to get authenticated user info
        if let user = AuthService.shared.currentUser,
           let email = user.email {

            // Add user identification as query parameters
            // This is a common pattern for feedback widgets
            var queryItems: [URLQueryItem] = []

            // User email for identification
            queryItems.append(URLQueryItem(name: "user_email", value: email))

            // User ID for tracking
            queryItems.append(URLQueryItem(name: "user_id", value: user.id))

            components.queryItems = queryItems

            logger.info("Building feedback URL with user: \(email)")
        } else {
            logger.warning("No authenticated user found, loading feedback without identification")
        }

        return components.url
    }

    /// Builds JavaScript to inject user identification into the page
    /// This attempts to identify the user using common widget patterns
    private func buildUserIdentificationScript() -> String? {
        guard let user = AuthService.shared.currentUser,
              let email = user.email else {
            return nil
        }

        // Escape the email and ID for safe JavaScript injection
        let escapedEmail = email.replacingOccurrences(of: "'", with: "\\'")
        let escapedId = user.id.replacingOccurrences(of: "'", with: "\\'")

        // Try multiple common patterns for user identification
        // Different feedback platforms use different methods
        let script = """
        (function() {
            try {
                // Store user data for potential use by widget
                window.instaReplyUser = {
                    id: '\(escapedId)',
                    email: '\(escapedEmail)'
                };

                // Try to identify user if Userjot API is available
                if (typeof window.Userjot !== 'undefined') {
                    if (window.Userjot.identify) {
                        window.Userjot.identify('\(escapedId)', {
                            email: '\(escapedEmail)'
                        });
                    }
                }

                // Alternative: Try global identify function
                if (typeof window.identify !== 'undefined') {
                    window.identify('\(escapedId)', {
                        email: '\(escapedEmail)'
                    });
                }

                console.log('User identification attempted for:', '\(escapedEmail)');
            } catch (e) {
                console.error('Failed to identify user:', e);
            }
        })();
        """

        return script
    }
}

// MARK: - Loading Overlay
private struct LoadingOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()

            ProgressView()
                .progressViewStyle(.circular)
                .scaleEffect(1.5)
                .frame(width: 100, height: 100)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(.systemBackground))
                )
        }
    }
}

// MARK: - Error State View
private struct ErrorStateView: View {
    let message: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 60))
                .foregroundColor(.orange)

            Text(message)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)

            Button("Go Back") {
                action()
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }
}

#Preview("Feedback View") {
    UserJotFeedbackView()
}
