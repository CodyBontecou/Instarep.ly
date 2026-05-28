//
//  APIConfig.swift
//  InstaReply
//
//  Centralized API configuration for all network requests
//

import Foundation

enum APIConfig {
    /// Base URL for the backend API.
    /// Backend services are kept behind a feature flag while we prototype local-only generation.
    /// Can be overridden using API_BASE_URL environment variable for testing.
    static let baseURL = ProcessInfo.processInfo.environment["API_BASE_URL"]
        ?? "https://instarep-ly-api.costream.workers.dev"

    /// Constructs a full URL from a path
    /// - Parameter path: API endpoint path (e.g., "/api/auth")
    /// - Returns: Complete URL for the endpoint
    static func endpoint(_ path: String) -> URL {
        guard let url = URL(string: "\(baseURL)\(path)") else {
            fatalError("Invalid URL: \(baseURL)\(path)")
        }
        return url
    }
}

/// Central switches for experimental service migrations.
/// Keep the backend path available for quick rollback while the Apple Intelligence path is validated.
enum FeatureFlags {
    /// First-pass local-only mode: no backend auth, credits, profile sync, or third-party LLM calls.
    static let useOnDeviceAppleIntelligence = true

    /// Existing backend mode. Flip this back on if local-only generation needs to be rolled back.
    static let useBackendServices = !useOnDeviceAppleIntelligence
}
