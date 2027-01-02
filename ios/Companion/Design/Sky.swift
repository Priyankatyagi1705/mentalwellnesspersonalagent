import SwiftUI
import CoreGraphics

/// Soft cloud masks and film grain, computed once in memory from noise. No image files.
final class CloudBank: @unchecked Sendable {
    struct Layer { var body: Image; var under: Image }
    static let shared = CloudBank()
    private let lock = NSLock()
    private var made: [Layer]?, started = false, readyAt: Date?
    let grain: Image = CloudBank.makeGrain()

    /// Layers if ready. The first call starts the work off the main thread, unless `wait` asks for them now.
    func layers(wait: Bool) -> [Layer]? {
        lock.lock(); defer { lock.unlock() }
        if let made { return made }
        if wait { made = Self.make(); return made }
        if !started {
            started = true
            DispatchQueue.global(qos: .userInitiated).async { let m = Self.make(); self.lock.lock(); self.made = m; self.readyAt = Date(); self.lock.unlock() }
        }
        return nil
    }
    /// Fades the clouds in once they exist.
    var presence: Double { lock.lock(); defer { lock.unlock() }; return readyAt.map { Mo.ease(Date().timeIntervalSince($0) / 1.6) } ?? (made == nil ? 0 : 1) }

    private static let w = 512, h = 192
    private static func make() -> [Layer] {
        // (across, down, seed, cut, softness): high wisps, mid banks, low strata
        [(3, 7, 11, 0.50, 0.30), (4, 5, 37, 0.50, 0.22), (2, 11, 71, 0.47, 0.24)].map { layer(fx: $0.0, fy: $0.1, seed: $0.2, cut: Float($0.3), soft: Float($0.4)) }
    }
    private static func layer(fx: Int, fy: Int, seed: Int, cut: Float, soft: Float) -> Layer {
        let n = 256
        var lattice = [Float](repeating: 0, count: n * n)
        for i in 0..<(n * n) { lattice[i] = Float(Mo.hash(Double(i) * 0.731 + Double(seed) * 13.7)) }
        var dens = [Float](repeating: 0, count: w * h)
        lattice.withUnsafeBufferPointer { lat in
            dens.withUnsafeMutableBufferPointer { out in
                nonisolated(unsafe) let o = out, l = lat
                DispatchQueue.concurrentPerform(iterations: h) { y in
                    @inline(__always) func noise(_ x: Float, _ yy: Float, _ period: Int, _ off: Int) -> Float {
                        let xi = Int(x.rounded(.down)), yi = Int(yy.rounded(.down))
                        var fx = x - Float(xi), fy = yy - Float(yi)
                        fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
                        let x0 = ((xi % period) + period) % period, x1 = (x0 + 1) % period
                        let r0 = ((yi &+ off) & 255) * 256, r1 = ((yi &+ 1 &+ off) & 255) * 256
                        let a = l[r0 + x0], b = l[r0 + x1], c = l[r1 + x0], d = l[r1 + x1]
                        return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy
                    }
                    for x in 0..<w {
                        var u = Float(x) / Float(w) * Float(fx), v = Float(y) / Float(h) * Float(fy)
                        // Bend the field so edges curl instead of looking like static.
                        let wx = noise(u * 2, v * 2, fx * 2, 91) - 0.5, wy = noise(u * 2, v * 2, fx * 2, 173) - 0.5
                        u += wx * 0.42 + Float(fx) * 2; v += wy * 0.38 + 3
                        var s: Float = 0, amp: Float = 0.5, per = fx, off = 0
                        for _ in 0..<5 { s += noise(u, v, per, off) * amp; u *= 2; v *= 2; per *= 2; amp *= 0.5; off += 29 }
                        var d = (s / 0.97 - cut) / soft
                        d = min(max(d, 0), 1); d = d * d * (3 - 2 * d)
                        let e = Float(y) / Float(h - 1)                       // fade the top and bottom edges
                        o[y * w + x] = d * min(1, min(e, 1 - e) * 4.5)
                    }
                }
            }
        }
        func mask(_ f: (Int, Int) -> Float) -> Image {
            var px = [UInt8](repeating: 0, count: w * h * 4)
            for y in 0..<h { for x in 0..<w { let a = UInt8(min(max(f(x, y), 0), 1) * 255), i = (y * w + x) * 4; px[i] = a; px[i + 1] = a; px[i + 2] = a; px[i + 3] = a } }
            return image(px, w, h).renderingMode(.template)
        }
        return Layer(body: mask { dens[$1 * w + $0] },
                     // Lit where there is less cloud below: the underside faces the low sun.
                     under: mask { x, y in
                         let d = dens[y * w + x], b1 = dens[min(y + 5, h - 1) * w + x], b2 = dens[min(y + 13, h - 1) * w + x]
                         return min(1, max(0, (d - b1) * 2.6) + max(0, (d - b2) * 1.1)) * min(1, d * 2.2) + d * (1 - d) * 0.9
                     })
    }
    private static func image(_ px: [UInt8], _ w: Int, _ h: Int) -> Image {
        let p = CGDataProvider(data: Data(px) as CFData)!
        let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return Image(decorative: cg, scale: 1).interpolation(.high)
    }
    private static func makeGrain() -> Image {
        let n = 200; var px = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) {
            let r = Mo.hash(Double(i) * 0.917) + Mo.hash(Double(i) * 1.313 + 7) - 1, a = UInt8(min(abs(r), 1) * 20)
            let c: UInt8 = r > 0 ? a : 0
            px[i * 4] = c; px[i * 4 + 1] = c; px[i * 4 + 2] = c; px[i * 4 + 3] = a
        }
        return image(px, n, n)
    }
}

