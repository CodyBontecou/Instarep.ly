//
//  ProfileService.swift
//  Instarep.ly
//
//  Service for managing user profiles
//

import Foundation

class ProfileService {
    static let shared = ProfileService()

    private let storage = AppGroupStorage.shared
    private let baseURL = "https://instareply-backend.vercel.app/api"

    // URLSession with timeout configuration
    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30 // 30 seconds timeout
        config.timeoutIntervalForResource = 60 // 60 seconds total timeout
        return URLSession(configuration: config)
    }()

    private init() {}

    // MARK: - Profile Management

    /// Fetch all profiles for the current user
    func fetchProfiles() async throws -> [UserProfile] {
        guard let token = storage.getAuthToken() else {
            throw InstaReplyError.notAuthenticated
        }

        let url = URL(string: "\(baseURL)/profiles")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        print("📡 ProfileService: Fetching profiles...")
        let (data, response) = try await urlSession.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.serverError
        }

        if httpResponse.statusCode == 401 {
            throw InstaReplyError.notAuthenticated
        }

        guard httpResponse.statusCode == 200 else {
            throw InstaReplyError.serverError
        }

        let decoder = JSONDecoder()
        let profilesResponse = try decoder.decode(ProfilesResponse.self, from: data)
        return profilesResponse.profiles
    }

    /// Create a new profile
    func createProfile(
        name: String,
        preset: ReplyPreset,
        maxLength: Int = 100,
        includeEmojis: Bool = true,
        customPrompt: String? = nil,
        language: String? = "en",
        isDefault: Bool = false
    ) async throws -> UserProfile {
        print("📡 ProfileService: Creating profile '\(name)'...")

        guard let token = storage.getAuthToken() else {
            print("❌ ProfileService: Not authenticated")
            throw InstaReplyError.notAuthenticated
        }

        let url = URL(string: "\(baseURL)/profiles")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "name": name,
            "preset": preset.rawValue,
            "maxLength": maxLength,
            "includeEmojis": includeEmojis,
            "customPrompt": customPrompt as Any,
            "language": language ?? "en",
            "isDefault": isDefault
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        print("📡 ProfileService: Sending request to \(url)...")

        let (data, response) = try await urlSession.data(for: request)

        print("✅ ProfileService: Received response")

        guard let httpResponse = response as? HTTPURLResponse else {
            print("❌ ProfileService: Invalid response type")
            throw InstaReplyError.serverError
        }

        print("📊 ProfileService: HTTP Status: \(httpResponse.statusCode)")

        if httpResponse.statusCode == 401 {
            print("❌ ProfileService: Unauthorized (401)")
            throw InstaReplyError.notAuthenticated
        }

        if httpResponse.statusCode == 409 {
            print("⚠️ ProfileService: Conflict - profile name exists (409)")
            throw NSError(
                domain: "ProfileService",
                code: 409,
                userInfo: [NSLocalizedDescriptionKey: "A profile with this name already exists"]
            )
        }

        guard httpResponse.statusCode == 201 else {
            print("❌ ProfileService: Unexpected status code: \(httpResponse.statusCode)")
            if let errorString = String(data: data, encoding: .utf8) {
                print("❌ ProfileService: Error response: \(errorString)")
            }
            throw InstaReplyError.serverError
        }

        let decoder = JSONDecoder()
        let profileResponse = try decoder.decode(ProfileResponse.self, from: data)
        print("✅ ProfileService: Profile created successfully: \(profileResponse.profile.name)")
        return profileResponse.profile
    }

    /// Update an existing profile
    func updateProfile(
        profileId: String,
        name: String? = nil,
        preset: ReplyPreset? = nil,
        maxLength: Int? = nil,
        includeEmojis: Bool? = nil,
        customPrompt: String? = nil,
        language: String? = nil,
        isDefault: Bool? = nil
    ) async throws -> UserProfile {
        guard let token = storage.getAuthToken() else {
            throw InstaReplyError.notAuthenticated
        }

        let url = URL(string: "\(baseURL)/profiles")!
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: Any] = ["profileId": profileId]
        if let name = name { body["name"] = name }
        if let preset = preset { body["preset"] = preset.rawValue }
        if let maxLength = maxLength { body["maxLength"] = maxLength }
        if let includeEmojis = includeEmojis { body["includeEmojis"] = includeEmojis }
        if let customPrompt = customPrompt { body["customPrompt"] = customPrompt }
        if let language = language { body["language"] = language }
        if let isDefault = isDefault { body["isDefault"] = isDefault }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        print("📡 ProfileService: Fetching profiles...")
        let (data, response) = try await urlSession.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.serverError
        }

        if httpResponse.statusCode == 401 {
            throw InstaReplyError.notAuthenticated
        }

        if httpResponse.statusCode == 404 {
            throw NSError(
                domain: "ProfileService",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Profile not found"]
            )
        }

        if httpResponse.statusCode == 409 {
            throw NSError(
                domain: "ProfileService",
                code: 409,
                userInfo: [NSLocalizedDescriptionKey: "A profile with this name already exists"]
            )
        }

        guard httpResponse.statusCode == 200 else {
            throw InstaReplyError.serverError
        }

        let decoder = JSONDecoder()
        let profileResponse = try decoder.decode(ProfileResponse.self, from: data)
        return profileResponse.profile
    }

    /// Delete a profile
    func deleteProfile(profileId: String) async throws {
        guard let token = storage.getAuthToken() else {
            throw InstaReplyError.notAuthenticated
        }

        let url = URL(string: "\(baseURL)/profiles")!
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = ["profileId": profileId]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        print("📡 ProfileService: Fetching profiles...")
        let (data, response) = try await urlSession.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.serverError
        }

        if httpResponse.statusCode == 401 {
            throw InstaReplyError.notAuthenticated
        }

        if httpResponse.statusCode == 404 {
            throw NSError(
                domain: "ProfileService",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Profile not found"]
            )
        }

        if httpResponse.statusCode == 400 {
            // Try to decode error message
            if let errorResponse = try? JSONDecoder().decode(BackendErrorResponse.self, from: data) {
                throw NSError(
                    domain: "ProfileService",
                    code: 400,
                    userInfo: [NSLocalizedDescriptionKey: errorResponse.message ?? "Cannot delete profile"]
                )
            }
            throw NSError(
                domain: "ProfileService",
                code: 400,
                userInfo: [NSLocalizedDescriptionKey: "Cannot delete last profile"]
            )
        }

        guard httpResponse.statusCode == 200 else {
            throw InstaReplyError.serverError
        }
    }

    /// Set a profile as default
    func setDefaultProfile(profileId: String) async throws -> UserProfile {
        guard let token = storage.getAuthToken() else {
            throw InstaReplyError.notAuthenticated
        }

        let url = URL(string: "\(baseURL)/profiles/default")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = ["profileId": profileId]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        print("📡 ProfileService: Fetching profiles...")
        let (data, response) = try await urlSession.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InstaReplyError.serverError
        }

        if httpResponse.statusCode == 401 {
            throw InstaReplyError.notAuthenticated
        }

        if httpResponse.statusCode == 404 {
            throw NSError(
                domain: "ProfileService",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Profile not found"]
            )
        }

        guard httpResponse.statusCode == 200 else {
            throw InstaReplyError.serverError
        }

        let decoder = JSONDecoder()
        let profileResponse = try decoder.decode(ProfileResponse.self, from: data)
        return profileResponse.profile
    }
}
