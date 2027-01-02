import SwiftUI
#if os(iOS)
import UIKit
#endif

// Shared building blocks. Creature, sky, walkers, charts and the talk control live in their own files next to this one.

enum Mood: Equatable { case calm, curious, happy, sleepy, listening, speaking, concerned, asleep }

extension Font {
    #if os(iOS)
    // Text styles, so every size follows Dynamic Type.
    static let hero = Font.system(.title, weight: .bold)
    static let title = Font.system(.title2, weight: .semibold)
    static let lead = Font.system(.headline, weight: .semibold)
    static let action = Font.system(.headline, weight: .semibold)
    static let copy = Font.system(.callout)
    static let small = Font.system(.subheadline)
    /// The person's own written words only.
    static let journal = Font.system(.title3, design: .serif)
    #else
    // Mac text styles are smaller; these match the phone's default sizes.
    static let hero = Font.system(size: 28, weight: .bold)
    static let title = Font.system(size: 22, weight: .semibold)
    static let lead = Font.system(size: 17, weight: .semibold)
    static let action = Font.system(size: 17, weight: .semibold)
    static let copy = Font.system(size: 16)
    static let small = Font.system(size: 15)
    static let journal = Font.system(size: 20, design: .serif)
    #endif
}

enum Haptic {
    #if os(iOS)
    @MainActor private static let light = UIImpactFeedbackGenerator(style: .light)
    @MainActor private static let cushion = UIImpactFeedbackGenerator(style: .soft)
    @MainActor private static let note = UINotificationFeedbackGenerator()
    static func tap() { Task { @MainActor in light.impactOccurred(); light.prepare() } }
    static func success() { Task { @MainActor in note.notificationOccurred(.success); note.prepare() } }
    static func soft() { Task { @MainActor in cushion.impactOccurred(intensity: 0.8); cushion.prepare() } }
    #else
    static func tap() {}
    static func success() {}
    static func soft() {}
    #endif
}

/// A flat key that dims a little when pressed. `lip` is only its edge.
struct KeyStyle: ButtonStyle {
    var fill: Color
    var lip: Color
    var shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    @Environment(\.isEnabled) private var enabled
    init(fill: Color, lip: Color, radius: CGFloat = 16) { self.fill = fill; self.lip = lip; shape = RoundedRectangle(cornerRadius: radius, style: .continuous) }
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(lip.opacity(0.55)))
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.4 : c.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.15), value: c.isPressed)
            .onChange(of: c.isPressed) { _, on in if on { Haptic.tap() } }
    }
}
/// Everything smaller just gives a little.
struct SquishStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.96 : 1).animation(.spring(response: 0.25, dampingFraction: 0.55), value: c.isPressed)
            .onChange(of: c.isPressed) { _, on in if on { Haptic.tap() } }
    }
}

