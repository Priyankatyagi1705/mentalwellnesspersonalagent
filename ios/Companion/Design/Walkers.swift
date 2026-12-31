import SwiftUI

/// Keeps the walk's own state between frames.
final class WalkRig {
    let pet = CreatureRig()
    var last: Double?, phase = 0.0, gait = 0.0, turn = 0.0, close = 0.0, road = 0.0
    static let stride = 40.0, cadence = 0.92       // units a planted foot travels each way; cycles per second
    /// Ground speed that keeps a planted foot planted: it covers 2 strides in 60% of a cycle.
    static let pace = 2 * stride / 0.6 * cadence
    func step(_ t: Double, walking: Bool, arrived: Bool, still: Bool) {
        let go = walking && !arrived && !still
        guard let l = last else { last = t; gait = go ? 1 : 0; turn = arrived ? 1 : 0; close = turn; phase = go ? t * Self.cadence : 0.12; road = go ? t * Self.pace : 0; pet.step(to: t, target: target(t, arrived, still), walking: go, still: still, cadence: Self.cadence * 1.5); return }
        let dt = min(max(t - l, 0), 0.5); last = t
        let n = max(1, Int((dt * 120).rounded(.up))), h = dt / Double(n)
        for _ in 0..<n {
            gait += ((go ? 1 : 0) - gait) * (1 - exp(-h * (go ? 3 : 2.2)))
            if gait < 0.004 && !go { gait = 0 }
            let w = gait > 0 ? max(gait, 0.3) : 0
            phase += h * Self.cadence * w; road += h * Self.pace * gait * w
            // Stop first, then turn to the light.
            let want = arrived && gait < 0.12 ? 1.0 : arrived ? turn : 0
            turn += (want - turn) * (1 - exp(-h * 2.1)); close += (want - close) * (1 - exp(-h * 1.1))
        }
        pet.step(to: t, target: target(t, arrived, still), walking: go, still: still, cadence: Self.cadence * 1.5)
    }
    private func target(_ t: Double, _ arrived: Bool, _ still: Bool) -> CreaturePose {
        var p = Creature.target(.happy, level: 0, heading: 0.95, look: CGPoint(x: 0.4, y: -0.3), t: t, still: still)
        p.mouth = 0.25; p.joy = 0; p.smile = 0.9
        if arrived && (turn > 0.02 || gait < 0.12) {
            // Watches the sky, and now and then glances back up at her.
            let peek = still ? 0 : Mo.band(sin(t * 0.55 + 0.6), 0.55, 0.9)
            p.yaw = Mo.mix(2.72, 3.9, peek); p.ear = 0.5; p.lean = -3 * (1 - peek); p.lookX = 0; p.lookY = -0.3
        }
        return p
    }
}

/// Person walking beside the creature, for the walk screen. Fits any height, transparent background.
/// `progress` is the same 0...1 as SkyScene, so the evening light on them matches.
struct WalkersScene: View {
    var walking: Bool
    var arrived: Bool
    var progress: Double
    var pink: Double
    @State private var rig = WalkRig()
    @Environment(\.accessibilityReduceMotion) private var still
    init(walking: Bool, arrived: Bool, progress: Double = 0.45, pink: Double = 1) { self.walking = walking; self.arrived = arrived; self.progress = progress; self.pink = pink }