/// One sky for the whole app. `day` runs -1 dawn, -0.5 midday, 0 late afternoon, 0.55 peak pink, 1 night.
struct SkyPainter {
    var day: Double
    var pink: Double
    var horizon: Double          // fraction of the height where land begins
    var ground: Bool
    var sunX = 0.68
    var puffy = true             // the big round clouds
    var pan = 0.0                // points the land has travelled

    private static let dayKeys: [Double] = [-1, -0.5, 0, 0.3, 0.55, 0.73, 0.87, 1]
    private static func ramp(_ c: [UInt32]) -> Ramp { Ramp(Array(zip(dayKeys, c))) }
    // From the top of the sky down to the horizon.
    private static let bands: [(Double, Ramp)] = [
        (0.00, ramp([0xA9CDF4, 0x8CC6F7, 0x7FB9F0, 0x6F86CC, 0x4E4596, 0x2E2A6B, 0x1D1B4C, 0x17143C])),
        (0.24, ramp([0xC6DDF8, 0xADD8FA, 0xA6CDF0, 0x9C98D6, 0x8455AB, 0x51408A, 0x2B2660, 0x1F1B4A])),
        (0.46, ramp([0xE3E6F8, 0xCDE8FC, 0xD0DFEE, 0xD0A3CE, 0xCB5FA6, 0x8E4C95, 0x48366F, 0x2A2459])),
        (0.66, ramp([0xF9E4E6, 0xE4F3FD, 0xF3E3D6, 0xF5B0AE, 0xF97C97, 0xD1608D, 0x774878, 0x3A2F68])),
        (0.83, ramp([0xFFDFCB, 0xF6F8F6, 0xFFE2B8, 0xFFC38F, 0xFFA07F, 0xF58478, 0xB05F78, 0x4F3D74])),
        (1.00, ramp([0xFFE9BE, 0xFFF6E2, 0xFFE7AE, 0xFFDD94, 0xFFD08A, 0xFFB57F, 0xDE8576, 0x6A4D7C]))]
    private static let cloudTop = ramp([0xFFF4EE, 0xFFFFFF, 0xFFFBF2, 0xF3C6D2, 0xB667A8, 0x6A4590, 0x3B2F6C, 0x2F2860])
    private static let cloudLit = ramp([0xFFD5C4, 0xE6F2FC, 0xFFE9C6, 0xFFC79A, 0xFF9C8C, 0xF27C86, 0xA85D7E, 0x4A3E78])
    private static let landFar = ramp([0xC3CDF0, 0xB4D3F0, 0xB2C8E4, 0xB79ACF, 0x9A5AA2, 0x63418A, 0x3B2E68, 0x2A2353])
    private static let landMid = ramp([0xB2DCC8, 0xA6DFB6, 0xA9D3A2, 0xA583B4, 0x7A4590, 0x4C3478, 0x2D2458, 0x201A45])
    private static let landNear = ramp([0x8FD0A4, 0x82D08A, 0x86C07C, 0x84619A, 0x583473, 0x38275F, 0x221B49, 0x191439])
    private static let landFront = ramp([0x74BF8B, 0x66BE74, 0x6BA868, 0x5E4478, 0x3B2456, 0x271B49, 0x181338, 0x120E2C])
    private static let sunTone = ramp([0xFFE8A8, 0xFFF0B0, 0xFFEFB4, 0xFFF0BE, 0xFFEBB8, 0xFFC79A, 0xF09A80, 0xC07A80])

    static func land(_ d: Double) -> Tone { landFront.at(d) }
    static func glow(_ d: Double) -> Tone { cloudLit.at(d) }