/// A plain symbol in a soft circle, at the top of a screen that has one thing to say.
struct Mark: View {
    var icon: String
    var size: CGFloat = 72
    var body: some View {
        Image(systemName: icon).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(Ink.peachText)
            .frame(width: size, height: size).background(Ink.peach.opacity(0.12), in: .circle)
            .contentTransition(.symbolEffect(.replace)).accessibilityHidden(true)
    }
}
struct PrimaryButton: View {
    var title: String
    var busy: Bool
    var action: () -> Void
    init(title: String, busy: Bool = false, action: @escaping () -> Void) { self.title = title; self.busy = busy; self.action = action }
    var body: some View {
        Button { if !busy { action() } } label: {
            HStack(spacing: 10) {
                Text(title).font(.action).multilineTextAlignment(.center)
                if busy { WaitingDots(color: Ink.onPeach) .transition(.scale(scale: 0.5).combined(with: .opacity)) }
            }
            .foregroundStyle(Ink.onPeach)
            .padding(.horizontal, 22).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: busy)
        }
        .buttonStyle(KeyStyle(fill: Ink.peach, lip: .clear))
        .accessibilityLabel(title)
        .accessibilityValue(busy ? "Working" : "")
    }
}
struct QuietButton: View {
    var title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.action).multilineTextAlignment(.center).foregroundStyle(Ink.cream)
                .padding(.horizontal, 22).padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(KeyStyle(fill: Ink.card, lip: Ink.line))
    }
}
/// Three dots taking turns to hop.
struct WaitingDots: View {
    var color: Color = Ink.cream
    var size: CGFloat = 6
    var body: some View {
        Ticker(fps: 30) { t in
            HStack(spacing: size * 0.7) {
                ForEach(0..<3, id: \.self) { i in
                    let u = Mo.fract(t * 0.9 - Double(i) * 0.14)
                    Circle().fill(color).frame(width: size, height: size).offset(y: u < 0.4 ? -sin(u / 0.4 * .pi) * size * 0.9 : 0)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Speech bubble. mine = the person.
struct Bubble: View {
    var text: String
    var mine = false
    var body: some View {
        Text(text).font(.copy).foregroundStyle(Ink.cream).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 17).padding(.vertical, 12)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: mine ? 22 : 7, bottomLeadingRadius: 22, bottomTrailingRadius: mine ? 7 : 22, topTrailingRadius: 22, style: .continuous)
                    .fill(mine ? Ink.sky : Ink.card)
                    .shadow(color: Color(hex: 0x3A2160).opacity(0.08), radius: 10, y: 4)
            }
            .frame(maxWidth: 320, alignment: mine ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityLabel(mine ? "You: \(text)" : "Companion: \(text)")
    }
}
struct Chip: View {
    var title: String
    var selected = false
    var action: () -> Void
    init(title: String, selected: Bool = false, action: @escaping () -> Void) { self.title = title; self.selected = selected; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if selected { Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).transition(.scale(scale: 0.2).combined(with: .opacity)) }
                Text(title).font(.action)
            }
            .foregroundStyle(Ink.cream)
            .padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 48)
            .background(Capsule().fill(selected ? Ink.sun : Ink.card))
            .overlay(Capsule().strokeBorder(selected ? Ink.cream.opacity(0.85) : Ink.line, lineWidth: selected ? 2 : 1.5))
            .contentShape(Capsule())
        }
        .buttonStyle(SquishStyle())
        .animation(.spring(response: 0.32, dampingFraction: 0.6), value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A big colourful choice. Picking it fills the card from the icon outward, bounces the icon and draws the check.
/// Use one of the accent tints: Ink.sun, .sky, .leaf, .lilac, .blush.
/// Square on purpose: a round mark reads as "pick one", a box reads as "pick any".
struct CheckBox: View {
    var on: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Ink.soft.opacity(0.55), lineWidth: 2).opacity(on ? 0 : 1)
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Ink.cream).scaleEffect(on ? 1 : 0.2).opacity(on ? 1 : 0)
                .animation(.spring(response: 0.34, dampingFraction: 0.5), value: on)
            CheckShape().trim(from: 0, to: on ? 1 : 0).stroke(Ink.card, style: .init(lineWidth: 3, lineCap: .round, lineJoin: .round)).padding(8).opacity(on ? 1 : 0)
                .animation(.easeOut(duration: 0.24).delay(on && !still ? 0.12 : 0), value: on)
        }
        .frame(width: 28, height: 28).accessibilityHidden(true)
    }
}
struct OptionCard: View {
    var title: String
    var detail: String
    var icon: String
    var tint: Color
    var selected: Bool
    var action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    init(title: String, detail: String = "", icon: String, tint: Color = Ink.sun, selected: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.detail = detail; self.icon = icon; self.tint = tint; self.selected = selected; self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 21, weight: .semibold)).foregroundStyle(Ink.cream)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(selected ? Ink.card : tint))
                    .scaleEffect(selected && !still ? 1.06 : 1)
                    .rotationEffect(.degrees(selected && !still ? -7 : 0))
                    .animation(.spring(response: 0.36, dampingFraction: 0.38), value: selected)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.lead).foregroundStyle(Ink.cream)
                    if !detail.isEmpty { Text(detail).font(.small).foregroundStyle(selected ? Ink.cream : Ink.soft) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                CheckBox(on: selected)
            }
            .padding(.horizontal, 14).padding(.vertical, 13).frame(maxWidth: .infinity, minHeight: 74)
            .background {
                GeometryReader { g in
                    ZStack {
                        Rectangle().fill(Ink.card)
                        Circle().fill(tint).frame(width: g.size.width * 2.2, height: g.size.width * 2.2)
                            .scaleEffect(selected ? 1 : 0.001).position(x: 38, y: g.size.height / 2)
                            .animation(still ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.86), value: selected)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
        }
        .buttonStyle(CardPress(lip: Ink.line))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.isEmpty ? title : "\(title). \(detail)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
private struct CardPress: ButtonStyle {
    var lip: Color
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(lip.opacity(0.7)))
            .opacity(c.isPressed ? 0.8 : 1).animation(.easeOut(duration: 0.15), value: c.isPressed)
            .onChange(of: c.isPressed) { _, on in if on { Haptic.tap() } }
    }
}
struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.06)); p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY - r.height * 0.1)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12)); return p
    }
}

