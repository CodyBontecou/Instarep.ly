import XCTest
@testable import InstaReply

/// App Group backed state shared between the app and the keyboard extension.
/// Uses the real (simulator) app-group suite; each test restores what it touches.
@MainActor
final class KeyboardSharedStateTests: XCTestCase {
    private let storage = AppGroupStorage.shared
    private let suite = UserDefaults(suiteName: "group.com.bontecou.InstaReply")

    override func setUp() {
        super.setUp()
        resetKeys()
    }

    override func tearDown() {
        resetKeys()
        super.tearDown()
    }

    private func resetKeys() {
        for key in ["reply_settings", "keyboard_has_full_access", "keyboard_last_access_check"] { suite?.removeObject(forKey: key) }
        storage.clearActiveProfileId()
    }

    func testDefaultSettingsWhenNothingSaved() {
        let settings = storage.getSettings()
        XCTAssertEqual(settings.preset, .friendlyConversational)
        XCTAssertEqual(settings.maxLength, 100)
        XCTAssertTrue(settings.includeEmojis)
    }

    func testSettingsRoundTrip() {
        storage.saveSettings(ReplySettings(preset: .warmSupportive, maxLength: 55, includeEmojis: false, customPrompt: "x"))
        let loaded = storage.getSettings()
        XCTAssertEqual(loaded.preset, .warmSupportive)
        XCTAssertEqual(loaded.maxLength, 55)
        XCTAssertFalse(loaded.includeEmojis)
        XCTAssertEqual(loaded.customPrompt, "x")
    }

    func testCorruptSettingsFallBackToDefaults() {
        suite?.set(Data("not json".utf8), forKey: "reply_settings")
        XCTAssertEqual(storage.getSettings().preset, .friendlyConversational)
    }

    func testLegacyToneStyleMigratesToPresetOnce() throws {
        let legacy = #"{"preset":"Friendly & Conversational","maxLength":100,"includeEmojis":true,"tone":"Professional","style":"Brief"}"#
        suite?.set(Data(legacy.utf8), forKey: "reply_settings")
        XCTAssertEqual(storage.getSettings().preset, .professionalBrief)
        let saved = try JSONDecoder().decode(ReplySettings.self, from: XCTUnwrap(suite?.data(forKey: "reply_settings")))
        XCTAssertNil(saved.tone)
        XCTAssertNil(saved.style)
    }

    func testActiveProfileIdSetAndClear() {
        storage.saveActiveProfileId("abc")
        XCTAssertEqual(storage.getActiveProfileId(), "abc")
        storage.clearActiveProfileId()
        XCTAssertEqual(storage.getActiveProfileId(), "NONE", "clearing stores the NONE sentinel LLMService checks for")
    }

    func testFullAccessStatusReachesPermissionsChecker() {
        KeyboardPermissionsChecker.shared.updateFullAccessStatus(hasAccess: true)
        XCTAssertTrue(KeyboardPermissionsChecker.shared.hasFullAccess())
        XCTAssertFalse(KeyboardPermissionsChecker.shared.shouldShowPermissionsPrompt())

        KeyboardPermissionsChecker.shared.updateFullAccessStatus(hasAccess: false)
        XCTAssertTrue(KeyboardPermissionsChecker.shared.shouldShowPermissionsPrompt())
    }

    func testStaleFullAccessCheckIsTreatedAsNoAccess() {
        suite?.set(true, forKey: "keyboard_has_full_access")
        suite?.set(Date().timeIntervalSince1970 - 8 * 86_400, forKey: "keyboard_last_access_check")
        XCTAssertFalse(storage.hasKeyboardFullAccess())
        XCTAssertTrue(KeyboardPermissionsChecker.shared.shouldShowPermissionsPrompt())
    }

    func testLastReplyIsStoredForKeyboard() {
        storage.saveLastReply("thanks!", for: "nice post")
        let last = storage.getLastReply()
        XCTAssertEqual(last?.reply, "thanks!")
        XCTAssertEqual(last?.original, "nice post")
    }

    func testFreemiumMirrorRoundTrip() {
        storage.saveFreemiumAccessMirror(freeGenerationsUsed: 3, hasUnlockedUnlimited: true)
        let mirror = storage.getFreemiumAccessMirror()
        XCTAssertEqual(mirror?.freeGenerationsUsed, 3)
        XCTAssertEqual(mirror?.hasUnlockedUnlimited, true)
    }
}