    /// Plain evenings keep their light but lose the fire.
    private func tame(_ t: Tone) -> Tone {
        let k = Mo.band(day, 0.05, 0.4) * (1 - Mo.band(day, 0.85, 1)) * (1 - pink)
        guard k > 0.001 else { return t }
        return t.mix(Tone(v: SIMD3(t.v.x * 0.96 + 0.01, t.v.y * 0.3, t.v.z * 0.5 - 0.02)), k * 0.85)
    }
    private static func ridge(_ w: Double, _ base: Double, _ amp: Double, _ len: Double, _ phase: Double, _ h: Double) -> Path {
        var p = Path(); p.move(to: CGPoint(x: -4, y: h + 4))
        var x = -4.0
        while x <= w + 12 { let a = (x + phase) / len; p.addLine(to: CGPoint(x: x, y: base - amp * (sin(a) + 0.45 * sin(a * 2.33 + 1.3)))); x += 9 }
        p.addLine(to: CGPoint(x: w + 12, y: h + 4)); p.closeSubpath(); return p
    }
    private static func ridgeY(_ x: Double, _ base: Double, _ amp: Double, _ len: Double, _ phase: Double) -> Double { let a = (x + phase) / len; return base - amp * (sin(a) + 0.45 * sin(a * 2.33 + 1.3)) }
    /// Three round-headed trees, one unit tall, standing on 0.
    private static let trees: [Path] = (0..<3).map { k in
        var p = Path(); let s = Double(k)
        p.addRoundedRect(in: CGRect(x: -0.028, y: -0.42, width: 0.056, height: 0.46), cornerSize: CGSize(width: 0.02, height: 0.02))
        for i in 0..<5 {
            let a = Double(i) / 5 * 2 * .pi + s, r = 0.19 + Mo.hash(Double(i) + s * 9) * 0.05
            p.addEllipse(in: CGRect(x: cos(a) * 0.15 * (k == 1 ? 0.55 : 1.05) - r, y: -0.62 + sin(a) * (k == 1 ? 0.2 : 0.14) - r, width: r * 2, height: r * 2))
        }
        p.addEllipse(in: CGRect(x: -0.24, y: -0.84, width: 0.48, height: 0.46)); return p
    }
    /// Big friendly clouds: flat-ish base, round tops, one unit wide.
    private static let puffs: [Path] = (0..<3).map { k in
        var p = Path()
        p.addRoundedRect(in: CGRect(x: -0.5, y: -0.13, width: 1, height: 0.14), cornerSize: CGSize(width: 0.07, height: 0.07))
        let lobes: [[(Double, Double, Double)]] = [
            [(-0.31, -0.10, 0.10), (-0.13, -0.18, 0.155), (0.09, -0.15, 0.13), (0.28, -0.09, 0.095)],
            [(-0.26, -0.11, 0.115), (-0.02, -0.14, 0.12), (0.2, -0.17, 0.15), (0.37, -0.08, 0.075)],
            [(-0.34, -0.07, 0.07), (-0.16, -0.11, 0.10), (0.05, -0.17, 0.14), (0.27, -0.10, 0.10)]]
        for (x, y, r) in lobes[k] { p.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
        return p
    }

    func draw(_ ctx: GraphicsContext, _ size: CGSize, t: Double, wait: Bool) {
        let W = size.width, H = size.height, d = day
        guard W > 1, H > 1 else { return }
        var ctx = ctx; ctx.clip(to: Path(CGRect(origin: .zero, size: size)))
        let hy = H * (ground ? horizon : 0.97), S = min(max(min(W, H * 0.62) / 390, 0.25), 2.2)   // S = 1 on a phone
        let full = Path(CGRect(origin: .zero, size: size))
        func line(_ a: Double, _ b: Double) -> (CGPoint, CGPoint) { (CGPoint(x: 0, y: a), CGPoint(x: 0, y: b)) }

        // Sky: six colour bands, resampled so no seam shows.
        let cols = Self.bands.map { ($0.0, tame($0.1.at(d))) }
        var stops: [Gradient.Stop] = []
        for i in 0..<cols.count {
            stops.append(.init(color: cols[i].1.color(), location: cols[i].0))
            if i + 1 < cols.count { stops.append(.init(color: cols[i].1.mix(cols[i + 1].1, 0.5).color(), location: (cols[i].0 + cols[i + 1].0) / 2)) }
        }
        ctx.fill(full, with: .linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: 0, y: hy + H * 0.03)))

