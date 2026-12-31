import SwiftUI

/// Small maths shared by everything that moves.
enum Mo {
    static func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(max(x, a), b) }
    static func mix(_ a: Double, _ b: Double, _ u: Double) -> Double { a + (b - a) * u }
    static func ease(_ x: Double) -> Double { let v = clamp(x); return v * v * (3 - 2 * v) }
    /// Smooth 0 to 1 while x crosses a...b.
    static func band(_ x: Double, _ a: Double, _ b: Double) -> Double { ease((x - a) / (b - a)) }
    static func fract(_ x: Double) -> Double { x - x.rounded(.down) }
    static func hash(_ n: Double) -> Double { fract(sin(n * 12.9898 + 4.1414) * 43758.5453) }
    /// Slow organic wander, about -1...1.
    static func drift(_ t: Double, _ seed: Double) -> Double {
        let x = t + seed * 17.3, i = x.rounded(.down), f = ease(x - i)
        return mix(hash(i + seed * 91), hash(i + 1 + seed * 91), f) * 2 - 1
    }
    static func wrap(_ x: Double, _ m: Double) -> Double { let r = x.truncatingRemainder(dividingBy: m); return r < 0 ? r + m : r }
    /// Rises past 1 and settles, for things that pop in.
    static func pop(_ x: Double) -> Double { let v = clamp(x); return v >= 1 ? 1 : 1 - exp(-6.5 * v) * cos(9 * v) * (1 - v) }
}

/// A colour held in OKLab, so blends stay clean instead of going grey in the middle.
struct Tone {
    var v: SIMD3<Double>
    init(v: SIMD3<Double>) { self.v = v }
    init(_ hex: UInt32) {
        func lin(_ s: UInt32) -> Double { let c = Double(hex >> s & 255) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = lin(16), g = lin(8), b = lin(0)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        v = SIMD3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                  0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }
    func mix(_ o: Tone, _ u: Double) -> Tone { Tone(v: v + (o.v - v) * Mo.clamp(u)) }
    /// k scales colourfulness, light shifts lightness.
    func tuned(chroma k: Double = 1, light: Double = 0) -> Tone { Tone(v: SIMD3(v.x + light, v.y * k, v.z * k)) }
    func color(_ alpha: Double = 1) -> Color {
        let l0 = v.x + 0.3963377774 * v.y + 0.2158037573 * v.z
        let m0 = v.x - 0.1055613458 * v.y - 0.0638541728 * v.z
        let s0 = v.x - 0.0894841775 * v.y - 1.2914855480 * v.z
        let l = l0 * l0 * l0, m = m0 * m0 * m0, s = s0 * s0 * s0
        func g(_ c: Double) -> Double { let x = Mo.clamp(c); return x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055 }
        let r1: Double = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g1: Double = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let b1: Double = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        return Color(.sRGB, red: g(r1), green: g(g1), blue: g(b1), opacity: Mo.clamp(alpha))
    }
}
/// Colour over time.
struct Ramp {
    var keys: [(Double, Tone)]
    init(_ k: [(Double, UInt32)]) { keys = k.map { ($0.0, Tone($0.1)) } }
    func at(_ x: Double) -> Tone {
        if x <= keys[0].0 { return keys[0].1 }
        for i in 1..<keys.count where x < keys[i].0 { return keys[i - 1].1.mix(keys[i].1, Mo.ease((x - keys[i - 1].0) / (keys[i].0 - keys[i - 1].0))) }
        return keys[keys.count - 1].1
    }
}

private struct DesignClockKey: EnvironmentKey { static let defaultValue: Double? = nil }
extension EnvironmentValues {
    /// Set to a number of seconds to freeze every scene at that time (stills, tests, video frames). Nil runs live.
    var designClock: Double? { get { self[DesignClockKey.self] } set { self[DesignClockKey.self] = newValue } }
}
enum DesignEpoch { static let start = Date() }

/// Runs `content` every frame with seconds, or once at the frozen design clock.
struct Ticker<Content: View>: View {
    @Environment(\.designClock) private var clock
    @Environment(\.accessibilityReduceMotion) private var still
    var fps: Double?
    var paused: Bool
    var content: (Double) -> Content
    init(fps: Double? = nil, paused: Bool = false, @ViewBuilder content: @escaping (Double) -> Content) { self.fps = fps; self.paused = paused; self.content = content }
    var body: some View {
        if let clock { content(clock) } else {
            TimelineView(.animation(minimumInterval: still ? 1.0 / 30 : fps.map { 1 / $0 }, paused: paused)) { c in
                content(c.date.timeIntervalSince(DesignEpoch.start))
            }
        }
    }
}
