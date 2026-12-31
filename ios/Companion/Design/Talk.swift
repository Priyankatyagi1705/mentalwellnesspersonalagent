import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The last couple of seconds of sound, sampled once a frame.
final class LevelTrace {
    private(set) var bars = [Double](repeating: 0, count: 34)
    private var last = 0.0, smooth = 0.0
    var now: Double { smooth }
    func push(_ level: Double, at t: Double) {
        let k = level > smooth ? 0.55 : 0.16; smooth += (Mo.clamp(level) - smooth) * k
        guard t - last > 0.045 else { return }
        last = t; bars.removeFirst(); bars.append(smooth)
    }
}

/// Hold-to-talk control, shown at the bottom of most screens. Reads and drives store.talk.
/// Hold it and let go when done, or tap once to start and once to finish.
@MainActor struct TalkButton: View {
    @Environment(Store.self) var store
    var compact: Bool
    @State private var trace = LevelTrace()
    @State private var pressed = false
    @State private var latched = false              // started by a tap, so letting go does not stop it
    @State private var ending = false               // this press will finish a latched recording
    @State private var downAt = Date.distantPast
    @State private var starting: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.openURL) private var openURL
    init(compact: Bool = false) { self.compact = compact }

    private var listening: Bool { store.talk == .listening }
    private var hint: String {
        switch store.talk {
        case .idle: "Hold to talk"
        case .listening: latched ? "Tap when you're done" : "Let go when you're done"
        case .thinking: "Thinking about that"
        case .speaking: "Hold to jump in"
        case .denied: "Microphone is off"
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if store.talk == .denied && !compact { denied.transition(.move(edge: .bottom).combined(with: .opacity)) }
            control
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: store.talk)
        .onChange(of: store.talk) { _, s in if s != .listening { latched = false } }
    }

    @ViewBuilder private var control: some View {
        Group {
            if compact { knob(56) } else {
                HStack(spacing: 14) {
                    knob(52)
                    ZStack(alignment: .leading) {
                        if listening || store.talk == .speaking { wave.transition(.opacity) }
                        else {
                            HStack(spacing: 10) {
                                Text(hint).font(.action).foregroundStyle(Ink.cream).lineLimit(2).minimumScaleFactor(0.8)
                                if store.talk == .thinking { WaitingDots(color: Ink.peach, size: 7) }
                            }
                            .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                }
                .padding(.leading, 8).padding(.trailing, 20).padding(.vertical, 8)
                .background(Capsule().fill(Ink.card).shadow(color: Color(hex: 0x3A2160).opacity(0.14), radius: 14, y: 6))
                .overlay(Capsule().strokeBorder(listening ? Ink.peach : .clear, lineWidth: 2.5))
            }
        }
        .scaleEffect(pressed && !still ? 0.97 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.55), value: pressed)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !pressed { down() } }.onEnded { _ in up() })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(listening ? "Stop and send" : "Talk to Companion")
        .accessibilityValue(hint)
        .accessibilityHint(listening ? "Companion is listening" : "Double tap to start, double tap again when you're done")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
    }

    private func knob(_ s: CGFloat) -> some View {
        ZStack {
            if listening || store.talk == .speaking {
                Ticker { t in
                    let _ = trace.push(store.level, at: t)
                    let b = still ? 0 : sin(t * 2.2) * 0.02, l = trace.now
                    ZStack {
                        Circle().fill(Ink.peach.opacity(0.2)).scaleEffect(1.2 + b * 2 + l * 0.5)
                        Circle().fill(Ink.peach.opacity(0.32)).scaleEffect(1.08 + b + l * 0.26)
                    }
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            Circle().fill(store.talk == .denied ? Ink.raised : Ink.peach)
            if store.talk == .thinking && compact { WaitingDots(color: Ink.onPeach, size: 6) }
            else {
                Image(systemName: glyph).font(.system(size: s * 0.4, weight: .bold)).foregroundStyle(store.talk == .denied ? Ink.soft : Ink.onPeach)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .frame(width: s, height: s)
    }
    private var glyph: String {
        switch store.talk {
        case .idle, .thinking: "mic.fill"
        case .listening: latched ? "stop.fill" : "mic.fill"
        case .speaking: "speaker.wave.2.fill"
        case .denied: "mic.slash.fill"
        }
    }
    /// Newest sound on the right; older sound settles as it moves away.
    private var wave: some View {
        VStack(alignment: .leading, spacing: 1) {
            Ticker { t in Canvas { ctx, size in drawWave(ctx, size, t) } }
            .frame(height: 28)
            Text(hint).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Ink.soft).lineLimit(1)
        }
    }
    private func drawWave(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        let n = trace.bars.count, step: Double = size.width / Double(n), w: Double = min(step * 0.56, 4.5)
        for i in 0..<n {
            let k = Double(i), age: Double = k / Double(n - 1)
            let idle: Double = still ? 0.06 : 0.07 + 0.035 * sin(t * 3 - k * 0.45)
            let loud: Double = trace.bars[i] * (0.65 + 0.5 * Mo.hash(k * 3.3))
            let h: Double = max(w, size.height * min(1, idle + loud))
            let r = CGRect(x: (k + 0.5) * step - w / 2, y: (size.height - h) / 2, width: w, height: h)
            ctx.fill(Path(roundedRect: r, cornerRadius: w / 2), with: .color(Ink.peach.opacity(0.35 + 0.65 * age)))
        }
    }
    private var denied: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("I can't hear you yet").font(.lead).foregroundStyle(Ink.cream)
            Text("In Settings, open Companion and turn on Microphone. You can also type to me instead.").font(.copy).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            #if os(iOS)
            Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
                .font(.action).foregroundStyle(Ink.peachText).frame(minHeight: 48)
            #endif
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Ink.card).shadow(color: Color(hex: 0x3A2160).opacity(0.12), radius: 14, y: 6))
    }

    // MARK: Touch
    private func down() {
        pressed = true; downAt = Date()
        if listening { ending = true; Haptic.tap(); return }
        guard store.talk != .thinking else { return }
        begin()
    }
    private func up() {
        pressed = false
        if ending { ending = false; finish(); return }
        guard starting != nil else { return }
        if Date().timeIntervalSince(downAt) < 0.35 { latched = true; Haptic.tap() } else { finish() }
    }
    private func toggle() {
        if listening { finish() } else if store.talk != .thinking { latched = true; begin() }
    }
    private func begin() {
        Haptic.soft()
        starting = Task { await store.startTalking() }
    }
    private func finish() {
        Haptic.tap(); latched = false
        let s = starting; starting = nil
        // Let the microphone finish opening first, so a quick release still closes it.
        Task { await s?.value; if store.talk == .listening { await store.stopTalking() } }
    }
}