        let night = Mo.band(d, 0.72, 1), gold = Mo.band(d, -0.05, 0.3) * (1 - Mo.band(d, 0.7, 0.92))
        // Sun height: up in the morning, high at midday, touching the hills at the pinkest moment.
        let lift = d < 0 ? 0.34 + 0.24 * sin((d + 1) * .pi) + 0.1 * (d + 1) : 0.44 - 0.44 * Mo.clamp(d / 0.56) - 0.5 * max(0, d - 0.56)
        let sun = CGPoint(x: W * sunX, y: hy - hy * lift * (d < 0 ? 0.92 : 0.92)), sr = 33 * S * (1 + 0.25 * Mo.band(d, 0.1, 0.5)), st = Self.sunTone.at(d)

        // Stars, before the glow so it can swallow the low ones.
        if d > 0.66 {
            for i in 0..<86 {
                let s = Double(i), x = Mo.hash(s * 1.7) * W, yy = pow(Mo.hash(s * 2.9 + 4), 1.25), y = yy * hy * 0.92
                let born = 0.68 + Mo.hash(s + 31) * 0.24 + yy * 0.08, a = Mo.band(d, born, born + 0.09) * (1 - yy * 0.55)
                guard a > 0.01 else { continue }
                let tw = 0.72 + 0.28 * sin(t * (0.8 + Mo.hash(s) * 1.7) + s * 2), r = (0.55 + pow(Mo.hash(s * 5.1), 4) * 1.5) * max(S, 0.7)
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Color(hex: 0xFFF3DF).opacity(a * tw)))
                if r > 1.35 * max(S, 0.7) { ctx.fill(Path(ellipseIn: CGRect(x: x - r * 3.4, y: y - r * 3.4, width: r * 6.8, height: r * 6.8)), with: .radialGradient(Gradient(colors: [Color(hex: 0xFFE9C9).opacity(a * tw * 0.35), Color(hex: 0xFFE9C9).opacity(0)]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 3.4)) }
            }
        }
        // Glow: a wide warm bloom and a tight bright one.
        let ga = (0.5 + 0.45 * gold) * (1 - night * 0.86) * (0.55 + 0.45 * pink), gc = CGPoint(x: sun.x, y: min(sun.y, hy + 10 * S))
        let wide = Tone(d < 0 ? 0xFFF3CE : 0xFFB98A).mix(Tone(0xFF7F8E), Mo.band(d, 0.45, 0.75)), R = max(W * 0.95, hy * 0.62)
        ctx.fill(full, with: .radialGradient(Gradient(stops: [.init(color: wide.color(ga * 0.85), location: 0), .init(color: wide.color(ga * 0.42), location: 0.28), .init(color: wide.color(ga * 0.13), location: 0.62), .init(color: wide.color(0), location: 1)]), center: gc, startRadius: 0, endRadius: R))
        let sa = 1 - Mo.band(d, 0.62, 0.74)
        if sa > 0 {
            ctx.fill(full, with: .radialGradient(Gradient(stops: [.init(color: st.color(0.85 * sa), location: 0), .init(color: st.color(0.5 * sa), location: 0.3), .init(color: st.color(0.16 * sa), location: 0.6), .init(color: st.color(0), location: 1)]), center: sun, startRadius: sr * 0.9, endRadius: sr * 4.2))
            let disc = CGRect(x: sun.x - sr, y: sun.y - sr, width: sr * 2, height: sr * 2)
            ctx.fill(Path(ellipseIn: disc), with: .linearGradient(Gradient(colors: [Color(hex: d < 0.05 ? 0xFFF3B8 : 0xFFFBE8).opacity(sa), st.mix(Tone(0xFFC24E), d < 0 ? 0.75 : 0.35 + gold * 0.25).color(sa)]), startPoint: CGPoint(x: 0, y: disc.minY), endPoint: CGPoint(x: 0, y: disc.maxY)))
        }
        if night > 0.05 {     // a thin young moon follows the sun down
            let m = CGPoint(x: W * 0.74, y: hy * 0.27), r = 15 * max(S, 0.6), a = Mo.band(d, 0.76, 0.95)
            ctx.fill(Path(ellipseIn: CGRect(x: m.x - r * 5, y: m.y - r * 5, width: r * 10, height: r * 10)), with: .radialGradient(Gradient(colors: [Color(hex: 0xFFEBCB).opacity(a * 0.26), Color(hex: 0xFFEBCB).opacity(0)]), center: m, startRadius: 0, endRadius: r * 5))
            var c = Path(); c.addArc(center: m, radius: r, startAngle: .degrees(-62), endAngle: .degrees(118), clockwise: false)
            c.addQuadCurve(to: CGPoint(x: m.x + r * cos(-62 * .pi / 180), y: m.y + r * sin(-62 * .pi / 180)), control: CGPoint(x: m.x + r * 0.62, y: m.y + r * 0.36)); c.closeSubpath()
            ctx.fill(c, with: .color(Color(hex: 0xFFF3DC).opacity(a)))
        }

        // Painted cloud banks, lit from beneath by the low sun.
        let top = tame(Self.cloudTop.at(d)), lit = tame(Self.cloudLit.at(d)), hot = lit.mix(Tone(0xFFE0A6), 0.55 * gold)
        if let layers = CloudBank.shared.layers(wait: wait) {
            let here = wait ? 1 : CloudBank.shared.presence, soft = Mo.mix(0.55, 1, Mo.band(d, 0, 0.4)) * Mo.mix(1, 0.6, night)
            for (i, (y0, y1, speed, a)) in [(0.02, 0.52, 3.0, 0.62), (0.22, 0.82, 5.0, 0.8), (0.58, 1.0, 2.0, 0.72)].enumerated() {
                let r = CGRect(x: 0, y: hy * y0, width: max(W * 1.55, hy).rounded(), height: hy * (y1 - y0))
                let off = (Mo.wrap(-t * speed * S - pan * 0.04 * Double(i + 1) - Double(i) * r.width * 0.37, r.width) * 6).rounded() / 6   // whole pixels, so the join never shows
                var body = ctx.resolve(layers[i].body), under = ctx.resolve(layers[i].under)
                let g0 = CGPoint(x: 0, y: r.minY), g1 = CGPoint(x: 0, y: r.maxY)
                body.shading = .linearGradient(Gradient(colors: [top.color(a * soft * here * 0.85), top.mix(lit, 0.35).color(a * soft * here * 0.7)]), startPoint: g0, endPoint: g1)
                let la = a * here * Mo.mix(0.35, 1, gold) * (1 - night * 0.75)
                under.shading = .linearGradient(Gradient(colors: [lit.color(la * 0.85), hot.color(la)]), startPoint: g0, endPoint: g1)
                for k in 0..<2 {
                    let q = r.offsetBy(dx: off - Double(k) * r.width, dy: 0)
                    guard q.maxX > 0, q.minX < W else { continue }
                    ctx.draw(body, in: q); ctx.draw(under, in: q)
                }
            }
        }
        // Big round clouds drift in front of them.
        for (i, c) in [(0.16, 0.20, 0.44, 0), (0.86, 0.34, 0.5, 1), (0.36, 0.52, 0.34, 2), (1.28, 0.13, 0.36, 2), (1.5, 0.45, 0.42, 0)].enumerated() where puffy {
            let w = c.2 * 390 * S * (H < W ? 0.8 : 1), span = max(W * 1.9, w * 3), x = Mo.wrap(c.0 * W + t * (3.2 + Double(i % 3) * 1.4) * S - pan * 0.08 + w, span) - w, y = hy * c.1 + w * 0.1
            guard x - w < W else { continue }
            var g = ctx; g.translateBy(x: x, y: y + (sin(t * 0.21 + Double(i)) * 2) * S); g.scaleBy(x: w, y: w)
            let near = 1 - Mo.clamp(abs(x - sun.x) / (W * 0.9)), a = Mo.mix(0.94, 0.8, night)
            g.fill(Self.puffs[c.3], with: .linearGradient(Gradient(stops: [.init(color: top.mix(Tone(0xFFFFFF), Mo.band(-d, 0, 0.3) * 0.5).color(a), location: 0), .init(color: top.mix(lit, 0.55).color(a), location: 0.55), .init(color: lit.mix(hot, near).color(a), location: 1)]), startPoint: CGPoint(x: 0, y: -0.33), endPoint: CGPoint(x: 0, y: 0.02)))
        }
        // Birds heading home.
        let ba = Mo.band(d, -0.95, -0.85) * (1 - Mo.band(d, 0.68, 0.78))
        if ba > 0.01 {
            let trip = Mo.wrap(t * 13 + 60, 520) / 520, ox = W * (1.12 - trip * 1.35), oy = hy * (0.42 - trip * 0.14)
            var p = Path()
            for i in 0..<6 {
                let s = Double(i), side = i % 2 == 0 ? 1.0 : -1.0, row = Double((i + 1) / 2), x = ox + row * 15 * S + Mo.drift(t * 0.4, s) * 3, y = oy + row * side * 8 * S + Mo.drift(t * 0.5, s + 9) * 3
                let b = (5.4 + Mo.hash(s) * 1.6) * S, beat = sin(t * (6.4 + Mo.hash(s) * 1.4) + s * 1.9) * (sin(t * 0.7 + s) > -0.4 ? 1 : 0.15), up = -b * (0.32 + beat * 0.5)
                p.move(to: CGPoint(x: x - b, y: y + up)); p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - b * 0.35, y: y + up * 1.05))
                p.addQuadCurve(to: CGPoint(x: x + b, y: y + up), control: CGPoint(x: x + b * 0.35, y: y + up * 1.05))
            }
            ctx.stroke(p, with: .color(tame(Self.landFront.at(max(d, 0.35))).color(ba * 0.72)), style: .init(lineWidth: 1.5 * max(S, 0.6), lineCap: .round, lineJoin: .round))
        }

        if ground { land(ctx, W, H, hy, S, d, sun, gold, night, t) }

        // Grain hides banding.
        ctx.fill(full, with: .tiledImage(CloudBank.shared.grain, scale: 0.5))
    }

    private func land(_ ctx: GraphicsContext, _ W: Double, _ H: Double, _ hy: Double, _ S: Double, _ d: Double, _ sun: CGPoint, _ gold: Double, _ night: Double, _ t: Double) {
        let L = H - hy, haze = tame(Self.bands[5].1.at(d)), warm = haze.mix(Tone(0xFF9FA0), gold * 0.6)
        struct Hill { var y, amp, len, pan, phase: Double; var tone: Ramp; var haze: Double }
        let hills = [Hill(y: 0.00, amp: 0.10, len: 118, pan: 0.10, phase: 40, tone: Self.landFar, haze: 0.38), Hill(y: 0.19, amp: 0.085, len: 92, pan: 0.24, phase: 300, tone: Self.landMid, haze: 0.2),
                     Hill(y: 0.41, amp: 0.06, len: 130, pan: 0.48, phase: 520, tone: Self.landNear, haze: 0.08), Hill(y: 0.68, amp: 0.022, len: 210, pan: 0.9, phase: 90, tone: Self.landFront, haze: 0)]
        for (i, h) in hills.enumerated() {
            let base = hy + L * h.y, amp = L * h.amp, len = h.len * S, ph = h.phase * S + pan * h.pan
            let tone = tame(h.tone.at(d)), crest = tone.mix(haze, 0.3 * (0.4 + gold) * (1 - Double(i) * 0.16)).tuned(light: 0.03)
            let path = Self.ridge(W, base, amp, len, ph, H)
            // Trees stand behind their own ridge line so they feel planted.
            if i == 1 || i == 2 {
                let step = (i == 1 ? 66.0 : 104) * S, first = (ph / step).rounded(.down)
                for k in -1...Int(W / step) + 2 {
                    let id = first + Double(k), r = Mo.hash(id * 3.1 + Double(i) * 17)
                    if r < 0.24 { continue }
                    let x = (id + Mo.hash(id + 5) * 0.7) * step - ph, y = Self.ridgeY(x, base, amp, len, ph) + 3 * S
                    let hgt = (i == 1 ? 30.0 : 62) * S * (0.7 + r * 0.6)
                    var g = ctx; g.translateBy(x: x, y: y); g.rotate(by: .degrees(sin(t * 0.8 + id * 1.3) * 0.7)); g.scaleBy(x: hgt, y: hgt)
                    let shape = Self.trees[Int(r * 97) % 3], sideX = sun.x > x ? 1.0 : -1.0
                    if gold > 0.02 { var e = g; e.translateBy(x: 0.03 * sideX, y: -0.018); e.fill(shape, with: .color(tone.mix(Tone(0xFFB07A), 0.75).color(gold * 0.85))) }
                    let dark = tone.tuned(chroma: 1.05, light: -0.055)
                    g.fill(shape, with: .linearGradient(Gradient(colors: [dark.mix(crest, 0.4).color(), dark.color()]), startPoint: CGPoint(x: 0.2 * sideX, y: -0.95), endPoint: CGPoint(x: -0.1 * sideX, y: -0.25)))
                }
            }
            ctx.fill(path, with: .linearGradient(Gradient(stops: [.init(color: crest.color(), location: 0), .init(color: tone.color(), location: 0.5), .init(color: tone.mix(haze, h.haze).color(), location: 1)]), startPoint: CGPoint(x: 0, y: base - amp * 1.4), endPoint: CGPoint(x: 0, y: base + L * 0.26)))
            // Light pooling on the slopes under the sun.
            let la = (gold * 0.42 + Mo.band(-d, 0, 0.4) * 0.35) * [1, 0.72, 0.36, 0.2][i] * (0.4 + 0.6 * pink)
            if la > 0.01 {
                let c = CGPoint(x: sun.x, y: base - amp), r = W * 0.62
                ctx.fill(path, with: .radialGradient(Gradient(colors: [warm.color(la), warm.color(la * 0.3), warm.color(0)]), center: c, startRadius: 0, endRadius: r))
            }
        }
        // Meadow at our feet: blades, and flowers by day that close at dusk.
        let base = hy + L * 0.68, ph = 90 * S + pan * 0.9, tone = tame(Self.landFront.at(d))
        var blades = Path(), tips = Path()
        let step = 7.0 * S, first = (ph / step).rounded(.down)
        for k in -1...Int(W / step) + 2 {
            let id = first + Double(k), r = Mo.hash(id * 1.9), x = (id + r * 0.8) * step - ph
            let y = Self.ridgeY(x, base, L * 0.022, 210 * S, ph) + 2, h = (5 + Mo.hash(id + 2) * 9) * S, bend = (sin(t * 1.1 + x * 0.02) * 2.2 + (r - 0.5) * 6) * S
            blades.move(to: CGPoint(x: x, y: y)); blades.addQuadCurve(to: CGPoint(x: x + bend, y: y - h), control: CGPoint(x: x, y: y - h * 0.6))
            if r > 0.86 { tips.addEllipse(in: CGRect(x: x + bend - 2 * S, y: y - h - 2 * S, width: 4 * S, height: 4 * S)) }
        }
        ctx.stroke(blades, with: .color(tone.mix(haze, 0.12 + gold * 0.16).color()), style: .init(lineWidth: 1.6 * S, lineCap: .round))
        ctx.fill(tips, with: .color(Tone(0xFFFFFF).mix(tone, Mo.band(d, 0.2, 0.7) * 0.7).color(0.9)))
        // Wildflowers and grass scattered nearer to us, larger as they come closer.
        let wide = W + 80 * S, shut = Mo.band(d, 0.15, 0.75) * 0.72
        for i in 0..<30 {
            let s = Double(i) + 300, dep = 0.12 + Mo.hash(s) * 0.9, y = base + (H - base) * dep, k = S * (0.55 + dep * 0.75)
            let x = Mo.wrap(Mo.hash(s * 1.7) * wide - pan * (0.9 + dep * 0.35), wide) - 40 * S, sway = sin(t * 1.2 + s) * 1.4 * k
            guard y < H + 10 else { continue }
            if i % 2 == 0 {
                var tuft = Path(); for b in -1...1 { tuft.move(to: CGPoint(x: x + Double(b) * 3 * k, y: y)); tuft.addQuadCurve(to: CGPoint(x: x + Double(b) * 7 * k + sway, y: y - (b == 0 ? 13 : 9) * k), control: CGPoint(x: x + Double(b) * 3 * k, y: y - 6 * k)) }
                ctx.stroke(tuft, with: .color(tone.mix(haze, 0.1 + gold * 0.1).tuned(light: 0.02).color(0.9)), style: .init(lineWidth: 2 * k, lineCap: .round)); continue
            }
            let c = CGPoint(x: x + sway, y: y - 11 * k), petal = Tone([0xFFFFFF, 0xFFE07A, 0xE3D2FF, 0xFFFFFF][(i / 2) % 4]).mix(tone, shut)
            var stem = Path(); stem.move(to: CGPoint(x: x, y: y)); stem.addQuadCurve(to: c, control: CGPoint(x: x, y: y - 5 * k))
            ctx.stroke(stem, with: .color(tone.mix(haze, 0.12).tuned(light: -0.05).color()), style: .init(lineWidth: 1.5 * k, lineCap: .round))
            var pt = Path(); for a in 0..<5 { let q = Double(a) / 5 * 2 * .pi + s; pt.addEllipse(in: CGRect(x: c.x + cos(q) * 2.9 * k - 2.5 * k, y: c.y + sin(q) * 2.6 * k - 2.3 * k, width: 5 * k, height: 4.6 * k)) }
            ctx.fill(pt, with: .color(petal.color())); ctx.fill(Path(ellipseIn: CGRect(x: c.x - 1.9 * k, y: c.y - 1.8 * k, width: 3.8 * k, height: 3.6 * k)), with: .color(Tone(0xFFB93C).mix(tone, shut).color()))
        }
    }
}

