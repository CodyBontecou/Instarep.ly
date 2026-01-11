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

    // Track active tasks for cancellation
    private var activeTasks: [UUID: URLSessionTask] = [:]
    private let taskLock = NSLock()

    private init() {}

    // MARK: - Task Management

    /// Cancel all active tasks (useful when view disappears)
    func cancelAllTasks() {
        taskLock.lock()
        defer { taskLock.unlock() }

        print("📡 ProfileService: Cancelling \(activeTasks.count) active tasks")
        activeTasks.values.forEach { $0.cancel() }
        activeTasks.removeAll()
    }

    /// Track a URLSession task
    private func trackTask(_ task: URLSessionTask) -> UUID {
        let id = UUID()
        taskLock.lock()
        activeTasks[id] = task
        taskLock.unlock()
        return id
    }

    /// Remove a completed or cancelled task
    private func removeTask(_ id: UUID) {
        taskLock.lock()
        activeTasks.removeValue(forKey: id)
        taskLock.unlock()
    }

    // MARK: - Profile Management

    /// Fetch all profiles for the current user
    func fetchProfiles() async throws -> [UserProfile] {
        // Get valid token (will auto-refresh if expired)
        let token = try await TokenManager.shared.getValidToken()

        let url = URL(string: "\(baseURL)/profiles")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        print("📡 ProfileService: Fetching profiles...")

        // Use withTaskCancellationHandler to explicitly cancel URLSession task
        return try await withTaskCancellationHandler {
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
        } onCancel: {
            // Task is cancelled - any in-flight URLSession request will be cancelled automatically
            print("📡 ProfileService: fetchProfiles cancelled")
        }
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

        // Get valid token (will auto-refresh if expired)
        let token = try await TokenManager.shared.getValidToken()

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

        return try await withTaskCancellationHandler {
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
        } onCancel: {
            print("📡 ProfileService: createProfile cancelled")
        }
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
        // Get valid token (will auto-refresh if expired)
        let token = try await TokenManager.shared.getValidToken()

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

        print("📡 ProfileService: Updating profile...")
        return try await withTaskCancellationHandler {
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
        } onCancel: {
            print("📡 ProfileService: updateProfile cancelled")
        }
    }

    /// Delete a profile
    func deleteProfile(profileId: String) async throws {
        // Get valid token (will auto-refresh if expired)
        let token = try await TokenManager.shared.getValidToken()

        let url = URL(string: "\(baseURL)/profiles")!
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = ["profileId": profileId]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        print("📡 ProfileService: Deleting profile...")
        try await withTaskCancellationHandler {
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
        } onCancel: {
            print("📡 ProfileService: deleteProfile cancelled")
        }
    }

    /// Ensures a "Default" profile always exists for the user
    /// Creates one with preset settings if missing
    func ensureDefaultProfileExists() async throws {
        print("📡 ProfileService: Checking if Default profile exists...")

        do {
            let profiles = try await fetchProfiles()

            // Check if a profile named "Default" exists
            let hasDefaultProfile = profiles.contains { $0.name == "Default" }

            if !hasDefaultProfile {
                print("📡 ProfileService: Default profile not found, creating...")
                // Create a default profile with specified settings:
                // - Name: "Default"
                // - Preset: "Friendly & Conversational"
                // - Language: "English"
                // - Max Length: 100
                // - Emojis: Off
                // - Is Default: true (only if no other profiles exist)
                let defaultProfile = try await createProfile(
                    name: "Default",
                    preset: .friendlyConversational,
                    maxLength: 100,
                    includeEmojis: false,
                    customPrompt: nil,
                    language: "en",
                    isDefault: profiles.isEmpty // Only set as default if no other profiles
                )

                // Update cache with the new profile
                let storage = AppGroupStorage.shared
                var updatedProfiles = profiles
                updatedProfiles.append(defaultProfile)
                storage.cacheProfiles(updatedProfiles)

                // Set as active if no active profile or if it's the only profile
                if storage.getActiveProfileId() == nil || profiles.isEmpty {
                    storage.saveActiveProfileId(defaultProfile.id)
                }

                print("✅ ProfileService: Default profile created successfully")
            } else {
                print("✅ ProfileService: Default profile already exists")
            }
        } catch {
            print("❌ ProfileService: Failed to ensure default profile: \(error.localizedDescription)")
            throw error
        }
    }

    /// Set a profile as default
    func setDefaultProfile(profileId: String) async throws -> UserProfile {
        // Get valid token (will auto-refresh if expired)
        let token = try await TokenManager.shared.getValidToken()

        let url = URL(string: "\(baseURL)/profiles/default")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = ["profileId": profileId]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        print("📡 ProfileService: Setting default profile...")
        return try await withTaskCancellationHandler {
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
        } onCancel: {
            print("📡 ProfileService: setDefaultProfile cancelled")
        }
    }
}
