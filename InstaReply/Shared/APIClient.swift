import Foundation

enum APIError: LocalizedError {
    case maxRetriesExceeded
    case invalidResponse
    case notSubscribed
    case serverError(Int)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .maxRetriesExceeded:
            return "Network request failed after multiple attempts"
        case .invalidResponse:
            return "Unexpected response from server"
        case .notSubscribed:
            return "Subscription required to access this feature"
        case .serverError(let code):
            return "Server error (\(code))"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        }
    }
}

class APIClient {
    static let shared = APIClient()

    private let maxRetries = 3
    private let baseDelay: UInt64 = 1_000_000_000  // 1 second in nanoseconds
    private let storage = AppGroupStorage.shared

    // MARK: - Device-Authenticated Requests

    /// Performs a POST request with X-Device-ID header for subscription-based authentication
    func post<T: Decodable, B: Encodable>(
        path: String,
        body: B,
        retries: Int = 3
    ) async throws -> T {
        guard let url = URL(string: "\(APIConfig.baseURL)\(path)") else {
            throw APIError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(storage.getDeviceID(), forHTTPHeaderField: "X-Device-ID")
        request.httpBody = try JSONEncoder().encode(body)

        return try await executeRequest(request, retries: retries)
    }

    /// Performs a GET request with X-Device-ID header for subscription-based authentication
    func get<T: Decodable>(
        path: String,
        retries: Int = 3
    ) async throws -> T {
        guard let url = URL(string: "\(APIConfig.baseURL)\(path)") else {
            throw APIError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(storage.getDeviceID(), forHTTPHeaderField: "X-Device-ID")

        return try await executeRequest(request, retries: retries)
    }

    /// Executes a request with retry logic
    private func executeRequest<T: Decodable>(
        _ request: URLRequest,
        retries: Int
    ) async throws -> T {
        for attempt in 0..<retries {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)

                guard let httpResponse = response as? HTTPURLResponse else {
                    throw APIError.invalidResponse
                }

                // Handle specific status codes
                if httpResponse.statusCode == 402 {
                    throw APIError.notSubscribed
                }

                // Check if should retry based on status code
                if shouldRetry(statusCode: httpResponse.statusCode) && attempt < retries - 1 {
                    print("[APIClient] Server error \(httpResponse.statusCode), retrying... (attempt \(attempt + 1)/\(retries))")
                    try await Task.sleep(nanoseconds: calculateBackoff(attempt: attempt))
                    continue
                }

                guard (200...299).contains(httpResponse.statusCode) else {
                    throw APIError.serverError(httpResponse.statusCode)
                }

                return try JSONDecoder().decode(T.self, from: data)

            } catch let error as URLError {
                // Network errors - always retry
                if isNetworkError(error) && attempt < retries - 1 {
                    print("[APIClient] Network error, retrying... (attempt \(attempt + 1)/\(retries))")
                    try await Task.sleep(nanoseconds: calculateBackoff(attempt: attempt))
                    continue
                }
                throw APIError.networkError(error)
            } catch let apiError as APIError {
                // Don't retry API errors like notSubscribed
                throw apiError
            } catch {
                // Non-network errors - don't retry
                throw error
            }
        }

        throw APIError.maxRetriesExceeded
    }

    // MARK: - Legacy Request Methods (for backward compatibility)

    func request<T: Decodable>(
        _ request: URLRequest,
        retries: Int = 3,
        retryDelay: TimeInterval = 1.0
    ) async throws -> T {
        return try await executeRequest(request, retries: retries)
    }

    func dataTask(
        for request: URLRequest,
        retries: Int = 3
    ) async throws -> (Data, URLResponse) {
        for attempt in 0..<retries {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)

                guard let httpResponse = response as? HTTPURLResponse else {
                    throw APIError.invalidResponse
                }

                // Handle 402 specifically for subscription required
                if httpResponse.statusCode == 402 {
                    throw APIError.notSubscribed
                }

                // Check if should retry based on status code
                if shouldRetry(statusCode: httpResponse.statusCode) && attempt < retries - 1 {
                    print("[APIClient] Server error \(httpResponse.statusCode), retrying... (attempt \(attempt + 1)/\(retries))")
                    try await Task.sleep(nanoseconds: calculateBackoff(attempt: attempt))
                    continue
                }

                return (data, response)

            } catch let error as URLError {
                if isNetworkError(error) && attempt < retries - 1 {
                    print("[APIClient] Network error, retrying... (attempt \(attempt + 1)/\(retries))")
                    try await Task.sleep(nanoseconds: calculateBackoff(attempt: attempt))
                    continue
                }
                throw error
            } catch let apiError as APIError {
                throw apiError
            }
        }
        throw APIError.maxRetriesExceeded
    }

    private func shouldRetry(statusCode: Int) -> Bool {
        // Retry on server errors and rate limits
        // Don't retry on 402 (subscription required) or other 4xx errors
        return statusCode >= 500 || statusCode == 429
    }

    private func isNetworkError(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet:
            return true
        default:
            return false
        }
    }

    private func calculateBackoff(attempt: Int) -> UInt64 {
        // Exponential backoff: 1s, 2s, 4s
        return baseDelay * UInt64(pow(2.0, Double(attempt)))
    }
}