private struct SkyCanvas: View, Animatable {
    var day: Double, pink: Double, ground: Bool, horizon: Double, moving: Bool
    @State private var road = Road()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.designClock) private var clock
    init(day: Double, pink: Double, ground: Bool, horizon: Double, moving: Bool) { self.day = day; self.pink = pink; self.ground = ground; self.horizon = horizon; self.moving = moving }
    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(day, pink) }
        set { day = newValue.first; pink = newValue.second }
    }
    var body: some View {
        Ticker { t in
            Canvas(opaque: true, rendersAsynchronously: false) { ctx, size in
                let calm = still ? 12 : t
                SkyPainter(day: day, pink: pink, horizon: horizon, ground: ground, pan: road.step(calm, moving: moving && !still)).draw(ctx, size, t: calm + 40, wait: clock != nil)
            }
        }
        .accessibilityHidden(true)
    }
    /// Distance travelled by the land, easing in and out with the walk.
    final class Road {
        var x = 0.0, v = 0.0, last: Double?
        func step(_ t: Double, moving: Bool) -> Double {
            let want = moving ? 26.0 : 0
            guard let l = last else { last = t; v = want; return x }
            let dt = min(max(t - l, 0), 0.5); last = t
            v += (want - v) * (1 - exp(-dt * 1.8)); x += v * dt; return x
        }
    }
}

