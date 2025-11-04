//
//  AppGroupStorage.swift
//  Instarep.ly
//
//  Shared storage between app and keyboard extension using App Groups
//

import Foundation

class AppGroupStorage {
    static let shared = AppGroupStorage()

    // IMPORTANT: Replace with your actual App Group identifier
    private let appGroupID = "group.com.yourcompany.instaReply"

    private var userDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    private init() {}

    // MARK: - API Key Management

    func saveAPIKey(_ apiKey: String) {
        userDefaults?.set(apiKey, forKey: "openai_api_key")
        userDefaults?.synchronize()
    }

    func getAPIKey() -> String? {
        return userDefaults?.string(forKey: "openai_api_key")
    }

    func deleteAPIKey() {
        userDefaults?.removeObject(forKey: "openai_api_key")
        userDefaults?.synchronize()
    }

    func hasAPIKey() -> Bool {
        return getAPIKey() != nil && !getAPIKey()!.isEmpty
    }

    // MARK: - Reply Settings Management

    func saveSettings(_ settings: ReplySettings) {
        if let encoded = try? JSONEncoder().encode(settings) {
            userDefaults?.set(encoded, forKey: "reply_settings")
            userDefaults?.synchronize()
        }
    }

    func getSettings() -> ReplySettings {
        guard let data = userDefaults?.data(forKey: "reply_settings"),
              let settings = try? JSONDecoder().decode(ReplySettings.self, from: data) else {
            return ReplySettings() // Return default settings
        }
        return settings
    }

    // MARK: - Usage Statistics (Optional)

    func incrementUsageCount() {
        let current = userDefaults?.integer(forKey: "usage_count") ?? 0
        userDefaults?.set(current + 1, forKey: "usage_count")
        userDefaults?.synchronize()
    }

    func getUsageCount() -> Int {
        return userDefaults?.integer(forKey: "usage_count") ?? 0
    }

    // MARK: - Last Generated Reply (for history/undo)

    func saveLastReply(_ reply: String, for originalComment: String) {
        let lastReply: [String: String] = [
            "original": originalComment,
            "reply": reply,
            "timestamp": ISO8601DateFormatter().string(from: Date())
        ]
        if let encoded = try? JSONEncoder().encode(lastReply) {
            userDefaults?.set(encoded, forKey: "last_reply")
            userDefaults?.synchronize()
        }
    }

    func getLastReply() -> (original: String, reply: String, timestamp: String)? {
        guard let data = userDefaults?.data(forKey: "last_reply"),
              let lastReply = try? JSONDecoder().decode([String: String].self, from: data),
              let original = lastReply["original"],
              let reply = lastReply["reply"],
              let timestamp = lastReply["timestamp"] else {
            return nil
        }
        return (original, reply, timestamp)
    }
}
