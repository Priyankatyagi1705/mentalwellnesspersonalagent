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
/// Like late afternoon light: a warm cream page, honey for what to do, brown words. Night is a lamp left on, never black.
/// Honey means "something to do". Coral means "a harder evening" and is never used for anything else.
enum Ink {
    /// Screen background.
    static let night = Color(day: 0xFFF7E6, night: 0x1E1510)
    /// A step behind the background: wells, tracks.
    static let deep = Color(day: 0xF8E6C6, night: 0x150E0A)
    static let card = Color(day: 0xFFFEFA, night: 0x2D2119)
    static let raised = Color(day: 0xFFF1D6, night: 0x3D2D21)
    static let line = Color(day: 0xF1DFBF, night: 0x4D3A2B)
    /// Main text.
    static let cream = Color(day: 0x3A2415, night: 0xFFF4E4)
    static let soft = Color(day: 0x735640, night: 0xDCC6AE)
    static let faint = Color(day: 0x866A53, night: 0xB79F88)
    /// The one accent. Fills only; for words use `peachText`.
    static let peach = Color(day: 0xFFC552, night: 0xFFC96B)
    static let peachText = Color(day: 0x9A4A12, night: 0xFFD28A)
    static let onPeach = Color(day: 0x3A2415, night: 0x33200F)
    static let paper = Color(day: 0xFFF3DC, night: 0xFBEBD2)
    static let paperInk = Color(hex: 0x3A2415)
    /// Charts: a harder evening, and every other one.
    static let hard = Color(day: 0xDB6B44, night: 0xF08A63)
    static let hardText = Color(day: 0xA33E1C, night: 0xFFAE8C)
    static let usual = Color(day: 0xEFD29A, night: 0x8A6B47)
    /// The light at the top of every screen.
    static let glow = Color(day: 0xFFDB8C, night: 0x5A3417)
    // Quiet tints behind icons and chosen cards. `cream` text stays readable on every one, day and night.
    static let sun = Color(day: 0xFFE6A6, night: 0x66491F)
    static let sky = Color(day: 0xFBE3CC, night: 0x573C2B)
    static let leaf = Color(day: 0xFFE3A0, night: 0x63481F)
    static let lilac = Color(day: 0xF7E0D6, night: 0x56382E)
    static let blush = Color(day: 0xFBD9C6, night: 0x6B3A29)
}