/// Full-bleed living sky. `progress` 0 = late afternoon, 0.55 = peak pink, 1 = night with stars.
/// `walking` scrolls the land past, at the pace of WalkersScene. `horizon` is where the land begins (fraction of height).
struct SkyScene: View {
    var progress: Double
    var pink: Double = 1
    var showsGround = true
    var walking = false
    var horizon = 0.66
    var body: some View { SkyCanvas(day: Mo.clamp(progress), pink: Mo.clamp(pink), ground: showsGround, horizon: horizon, moving: walking) }
}

/// The same sky by day, for setup and home. `time` 0 = dawn, 0.5 = midday, 1 = late afternoon (where SkyScene begins).
/// In the dark colour scheme it becomes the night sky. `veil` lifts the sky toward the page colour so words sit on it easily.
struct DayBackground: View {
    var time: Double = 0.32
    var horizon = 0.8
    var veil = 0.3
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            ZStack {
                Ink.night
                LinearGradient(colors: [Ink.glow.opacity(0.62), Ink.glow.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5))
                RadialGradient(colors: [Ink.peach.opacity(scheme == .dark ? 0.16 : 0.4), Ink.peach.opacity(0)], center: UnitPoint(x: 0.9, y: 0), startRadius: 0, endRadius: g.size.width * 0.9)
            }
        }
        .ignoresSafeArea()
    }
}