    var body: some View {
        Ticker { t in
            Canvas { ctx, size in
                rig.step(t, walking: walking, arrived: arrived, still: still)
                let u = min(size.height / 440, size.width / 330), night = Mo.band(progress, 0.7, 1), gold = Mo.band(progress, 0.02, 0.3)
                var g = ctx
                g.translateBy(x: size.width / 2, y: size.height - 30 * u); g.scaleBy(x: u, y: u)
                ground(g, half: size.width / 2 / u, night: night)
                let rim = Tone(0xFFE3B0).mix(Tone(0xFF9E86), Mo.band(progress, 0.4, 0.7)).mix(Tone(0x9A8AD8), night), shade = Tone(0x5A3A78).mix(Tone(0x1C1646), night)
                let px = Mo.mix(-62, -50, rig.close)
var sh = g; sh.translateBy(x: px, y: 0); sh.scaleBy(x: 1, y: 0.15)
                sh.fill(Path(ellipseIn: CGRect(x: -62, y: -62, width: 124, height: 124)), with: .radialGradient(Gradient(colors: [Color(hex: 0x1E0F33).opacity(0.55), Color(hex: 0x1E0F33).opacity(0)]), center: .zero, startRadius: 0, endRadius: 62))
                var a = g; a.translateBy(x: px, y: 0)
                let light = Mo.mix(0.1, 0.32, gold) + night * 0.25
                var e = a; e.translateBy(x: 1.9, y: -1.2)
                Walker.draw(e, rig: rig, t: still ? 0 : t, flat: rim.color(0.9 - night * 0.45), shade: nil)
                Walker.draw(a, rig: rig, t: still ? 0 : t, flat: nil, shade: shade.color(light))
                let l = CreatureLight(rim: rim, rimStrength: 1 - night * 0.4, shade: Tone(0xE0688A).mix(Tone(0x3A2A80), night), shadeStrength: 0.06 + gold * 0.17 + night * 0.24, shadow: 0.55)
                CreaturePainter.draw(g, at: CGPoint(x: Mo.mix(98, 64, rig.close), y: 5), scale: 0.98, size: 150 * u, rig: rig.pet, t: t, light: l, still: still)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(arrived ? "You and Companion, looking at the sky" : "You and Companion, walking")
    }

    /// Grass and pebbles that pass at exactly the speed of a planted foot.
    private func ground(_ g: GraphicsContext, half: Double, night: Double) {
        let tone = SkyPainter.land(progress), lit = tone.mix(SkyPainter.glow(progress), 0.3)
        var blades = Path(), stones = Path()
        let step = 26.0, first = ((rig.road - half) / step).rounded(.down)
        for k in 0...Int(half * 2 / step) + 1 {
            let id = first + Double(k), r = Mo.hash(id * 2.3), x = (id + r * 0.8) * step - rig.road, y = r < 0.5 ? 14 + r * 26 : -3 - r * 3
            if Mo.hash(id + 8) < 0.3 { stones.addEllipse(in: CGRect(x: x, y: y, width: 5 + r * 5, height: 2.6 + r * 2)); continue }
            for b in 0..<4 { let bx = x + Double(b) * 3.4, h = 7 + Mo.hash(id * 4 + Double(b)) * 11; blades.move(to: CGPoint(x: bx, y: y)); blades.addQuadCurve(to: CGPoint(x: bx + (Double(b) - 1.5) * 2.6, y: y - h), control: CGPoint(x: bx, y: y - h * 0.6)) }
        }
        g.stroke(blades, with: .color(lit.color(0.9)), style: .init(lineWidth: 2, lineCap: .round))
        g.fill(stones, with: .color(lit.color(0.7)))
    }
}

/// Riya: bun, burgundy coat. Feet at y = 0, up is negative, she faces +x and turns away as `turn` goes to 1.
enum Walker {
    private static func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
    /// `flat` draws one solid colour (used for the light catching her edge).
    static func draw(_ ctx: GraphicsContext, rig: WalkRig, t: Double, flat: Color?, shade: Color?) {
        let a = rig.gait, q = Mo.ease(rig.turn), ph = rig.phase, S = WalkRig.stride
        func paint(_ c: UInt32) -> GraphicsContext.Shading { .color(flat ?? Color(hex: c)) }
        let hair: UInt32 = 0x2C1B2C, coat: UInt32 = 0xA83F55, coatDark: UInt32 = 0x86304A, coatLit: UInt32 = 0xC4566A, skin: UInt32 = 0xCF8E69, pants: UInt32 = 0x33264A, boot: UInt32 = 0x3E2230
        let breathe = sin(t * 1.55) * 1.1
        let bob = a * 3.4 * cos(ph * 4 * .pi), hipY = -160 + bob, lean = a * 3.2 * (1 - q)

        // Legs: planted for 60% of the cycle, then a lifted swing. Knees come from the two bone lengths.
        func leg(_ p: Double, far: Bool) {
            let c = Mo.fract(p); var x: Double, lift: Double, pitch: Double
            if c < 0.6 { let u = c / 0.6; x = S * (1 - 2 * u); lift = Mo.band(u, 0.68, 1) * 15; pitch = -17 * (1 - Mo.band(u, 0, 0.16)) + Mo.band(u, 0.66, 1) * 42 }
            else { let v = (c - 0.6) / 0.4; x = -S + 2 * S * Mo.ease(v); lift = 15 * (1 - v) * (1 - v) + sin(v * .pi) * 17; pitch = Mo.mix(42, -17, Mo.ease(v * 1.15)) }
            let stand = (far ? 1.0 : -1.0) * Mo.mix(5, 13, q)
            x = x * a + stand * (1 - a * 0.8); lift *= a; pitch *= a
            let hx = (far ? 1.0 : -1.0) * Mo.mix(1, 12, q), ank = pt(x, -11 - lift), hip = pt(hx, hipY)
            let dx = ank.x - hip.x, dy = ank.y - hip.y, l1 = 79.0, l2 = 78.0, d = min(hypot(dx, dy), l1 + l2 - 0.3)
            let k = (l1 * l1 - l2 * l2 + d * d) / (2 * d), hgt = sqrt(max(l1 * l1 - k * k, 0)) * (1 - q)
            let ux = dx / d, uy = dy / d, knee = pt(hip.x + ux * k + uy * hgt, hip.y + uy * k - ux * hgt)
            var s = Path(); s.move(to: hip); s.addQuadCurve(to: ank, control: pt(knee.x * 1.5 - (hip.x + ank.x) * 0.25, knee.y * 1.5 - (hip.y + ank.y) * 0.25))
            ctx.stroke(s, with: paint(far ? 0x281D3C : pants), style: .init(lineWidth: 20, lineCap: .round, lineJoin: .round))
            var f = ctx; f.translateBy(x: ank.x, y: ank.y); f.rotate(by: .degrees(pitch * (1 - q)))
            var b = Path(); let toe = Mo.mix(23, 9.5, q), heel = Mo.mix(-10.5, -9.5, q)
            b.move(to: pt(-9.5, -24)); b.addLine(to: pt(9.5, -24)); b.addLine(to: pt(9.5, -4)); b.addQuadCurve(to: pt(toe, 5), control: pt(toe - 1, -4)); b.addQuadCurve(to: pt(toe - 2, 11), control: pt(toe + 2, 11))
            b.addLine(to: pt(heel + 2, 11)); b.addQuadCurve(to: pt(heel, 4), control: pt(heel - 1, 11)); b.closeSubpath()
            f.fill(b, with: paint(far ? 0x311A28 : boot)); f.stroke(b, with: paint(far ? 0x311A28 : boot), style: .init(lineWidth: 2.5, lineJoin: .round))
        }
        // Arms swing against the legs; from behind they hang either side.
        func arm(_ p: Double, far: Bool) {
            let sw = sin(p * 2 * .pi) * a, sh = pt((far ? 1.0 : -1.0) * Mo.mix(2, 33, q), -270 + bob + breathe * 0.6)
            let out = (far ? 1.0 : -1.0) * q * 6, a1 = (sw * 25 + 2) * (1 - q) + out, a2 = a1 + (14 + max(sw, 0) * 24) * (1 - q) - out * 1.3
            func go(_ from: CGPoint, _ deg: Double, _ l: Double) -> CGPoint { pt(from.x + sin(deg * .pi / 180) * l, from.y + cos(deg * .pi / 180) * l) }
            let el = go(sh, a1, 58), wr = go(el, a2, 48), hand = go(wr, a2, 9)
            ctx.fill(Path(ellipseIn: CGRect(x: hand.x - 7.5, y: hand.y - 8.5, width: 15, height: 17)), with: paint(far ? 0xB07556 : skin))
            var s = Path(); s.move(to: sh); s.addQuadCurve(to: wr, control: pt(el.x * 1.6 - (sh.x + wr.x) * 0.3, el.y * 1.6 - (sh.y + wr.y) * 0.3))
            ctx.stroke(s, with: paint(far && q < 0.5 ? 0x742741 : coatDark), style: .init(lineWidth: 23, lineCap: .round, lineJoin: .round))
        }

        leg(ph + 0.5, far: true)
        if q < 0.98 { arm(ph + 0.75 + 0.5, far: true) }
        leg(ph, far: false)

        var c = ctx; c.translateBy(x: 0, y: hipY + 160); c.rotate(by: .degrees(lean))
        // Coat: the hem follows the legs a beat late.
        let swing = a * sin((ph - 0.07) * 4 * .pi) * 5, hem = -98.0, wf = Mo.mix(37, 47, q) + a * 6 + swing, wb = Mo.mix(37, 47, q) + a * 8 - swing + (1 - q) * sin(t * 1.9) * 1.6
        let sf = Mo.mix(24, 41, q), sb = Mo.mix(27, 41, q), top = -290 + breathe * 0.5
        var body = Path()
        body.move(to: pt(-10, top)); body.addQuadCurve(to: pt(-sb, top + 24), control: pt(-sb + 3, top + 3))
        body.addCurve(to: pt(-wb, hem), control1: pt(-sb + 1, -220), control2: pt(-wb + 7, -160))
        body.addQuadCurve(to: pt(wf, hem), control: pt((wf - wb) / 2, hem + 9))
        body.addCurve(to: pt(sf, top + 24), control1: pt(wf - 8, -160), control2: pt(sf - 1, -220))
        body.addQuadCurve(to: pt(10, top), control: pt(sf - 3, top + 3)); body.closeSubpath()
        // Neck
        var neck = Path(); neck.move(to: pt(1, top + 10)); neck.addLine(to: pt(3 * (1 - q), -318))
        c.stroke(neck, with: paint(0xB97A58), style: .init(lineWidth: 17, lineCap: .round))
        if let flat { c.fill(body, with: .color(flat)) } else {
            c.fill(body, with: .linearGradient(Gradient(colors: [Color(hex: coatLit), Color(hex: coat), Color(hex: coatDark)]), startPoint: pt(sf + 6, top), endPoint: pt(-wb, hem - 10)))
            var seam = Path()
            let sx = Mo.mix(17, 0, q); seam.move(to: pt(sx, Mo.mix(top + 14, -170, q))); seam.addQuadCurve(to: pt(Mo.mix(wf - 14, 1.5, q), hem + 3), control: pt(sx + 1, -180))
            c.stroke(seam, with: .color(Color(hex: 0x6B2138).opacity(0.75)), style: .init(lineWidth: 2.2, lineCap: .round))
            var belt = Path(); belt.move(to: pt(-sb - 1, -200)); belt.addQuadCurve(to: pt(sf + 1, -200), control: pt(0, -196))
            c.stroke(belt, with: .color(Color(hex: 0x6B2138).opacity(0.55)), style: .init(lineWidth: 6))
        }
        // Collar
        var col = Path(); col.move(to: pt(-13, top + 3)); col.addQuadCurve(to: pt(14, top + 3), control: pt(0, top + 10))
        c.stroke(col, with: paint(coatDark), style: .init(lineWidth: 13, lineCap: .round))

        var u = c; u.rotate(by: .degrees(-lean * 0.7))    // the head stays level
        // Head: the face slides round the side as she turns away.
        let hy = -332 + breathe * 0.7, tilt = q * -3 + a * 1.2 * sin(ph * 4 * .pi + 0.6)
        u.translateBy(x: 3 * (1 - q), y: hy); u.rotate(by: .degrees(tilt))
        let fx = Mo.mix(7, 20, q), fw = Mo.mix(24, 7, q)
        if q < 0.97 {
            u.fill(Path(ellipseIn: CGRect(x: fx - fw, y: -27, width: fw * 2, height: 58)), with: paint(skin))
            var nose = Path(); nose.move(to: pt(fx + fw - 2, -6)); nose.addQuadCurve(to: pt(fx + fw - 2, 7), control: pt(fx + fw + 7, 5)); nose.closeSubpath(); u.fill(nose, with: paint(skin))
        }
        var cap = Path(); let cx = Mo.mix(-7, 0, q)
        cap.addEllipse(in: CGRect(x: cx - 29, y: -36, width: Mo.mix(50, 58, q), height: Mo.mix(60, 66, q)))
        if q < 0.9 { cap.move(to: pt(cx - 6, -35)); cap.addQuadCurve(to: pt(Mo.mix(29, 24, q), -12), control: pt(Mo.mix(27, 24, q), -39)); cap.addQuadCurve(to: pt(cx + 12, -6), control: pt(14, -20)); cap.closeSubpath() }
        u.fill(cap, with: paint(hair))
        let bx = Mo.mix(-27, 0, q), by = Mo.mix(-34, -43, q) + a * 1.4 * cos(ph * 4 * .pi - 1), bun = CGRect(x: bx - 17, y: by - 16, width: 34, height: 32)
        u.fill(Path(ellipseIn: bun), with: paint(hair))
        if flat == nil {
            var st = Path()
            st.addArc(center: pt(bx, by), radius: 10.5, startAngle: .degrees(200), endAngle: .degrees(330), clockwise: false)
            st.move(to: pt(cx - 21, -12)); st.addQuadCurve(to: pt(cx - 2, -31), control: pt(cx - 17, -27)); st.move(to: pt(cx - 16, 6)); st.addQuadCurve(to: pt(cx + 4, -25), control: pt(cx - 10, -19))
            u.stroke(st, with: .color(Color(hex: 0x6B4460).opacity(0.75)), style: .init(lineWidth: 1.7, lineCap: .round))
            let f = 1 - Mo.band(q, 0, 0.45)
            if f > 0 {
                u.fill(Path(ellipseIn: CGRect(x: 0, y: -5, width: 9, height: 12)), with: .color(Color(hex: 0xBE7C5A).opacity(f)))
                var eye = Path(); eye.move(to: pt(19, -3)); eye.addQuadCurve(to: pt(27, -4), control: pt(23, 0.5))
                eye.move(to: pt(18, -12)); eye.addQuadCurve(to: pt(27, -13), control: pt(23, -15))
                eye.move(to: pt(20, 15)); eye.addQuadCurve(to: pt(28, 12), control: pt(25, 17))
                u.stroke(eye, with: .color(Color(hex: 0x4A2430).opacity(f)), style: .init(lineWidth: 2.1, lineCap: .round))
                u.fill(Path(ellipseIn: CGRect(x: 14, y: 3, width: 11, height: 8)), with: .color(Color(hex: 0xF0705E).opacity(0.35 * f)))
            }
        }
        arm(ph + 0.75, far: false)
        if q >= 0.98 { arm(ph, far: true) }
        if let shade {      // evening settles on the side away from the sun
            var w = c; w.clip(to: body); w.fill(Path(CGRect(x: -80, y: -300, width: 160, height: 215)), with: .linearGradient(Gradient(colors: [shade, .clear]), startPoint: pt(-44, -150), endPoint: pt(34, -190)))
        }
    }
}
