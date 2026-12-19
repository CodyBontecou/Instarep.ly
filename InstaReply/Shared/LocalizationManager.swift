import Foundation
import SwiftUI
import Combine

/// Manages app localization and language preferences
class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()

    private let storage = AppGroupStorage.shared

    @Published var currentLanguage: AppLanguage {
        didSet {
            // Save to App Group storage so keyboard extension can access it
            storage.saveSelectedLanguage(currentLanguage.rawValue)
            // Update locale for the app
            Bundle.setLanguage(currentLanguage.lprojCodes)
            // Trigger view refresh by updating the refresh ID
            refreshID = UUID()
        }
    }

    /// Use this ID to force views to re-render when language changes
    @Published var refreshID = UUID()

    private init() {
        #if DEBUG
        // UI tests: start from "no explicit language choice" on every run.
        if CommandLine.arguments.contains("-resetSelectedLanguage") {
            storage.clearSelectedLanguage()
        }
        #endif
        // Try to get saved language preference from App Group storage
        if let savedLanguage = storage.getSelectedLanguage(),
           let language = AppLanguage(rawValue: savedLanguage) {
            self.currentLanguage = language
            // The user explicitly picked a language: override the bundle language
            Bundle.setLanguage(language.lprojCodes)
        } else {
            // No explicit choice: follow the system language (all catalog languages,
            // falling back to English) and don't force a bundle language or persist a default.
            let systemLanguageCode = Locale.current.language.languageCode?.identifier ?? "en"
            self.currentLanguage = AppLanguage.fromSystemCode(systemLanguageCode)
        }
    }

    /// Get localized string for the current language
    func localizedString(_ key: String, comment: String = "") -> String {
        return NSLocalizedString(key, comment: comment)
    }
}

/// Supported app languages
///
/// Note: Chinese (zh-Hans) localization was temporarily removed but has been restored.
/// The localization files were added in commit 30df7e3 to fix mixed Chinese/Russian text issues.
/// All localization files should remain in sync with the same set of keys.
enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "English"
    case spanish = "Español"
    case french = "Français"
    case german = "Deutsch"
    case italian = "Italiano"
    case portuguese = "Português"
    case japanese = "日本語"
    case korean = "한국어"
    case chinese = "中文"

    var id: String { rawValue }

    var code: String {
        switch self {
        case .english: return "en"
        case .spanish: return "es"
        case .french: return "fr"
        case .german: return "de"
        case .italian: return "it"
        case .portuguese: return "pt"
        case .japanese: return "ja"
        case .korean: return "ko"
        case .chinese: return "zh"
        }
    }

    /// Candidate .lproj names, in preference order. Chinese ships as zh-Hans/zh-Hant, not "zh".
    var lprojCodes: [String] {
        switch self {
        case .chinese: return ["zh-Hans", "zh-Hant", "zh"]
        default: return [code]
        }
    }

    var flag: String {
        switch self {
        case .english: return "🇺🇸"
        case .spanish: return "🇪🇸"
        case .french: return "🇫🇷"
        case .german: return "🇩🇪"
        case .italian: return "🇮🇹"
        case .portuguese: return "🇵🇹"
        case .japanese: return "🇯🇵"
        case .korean: return "🇰🇷"
        case .chinese: return "🇨🇳"
        }
    }

    /// English name of the language (for AI prompts)
    var englishName: String {
        switch self {
        case .english: return "English"
        case .spanish: return "Spanish"
        case .french: return "French"
        case .german: return "German"
        case .italian: return "Italian"
        case .portuguese: return "Portuguese"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .chinese: return "Chinese"
        }
    }

    static func fromSystemCode(_ code: String) -> AppLanguage {
        switch code {
        case "es": return .spanish
        case "fr": return .french
        case "de": return .german
        case "it": return .italian
        case "pt": return .portuguese
        case "ja": return .japanese
        case "ko": return .korean
        case "zh": return .chinese
        default: return .english
        }
    }
}

// Bundle extension to support runtime language switching
private var bundleKey: UInt8 = 0

extension Bundle {
    static func setLanguage(_ candidates: [String]) {
        defer {
            object_setClass(Bundle.main, AnyLanguageBundle.self)
        }
        let path = candidates.lazy.compactMap { Bundle.main.path(forResource: $0, ofType: "lproj") }.first
        objc_setAssociatedObject(Bundle.main, &bundleKey, path, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    var currentLanguage: String? {
        return objc_getAssociatedObject(self, &bundleKey) as? String
    }
}

class AnyLanguageBundle: Bundle, @unchecked Sendable {
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        guard let path = objc_getAssociatedObject(self, &bundleKey) as? String,
              let bundle = Bundle(path: path) else {
            return super.localizedString(forKey: key, value: value, table: tableName)
        }
        return bundle.localizedString(forKey: key, value: value, table: tableName)
    }
}

// SwiftUI String extension for easy localization
extension String {
    var localized: String {
        return NSLocalizedString(self, comment: "")
    }

    func localized(_ args: CVarArg...) -> String {
        return String(format: NSLocalizedString(self, comment: ""), arguments: args)
    }
}

// SwiftUI View that observes language changes and re-renders
struct LocalizedText: View {
    @EnvironmentObject private var localizationManager: LocalizationManager

    let key: String
    let arguments: [CVarArg]

    init(_ key: String, _ arguments: CVarArg...) {
        self.key = key
        self.arguments = arguments
    }

    var body: some View {
        // Force view to observe currentLanguage changes
        let _ = localizationManager.currentLanguage

        if arguments.isEmpty {
            Text(key.localized)
        } else {
            Text(key.localized(arguments))
        }
    }
}