/// SF Symbol for a source name used in Step/Evidence/SourceKind, or a PlanItem / Help / Memory kind.
enum SourceIcon {
    static func name(_ source: String) -> String {
        switch source.lowercased() {
        case "messages", "message", "chat": "message.fill"
        case "sleep", "rest": "bed.double.fill"
        case "health": "heart.fill"
        case "journal": "book.closed.fill"
        case "notes", "note": "note.text"
        case "calendar": "calendar"
        case "music", "playlist", "playlists": "music.note"
        case "location", "place", "places": "mappin.and.ellipse"
        case "sky", "sunset": "sun.horizon.fill"
        case "people", "person": "person.2.fill"
        case "memory", "pattern": "sparkle.magnifyingglass"
        case "thinking": "ellipsis.bubble.fill"
        case "leave", "drive": "car.fill"
        case "walk": "figure.walk"
        case "meal", "food", "dinner": "fork.knife"
        case "call", "phone": "phone.fill"
        case "space", "alone": "moon.stars.fill"
        case "helps": "hand.thumbsup.fill"
        case "preference": "slider.horizontal.3"
        case "source": "tray.full.fill"
        case "own", "custom": "pencil"
        default: "circle.fill"
        }
    }
    /// The card colour that goes with a source.
    static func tint(_ source: String) -> Color {
        switch source.lowercased() {
        case "messages", "message", "chat", "calendar", "location", "place", "places", "leave", "drive": Ink.sky
        case "sleep", "rest", "space", "alone", "memory", "pattern", "thinking": Ink.lilac
        case "sky", "sunset", "notes", "note", "music", "playlist": Ink.sun
        case "walk", "meal", "food", "dinner", "helps": Ink.leaf
        default: Ink.blush
        }
    }
}

/// The sun coming up, just ahead of the day. The app icon is the same drawing.
struct Logo: View {
    var size: CGFloat
    var body: some View {
        Canvas { ctx, box in
            let u = box.width / 100, sun = Color(hex: 0xFFB95E), pale = Color(hex: 0xFFE3BC), mid = CGPoint(x: 50 * u, y: 60 * u)
            ctx.fill(Path(CGRect(origin: .zero, size: box)), with: .linearGradient(Gradient(colors: [Color(hex: 0x1B2A55), Color(hex: 0x3F4F92)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: box.height)))
            func half(_ r: CGFloat) -> Path { Path { $0.addArc(center: mid, radius: r * u, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false) } }
            ctx.fill(half(19), with: .color(sun))
            ctx.stroke(half(30), with: .color(pale), style: .init(lineWidth: 5 * u, lineCap: .round))
            for (y, w) in [(70.0, 65.0), (81.0, 34.0)] {
                ctx.stroke(Path { $0.move(to: CGPoint(x: (50 - w / 2) * u, y: y * u)); $0.addLine(to: CGPoint(x: (50 + w / 2) * u, y: y * u)) }, with: .color(pale), style: .init(lineWidth: 5 * u, lineCap: .round))
            }
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.235)).accessibilityHidden(true)
    }
}
