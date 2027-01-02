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
/// Calm and plain: a cool near-white page, white cards, one deep green. Dark mode is the same idea at night.
/// Green means "something to do". Amber means "a harder evening" and is never used for anything else.
enum Ink {
    /// Screen background.
    static let night = Color(day: 0xF3F6F5, night: 0x0E1716)
    /// A step behind the background: wells, tracks.
    static let deep = Color(day: 0xE6ECEA, night: 0x091110)
    static let card = Color(day: 0xFFFFFF, night: 0x182422)
    static let raised = Color(day: 0xEDF2F0, night: 0x22312E)
    static let line = Color(day: 0xDBE3E0, night: 0x30423E)
    /// Main text.
    static let cream = Color(day: 0x14211E, night: 0xEEF4F2)
    static let soft = Color(day: 0x53625D, night: 0xB3C2BD)
    static let faint = Color(day: 0x66756F, night: 0x93A49E)
    /// The one accent. Fills only; for words use `peachText`.
    static let peach = Color(day: 0x1E5E54, night: 0x7CC6B6)
    static let peachText = Color(day: 0x1E5E54, night: 0x8BD1C2)
    static let onPeach = Color(day: 0xFFFFFF, night: 0x0B211C)
    static let paper = Color(day: 0xF1F4F2, night: 0xE4EAE7)
    static let paperInk = Color(hex: 0x1F2E2A)
    /// Charts: a harder evening, and every other one.
    static let hard = Color(day: 0xC8702A, night: 0xE59A58)
    static let hardText = Color(day: 0x9A4F14, night: 0xF0B27C)
    static let usual = Color(day: 0xA9C1CC, night: 0x4D6E7D)
    // Quiet tints behind icons and chosen cards. `cream` text stays readable on every one, day and night.
    static let sun = Color(day: 0xF5E6C4, night: 0x574724)
    static let sky = Color(day: 0xD5E5EE, night: 0x27465A)
    static let leaf = Color(day: 0xD5E8DE, night: 0x26503F)
    static let lilac = Color(day: 0xE2E0F0, night: 0x3E3B62)
    static let blush = Color(day: 0xF3DACE, night: 0x683B2D)
}
