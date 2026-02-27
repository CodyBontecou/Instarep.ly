//
//  APIConfig.swift
//  InstaReply
//
//  Centralized API configuration for all network requests
//

import Foundation

enum APIConfig {
    /// Base URL for the backend API
    /// Can be overridden using API_BASE_URL environment variable for testing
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
