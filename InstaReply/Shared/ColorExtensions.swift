//
//  ColorExtensions.swift
//  InstaReply
//
//  Color palette based on app logo design
//

import SwiftUI

extension Color {
    // Brand Colors from Logo (Greyscale Palette)
    static let brandDark = Color(hex: "0D1117")      // Primary dark grey
    static let brandMedium = Color(hex: "56585D")    // Medium grey
    static let brandLight = Color(hex: "9EA0A2")     // Light grey

    // Semantic Brand Colors
    static let brandPrimary = brandDark              // Main UI actions and accents
    static let brandSecondary = brandMedium          // Secondary UI elements
    static let brandTertiary = brandLight            // Tertiary UI elements

    // UI State Colors
    static let brandSuccess = brandMedium            // Success states
    static let brandWarning = brandLight             // Warning states
    static let brandError = Color(hex: "DC2626")     // Error states (subtle red)

    // Background Colors - Adaptive to match logo in both light and dark mode
    static let brandBackground = Color(light: Color(hex: "FFFFFF"), dark: Color(hex: "0D1117"))
    static let brandCardBackground = Color(.systemGray6)

    // Helper initializer for adaptive colors (light/dark mode)
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor(dynamicProvider: { traitCollection in
            traitCollection.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        }))
    }

    // Helper initializer for hex colors
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue:  Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
