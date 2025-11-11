import SwiftUI
import WebKit

/// A SwiftUI wrapper for WKWebView that provides a simple way to display web content
struct WebView: UIViewRepresentable {
    let url: URL
    let onNavigationChange: ((URL?) -> Void)?
    let userAgent: String?
    let injectUserScript: String?

    /// Initialize a WebView with a URL
    /// - Parameters:
    ///   - url: The URL to load
    ///   - onNavigationChange: Optional callback when navigation occurs
    ///   - userAgent: Optional custom user agent string
    ///   - injectUserScript: Optional JavaScript to inject on page load
    init(
        url: URL,
        onNavigationChange: ((URL?) -> Void)? = nil,
        userAgent: String? = nil,
        injectUserScript: String? = nil
    ) {
        self.url = url
        self.onNavigationChange = onNavigationChange
        self.userAgent = userAgent
        self.injectUserScript = injectUserScript
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()

        // Inject user script if provided
        if let script = injectUserScript {
            let userScript = WKUserScript(
                source: script,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
            configuration.userContentController.addUserScript(userScript)
        }

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator

        // Set custom user agent if provided
        if let userAgent = userAgent {
            webView.customUserAgent = userAgent
        }

        // Allow inline media playback
        configuration.allowsInlineMediaPlayback = true

        // Load the URL
        let request = URLRequest(url: url)
        webView.load(request)

        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // Only reload if URL changed
        if webView.url != url {
            let request = URLRequest(url: url)
            webView.load(request)
        }
    }

    class Coordinator: NSObject, WKNavigationDelegate {
        let parent: WebView

        init(parent: WebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            parent.onNavigationChange?(webView.url)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.onNavigationChange?(webView.url)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            print("WebView navigation failed: \(error.localizedDescription)")
        }
    }
}

#Preview {
    WebView(url: URL(string: "https://www.apple.com")!)
}
