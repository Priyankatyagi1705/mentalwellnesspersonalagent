import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension Color {
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    /// One name, two times of day. Follows the colour scheme.
    init(day: UInt32, night: UInt32) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? night : day)) })
        #else
        self.init(nsColor: NSColor(name: nil) { NSColor(Color(hex: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day)) })
        #endif
    }
}
/// Day and night palette: light scheme is daylight, dark scheme is a plum-indigo night, never black.
/// Peach means "Companion, or a moment that matters", nothing else.
enum Ink {
    /// Screen background.
    static let night = Color(day: 0xEEF5FC, night: 0x231B45)
    /// A step behind the background: wells, tracks.
    static let deep = Color(day: 0xDCE8F5, night: 0x191335)
    static let card = Color(day: 0xFFFFFF, night: 0x32285C)
    static let raised = Color(day: 0xF3EEF8, night: 0x40346F)
    static let line = Color(day: 0xDDD6E8, night: 0x54488A)
    /// Main text.
    static let cream = Color(day: 0x3A2140, night: 0xFDF3EA)
    static let soft = Color(day: 0x553F5E, night: 0xD9CCE4)
    static let faint = Color(day: 0x64516E, night: 0xB9AACC)
    /// Fills only. For words use `peachText`.
    static let peach = Color(day: 0xFF7A59, night: 0xFF9A7A)
    static let peachText = Color(day: 0xBE3B20, night: 0xFFB298)
    static let onPeach = Color(day: 0x3A1020, night: 0x3A1020)
    static let paper = Color(day: 0xFFF6E6, night: 0xF6E8D2)
    static let paperInk = Color(hex: 0x3B2A2C)
    // Option card tints. `cream` text stays readable on every one, day and night.
    static let sun = Color(day: 0xFFD76E, night: 0x7C5A2C)
    static let sky = Color(day: 0xA6D8F8, night: 0x2C5C90)
    static let leaf = Color(day: 0xB9E4A0, night: 0x356A4C)
    static let lilac = Color(day: 0xD8C7F8, night: 0x604B9C)
    static let blush = Color(day: 0xFFC4B1, night: 0x8E4542)
}