/// Soft specks of light drifting up when something goes right. Raise `trigger` by one to play it; it takes no touches.
struct Celebration: View {
    var trigger: Int
    var count = 26
    @State private var began: Date?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme
    @Environment(\.designClock) private var clock
    init(trigger: Int, count: Int = 26) { self.trigger = trigger; self.count = count }
    private static let day: [UInt32] = [0xFFC93F, 0xFF8A66, 0x7CC4F5, 0x9AD67A, 0xC3A8F5], dark: [UInt32] = [0xFFE6A8, 0xFFC2A6, 0xFFF3DC, 0xD8C7F8]
    var body: some View {
        Group {
            if let clock { canvas(clock) } else if let began, !still {
                TimelineView(.animation) { c in canvas(c.date.timeIntervalSince(began)) }
            } else { Color.clear }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { if trigger > 0 { play() } }
        .onChange(of: trigger) { _, _ in play() }
    }
    private func play() {
        let d = Date(); began = d
        Task { try? await Task.sleep(for: .seconds(3.2)); if began == d { began = nil } }
    }
    private func canvas(_ t: Double) -> some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height * 0.55), R = min(size.width, size.height) * 0.62
            for i in 0..<count {
                let s = Double(i), born = Mo.hash(s) * 0.28, life = 1.7 + Mo.hash(s + 5) * 1.1, u = (t - born) / life
                guard u > 0, u < 1 else { continue }
                let a = -Double.pi / 2 + (Mo.hash(s * 3) - 0.5) * 4.6, out = 1 - pow(1 - u, 3), r = R * (0.45 + Mo.hash(s * 7) * 0.7) * out
                let x = c.x + cos(a) * r + sin(t * 1.8 + s) * 6 * u, y = c.y + sin(a) * r - 26 * u + 34 * u * u
                let rad = (2 + Mo.hash(s * 11) * 3.6) * (1 - 0.45 * u), al = Mo.band(u, 0, 0.1) * (1 - Mo.band(u, 0.5, 1)) * (0.75 + 0.25 * sin(t * 9 + s * 2))
                let pal = scheme == .dark ? Self.dark : Self.day, col = Color(hex: pal[i % pal.count])
                ctx.fill(Path(ellipseIn: CGRect(x: x - rad * 3, y: y - rad * 3, width: rad * 6, height: rad * 6)), with: .radialGradient(Gradient(colors: [col.opacity(al * 0.4), col.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: rad * 0.5, endRadius: rad * 3))
                ctx.fill(Path(ellipseIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)), with: .color(col.opacity(al)))
            }
        }
    }
}
