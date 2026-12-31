import SwiftUI

/// Everything the creature's body can express, as sixteen springs plus a curl.
struct CreaturePose {
    var v = SIMD16<Double>(repeating: 0)
    var curl = 0.0                                                     // 1 = curled up asleep
    var ear: Double { get { v[0] } set { v[0] = newValue } }          // -1 drooped ... 1 pricked
    var flop: Double { get { v[1] } set { v[1] = newValue } }         // ear follow-through, degrees
    var lean: Double { get { v[2] } set { v[2] = newValue } }         // degrees
    var eye: Double { get { v[3] } set { v[3] = newValue } }          // how open
    var joy: Double { get { v[4] } set { v[4] = newValue } }          // eyes become happy arcs
    var smile: Double { get { v[5] } set { v[5] = newValue } }
    var mouth: Double { get { v[6] } set { v[6] = newValue } }        // open
    var brow: Double { get { v[7] } set { v[7] = newValue } }         // worry
    var squash: Double { get { v[8] } set { v[8] = newValue } }       // + tall, - flat
    var blush: Double { get { v[9] } set { v[9] = newValue } }
    var lookX: Double { get { v[10] } set { v[10] = newValue } }
    var lookY: Double { get { v[11] } set { v[11] = newValue } }
    var yaw: Double { get { v[12] } set { v[12] = newValue } }        // radians, 0 faces us, pi faces away
    var near: Double { get { v[13] } set { v[13] = newValue } }       // leans toward you
    var sway: Double { get { v[14] } set { v[14] = newValue } }       // weight shift, units
    var lid: Double { get { v[15] } set { v[15] = newValue } }        // blink

    static func of(_ mood: Mood) -> CreaturePose {
        var p = CreaturePose()
        p.eye = 1; p.smile = 0.6; p.blush = 0.5
        switch mood {
        case .calm: break
        case .curious: p.ear = 0.45; p.lean = 6; p.eye = 1.1; p.smile = 0.4; p.lookY = -0.35; p.lookX = 0.3
        case .happy: p.ear = 0.35; p.joy = 1; p.smile = 1; p.blush = 1; p.mouth = 0.42
        case .sleepy: p.ear = -0.5; p.eye = 0.5; p.smile = 0.6; p.lean = -3; p.lookY = 0.5; p.squash = -0.04; p.blush = 0.6
        case .listening: p.ear = 1; p.lean = -6; p.eye = 1.16; p.smile = 0.34; p.near = 1; p.blush = 0.55
        case .speaking: p.ear = 0.3; p.eye = 1.02; p.smile = 0.75; p.blush = 0.6
        case .concerned: p.ear = -0.75; p.eye = 0.96; p.smile = -0.35; p.brow = 1; p.lean = 4; p.near = 0.5; p.lookY = 0.15; p.blush = 0.3
        case .asleep: p.ear = -0.45; p.eye = 0; p.lid = 1; p.smile = 0.6; p.lookY = 1.3; p.blush = 0.85; p.curl = 1
        }
        return p
    }
}

/// How the scene around the creature lights it.
struct CreatureLight {
    var rim = Tone(0xFFC79E), rimStrength = 0.6
    var shade = Tone(0x6B3A6E), shadeStrength = 0.0
    var shadow = 0.3
    static let room = CreatureLight()
}

/// Holds the springs between frames. A plain class on purpose: changing it never redraws anything by itself.
final class CreatureRig {
    var p = CreaturePose(), vel = SIMD16<Double>(repeating: 0)
    var last: Double?
    var phase = 0.0, stride = 0.0
    var hop = 0.0                       // height off the ground, units
    private var hopV = 0.0, hopsLeft = 0, hopPower = 0.0, joyUntil = -1.0, pokes = 0, cheers = 0
    private var habitSlot = -1.0

    //                                 ear flop lean eye joy smile mouth brow squash blush lookX lookY yaw near sway lid
    private static let w = SIMD16<Double>(13, 15, 8, 14, 12, 11, 30, 9, 19, 5, 24, 24, 4.6, 7, 4, 46)
    private static let z = SIMD16<Double>(0.42, 0.3, 0.55, 0.9, 1, 1, 0.8, 1, 0.26, 1, 0.95, 0.95, 0.95, 0.8, 1, 1)
    private static let k = w * w
    private static let c = w * z * 2

    func poke() { pokes += 1 }
    /// A happy series of hops.
    func cheer() { cheers += 1 }
    private func jump(_ power: Double) { hopV = power; vel[8] += power * 0.012; vel[0] -= power * 0.05 }

    func step(to t: Double, target: CreaturePose, walking: Bool, still: Bool = false, cadence: Double = 1.7, playful: Bool = false) {
        let want = walking && !still ? 1.0 : 0.0
        guard let l = last else { p = target; stride = want; phase = t * cadence * want; last = t; return }
        if pokes > 0 {
            pokes = 0
            if target.curl < 0.5 { joyUntil = t + 1.3; if !still { vel[8] -= 5; vel[1] += 90; hopsLeft = 1; hopPower = 150 } } else if !still { vel[8] -= 1.4 }
        }
        if cheers > 0 { cheers = 0; joyUntil = t + 2.4; if !still { hopsLeft = 3; hopPower = 235; vel[8] -= 4 } }
        // Joy leaks out on its own: a double hop now and then.
        let slot = (t / 4.6).rounded(.down)
        if playful, !still, slot != habitSlot { if habitSlot >= 0, hopsLeft == 0, hop <= 0 { hopsLeft = 2; hopPower = 135; vel[8] -= 2.6 }; habitSlot = slot }
        let dt = min(max(t - l, 0), 0.6); last = t
        guard dt > 0 else { return }
        var goal = target
        if t < joyUntil { goal.joy = 1; goal.smile = 1; goal.blush = 1; goal.mouth = max(goal.mouth, 0.5) }
        let n = max(1, Int((dt * 120).rounded(.up))), h = dt / Double(n)
        for _ in 0..<n {
            stride += (want - stride) * (1 - exp(-h * 5))
            p.curl += (goal.curl - p.curl) * (1 - exp(-h * 3))
            phase += h * cadence * (stride > 0.02 ? max(stride, 0.35) : 0)
            if hop > 0 || hopV > 0 {
                hopV -= 900 * h; hop += hopV * h
                if hop <= 0 { hop = 0; vel[8] -= abs(hopV) * 0.017; hopV = 0 }
            } else if hopsLeft > 0, p.squash < -0.035 || vel[8] > -0.4 { hopsLeft -= 1; jump(hopPower); hopPower *= 0.86 }
            // Ears trail whatever the body just did.
            var g = goal.v
            g[1] = goal.flop - vel[2] * 0.5 + stride * 9 * sin(phase * 4 * .pi - 1.1) - vel[8] * 3 + hopV * 0.11
            vel += ((g - p.v) * Self.k - vel * (still ? Self.w * 2 : Self.c)) * h
            p.v += vel * h
        }
    }
}

/// Small habits that make it feel awake: blinks at uneven gaps, glances, ear flicks.
enum Habit {
    static func blink(_ t: Double) -> Double {
        let slot = 3.3, i = (t / slot).rounded(.down), into = t - i * slot
        let at = 0.4 + Mo.hash(i) * 2.2
        func one(_ s: Double) -> Double { into > s && into < s + 0.11 ? 1 : 0 }
        return max(one(at), Mo.hash(i + 40) > 0.76 ? one(at + 0.24) : 0)
    }
    static func glance(_ t: Double) -> CGPoint {
        let slot = 2.7, i = ((t + 0.6) / slot).rounded(.down)
        if Mo.hash(i + 7) < 0.42 { return .zero }
        return CGPoint(x: Mo.hash(i + 11) * 1.6 - 0.8, y: Mo.hash(i + 23) * 0.9 - 0.5)
    }
    static func flick(_ t: Double) -> Double {
        let slot = 5.9, i = (t / slot).rounded(.down), into = t - i * slot - 1 - Mo.hash(i + 3) * 3
        return into > 0 && into < 0.36 ? sin(into / 0.36 * .pi * 2) * 9 : 0
    }
}

/// Draws the creature in a 200 unit space: feet on y = 172, centre x = 100.
enum CreaturePainter {
    static let ground = 172.0
    private static let ink = Color(hex: 0x3A1F26)
    private static func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private struct Edge { var p: CGPoint; var n: CGPoint; var r: Double }
    private static let curves: [[CGPoint]] = [
        [pt(100, 56), pt(142, 56), pt(165, 81), pt(165, 113)], [pt(165, 113), pt(165, 146), pt(139, 161), pt(100, 161)],
        [pt(100, 161), pt(61, 161), pt(35, 146), pt(35, 113)], [pt(35, 113), pt(35, 81), pt(58, 56), pt(100, 56)]]
    private static let smooth: Path = {
        var p = Path(); p.move(to: pt(100, 56))
        for c in curves { p.addCurve(to: c[3], control1: c[1], control2: c[2]) }
        p.closeSubpath(); return p
    }()
    /// Points and normals around the body, once.
    private static let edge: [Edge] = {
        var out: [Edge] = []
        for (ci, b) in curves.enumerated() {
            for i in 0..<20 {
                let u = (Double(i) + 0.5) / 20, m = 1 - u
                let w0 = m * m * m, w1 = 3 * m * m * u, w2 = 3 * m * u * u, w3 = u * u * u
                let x: Double = w0 * b[0].x + w1 * b[1].x + w2 * b[2].x + w3 * b[3].x
                let y: Double = w0 * b[0].y + w1 * b[1].y + w2 * b[2].y + w3 * b[3].y
                let d0 = 3 * m * m, d1 = 6 * m * u, d2 = 3 * u * u
                let dx: Double = d0 * (b[1].x - b[0].x) + d1 * (b[2].x - b[1].x) + d2 * (b[3].x - b[2].x)
                let dy: Double = d0 * (b[1].y - b[0].y) + d1 * (b[2].y - b[1].y) + d2 * (b[3].y - b[2].y)
                let l = max(hypot(dx, dy), 0.001)
                out.append(Edge(p: pt(x, y), n: pt(dy / l, -dx / l), r: Mo.hash(Double(ci * 20 + i))))
            }
        }
        return out
    }()
    /// Short tufts just past the outline. Hair falls downward, so each one bends that way.
    private static let furry: Path = {
        var p = smooth
        for e in edge {
            let len = 1.0 + e.r * 1.5, tx = -e.n.y, ty = e.n.x
            let lay = (1.9 + e.r * 2) * (ty > 0 ? 1 : -1)
            let tip = pt(e.p.x + e.n.x * len + tx * lay, e.p.y + e.n.y * len + ty * lay)
            let half = 4.3
            p.move(to: pt(e.p.x - tx * half - e.n.x, e.p.y - ty * half - e.n.y))
            p.addQuadCurve(to: tip, control: pt(e.p.x + e.n.x * len * 0.9 - tx * lay * 0.2, e.p.y + e.n.y * len * 0.9 - ty * lay * 0.2))
            p.addQuadCurve(to: pt(e.p.x + tx * half - e.n.x, e.p.y + ty * half - e.n.y), control: pt(e.p.x + e.n.x * len * 0.9 + tx * lay * 0.4, e.p.y + e.n.y * len * 0.9 + ty * lay * 0.4))
            p.closeSubpath()
        }
        return p
    }()
    /// Faint strokes inside the coat, combed outward from the face and down.
    private static func coat(_ seed: Double, _ n: Int) -> Path {
        var p = Path()
        for i in 0..<n {
            let a = Mo.hash(Double(i) + seed) * 2 * .pi, r = sqrt(Mo.hash(Double(i) * 1.7 + seed + 9)) * 0.95
            let x = 100 + cos(a) * 62 * r, y = 109 + sin(a) * 50 * r
            if y > 88, y < 131, abs(x - 100) < 52 { continue }          // keep the face clean
            var dx: Double = (x - 100) / 60, dy: Double = (y - 104) / 60 + 0.45
            let l: Double = max(hypot(dx, dy), 0.01), len: Double = 5 + Mo.hash(Double(i) + seed * 3) * 5, k: Double = len / l
            dx *= k; dy *= k
            p.move(to: pt(x, y)); p.addQuadCurve(to: pt(x + dx, y + dy + 1.2), control: pt(x + dx * 0.55, y + dy * 0.45))
        }
        return p
    }
    private static let coatLight = coat(3, 260), coatDark = coat(51, 220)
    private static func disc(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> Path { Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)) }
    private static let shellStops: [Gradient.Stop] = [
        .init(color: Color(hex: 0xFFFBF4), location: 0), .init(color: Color(hex: 0xFFEEDD), location: 0.32), .init(color: Color(hex: 0xFFDCC2), location: 0.6),
        .init(color: Color(hex: 0xF5B898), location: 0.84), .init(color: Color(hex: 0xDD8C74), location: 1)]

    /// `size` is the on-screen size in points of the 150 unit body box; it decides how much detail is worth drawing.
    static func draw(_ base: GraphicsContext, at foot: CGPoint, scale u: Double, size: Double, rig: CreatureRig, t: Double, light: CreatureLight = .room, still: Bool = false) {
        let p = rig.p, walk = rig.stride, ph = rig.phase, curl = Mo.ease(p.curl)
        let rich = size >= 84 && size < 420, tiny = size < 46
        let breath = sin(t * 2 * .pi / (still ? 5.5 : Mo.mix(3.9, 5.2, curl))) * Mo.mix(0.017, 0.034, curl)
        let hop = walk * abs(sin(ph * 2 * .pi)) * 6 + rig.hop
        var g = base
        g.translateBy(x: foot.x, y: foot.y); g.scaleBy(x: u, y: u); g.translateBy(x: -100, y: -ground)
        func wash(_ c: GraphicsContext, _ path: Path, _ k: Double) { if light.shadeStrength > 0 { c.fill(path, with: .color(light.shade.color(light.shadeStrength * k))) } }

        // Contact shadow: tighter and darker when the body is low.
        let sa = light.shadow / (1 + hop * 0.035), sr = 64 * (1 - min(hop, 50) * 0.006) + curl * 8, sh = Color(hex: 0x3B1E4A)
var gs = g; gs.translateBy(x: 100, y: ground); gs.scaleBy(x: 1, y: 0.16)
        gs.fill(disc(0, 0, sr * 1.1, sr * 1.1), with: .radialGradient(Gradient(stops: [.init(color: sh.opacity(sa * 1.2), location: 0), .init(color: sh.opacity(sa * 0.8), location: 0.5), .init(color: sh.opacity(sa * 0.2), location: 0.82), .init(color: sh.opacity(0), location: 1)]), center: .zero, startRadius: 0, endRadius: sr * 1.1))

        // Feet. In stance they travel straight back (planted), then lift and swing through.
        let dir = sin(p.yaw)
        for (i, fx) in [68.0, 134, 90, 112].enumerated() {
            let q = Mo.fract(ph + ([0, 1, 1, 0][i]) * 0.5)
            var ox = 0.0, oy = 0.0, tip = 0.0
            if q < 0.58 { ox = 9 * (1 - 2 * q / 0.58) } else { let s = (q - 0.58) / 0.42; ox = -9 + 18 * Mo.ease(s); oy = -sin(s * .pi) * 11; tip = sin(s * .pi) * -14 }
            var f = g
            f.translateBy(x: fx + ox * walk * dir * 1.15 + p.sway * 0.12 + (100 - fx) * 0.1 * abs(dir), y: 162 + oy * walk - rig.hop * 0.94 - curl * 5)
            f.rotate(by: .degrees(tip * walk * dir + min(rig.hop, 20) * (fx < 100 ? 0.6 : -0.6)))
            let r = disc(0, -0.5, 13.5, 10.5)
            f.fill(r, with: .linearGradient(Gradient(colors: i < 2 ? [Color(hex: 0xE8AE90), Color(hex: 0xC47A66)] : [Color(hex: 0xFBD0B4), Color(hex: 0xD9917A)]), startPoint: pt(-2, -7), endPoint: pt(3, 11)))
            if rich, cos(p.yaw) > 0.1, curl < 0.5 {
                var toes = Path()
                for x in [-4.2, 3.6] { toes.move(to: pt(x + dir * 3, 3.5)); toes.addLine(to: pt(x + dir * 3.4, 8)) }
                f.stroke(toes, with: .color(Color(hex: 0x99503F).opacity(0.5)), style: .init(lineWidth: 1.5, lineCap: .round))
            }
            wash(f, r, 1.1)
        }

        // Body transform: breathing, squash, lean, all pivoting on the ground.
        let flat = curl * 0.2
        let sq = 1 + breath + p.squash + walk * 0.028 * cos(ph * 4 * .pi) + p.near * 0.015 - flat
        let wide = 1 / sqrt(max(1 + breath * 0.6 + p.squash, 0.4)) + p.near * 0.03 + curl * 0.07
        g.translateBy(x: 100 + p.sway, y: ground - 4 - hop + curl * 6)
        g.rotate(by: .degrees(p.lean + p.sway * 0.35 + walk * 2.6 * sin(ph * 2 * .pi)))
        g.scaleBy(x: wide, y: sq)
        g.translateBy(x: -100, y: -(ground - 4))
        let shell = GraphicsContext.Shading.radialGradient(Gradient(stops: shellStops), center: pt(82, 78), startRadius: 2, endRadius: 108)

        // Tail: seen from behind, and wrapped round the front when it sleeps.
        let tailCos = -cos(p.yaw), tailX = 100 - sin(p.yaw) * 60
        func tail() {
            let r = disc(tailX, 139.5, 12.5, 12)
            g.fill(r, with: .radialGradient(Gradient(colors: [Color(hex: 0xFFF9F0), Color(hex: 0xFAD5BA), Color(hex: 0xE39C82)]), center: pt(tailX - 3, 135), startRadius: 1, endRadius: 16))
            wash(g, r, 0.7)
        }
        if tailCos <= 0, abs(sin(p.yaw)) > 0.75 { tail() }
        if curl > 0.05, tailCos <= 0 {      // asleep, the round tail rests against its side
            var q = g; q.opacity = Mo.band(curl, 0.1, 0.6); let r = disc(Mo.mix(140, 160, curl), 148, 14, 13)
            q.fill(r, with: .radialGradient(Gradient(colors: [Color(hex: 0xFFF6EA), Color(hex: 0xFCD6BB), Color(hex: 0xE59F84)]), center: pt(157, 143), startRadius: 1, endRadius: 20)); wash(q, r, 0.8)
        }

        // Ears
        for s in [-1.0, 1.0] {
            let a = s * 0.65 + p.yaw * (tailCos > 0 ? 1 : 0.8), c = cos(a), up = p.ear, droop = max(-up, 0), side = sin(a) >= 0 ? 1.0 : -1.0
            var e = g
            e.translateBy(x: 100 + 60 * sin(a), y: 73 + droop * 5)
            e.rotate(by: .degrees(side * (10 - max(up, 0) * 7 + droop * 34) - p.flop * side * 0.5 - (s > 0 && !still ? Habit.flick(t) : 0)))
            let ew = 17.5 * Mo.mix(0.72, 1, abs(c)), eh = 21 + max(up, 0) * 4.5
            let box = CGRect(x: -ew, y: -15 - eh - max(up, 0) * 1.5, width: ew * 2, height: eh * 2), outer = Path(ellipseIn: box)
            e.fill(outer, with: .radialGradient(Gradient(stops: shellStops), center: pt(box.midX - 6, box.minY + 9), startRadius: 1, endRadius: 41))
            wash(e, outer, 0.75)
            let show = Mo.band(c, 0.02, 0.35)
            if show > 0 {
                let ir = box.insetBy(dx: ew * 0.45, dy: eh * 0.42).offsetBy(dx: sin(a) * 3 - p.yaw, dy: 3)
                e.fill(Path(ellipseIn: ir), with: .linearGradient(Gradient(colors: [Color(hex: 0xEE8672).opacity(show), Color(hex: 0xFFB9A2).opacity(show)]), startPoint: pt(0, ir.minY), endPoint: pt(0, ir.maxY)))
            }
            if light.rimStrength > 0, !tiny {
                var r = e; r.clip(to: outer)
                r.stroke(outer, with: .linearGradient(Gradient(colors: [light.rim.color(light.rimStrength), light.rim.color(0)]), startPoint: pt(box.maxX, box.minY), endPoint: pt(box.midX - 2, box.maxY)), lineWidth: 3.4)
            }
        }

        let body = rich ? furry : smooth
        g.fill(body, with: shell)
        var b = g; b.clip(to: body)
        // Warm underside, then light bouncing up off the ground.
        b.fill(Path(CGRect(x: 30, y: 122, width: 140, height: 46)), with: .linearGradient(Gradient(colors: [Color(hex: 0xC0604C).opacity(0), Color(hex: 0xC0604C).opacity(0.3)]), startPoint: pt(100, 128), endPoint: pt(100, 163)))
        b.fill(disc(95, 146, 40, 22), with: .radialGradient(Gradient(colors: [Color(hex: 0xFFF6EA).opacity(0.7), Color(hex: 0xFFF6EA).opacity(0)]), center: pt(95, 146), startRadius: 0, endRadius: 34))
        b.fill(disc(82, 74, 38, 26), with: .radialGradient(Gradient(colors: [.white.opacity(0.55), .white.opacity(0)]), center: pt(82, 72), startRadius: 0, endRadius: 34))
        if rich {
            b.stroke(coatLight, with: .color(.white.opacity(0.4)), style: .init(lineWidth: 0.9, lineCap: .round))
            b.stroke(coatDark, with: .color(Color(hex: 0xD07F62).opacity(0.15)), style: .init(lineWidth: 0.85, lineCap: .round))
        }

        // Face, wrapped on the curve of the body so it can turn.
        let turn = p.yaw + p.lookX * 0.09, fy = p.lookY * 3.2 + p.near * 1.5 + curl * 6, big = tiny ? 1.24 : 1.0
        for s in [-1.0, 1.0] {
            let a = s * 0.74 + turn, c = cos(a), vis = Mo.band(c, 0.02, 0.4)
            guard vis > 0 else { continue }
            var k = b; k.translateBy(x: 100 + 58 * sin(a), y: 121.5 + fy * 0.7); k.scaleBy(x: max(c + 0.2, 0.3), y: 0.68)
            let bl = Color(hex: 0xFF6F61), lo = Mo.clamp(p.blush)
            k.fill(disc(0, 0, 16, 16), with: .radialGradient(Gradient(stops: [.init(color: bl.opacity((0.3 + lo * 0.4) * vis), location: 0), .init(color: bl.opacity((0.2 + lo * 0.25) * vis), location: 0.45), .init(color: bl.opacity(0), location: 1)]), center: .zero, startRadius: 0, endRadius: 16))
        }
        let j = Mo.clamp(p.joy), open = p.eye * (1 - Mo.clamp(p.lid) * (1 - j))
        for s in [-1.0, 1.0] {
            let a = s * 0.35 + turn, c = cos(a), vis = Mo.band(c, 0.05, 0.3)
            guard vis > 0 else { continue }
            var e = b
            e.translateBy(x: 100 + 58 * sin(a) + p.lookX * 2.4, y: 105.5 + fy + p.lookY * 1.2)
            e.scaleBy(x: big * (0.35 + 0.65 * c), y: big); e.opacity = vis
            let droopy = Mo.band(1 - p.eye, 0.15, 0.5) * (1 - j) * (1 - curl)
            e.rotate(by: .degrees(s * 4 * droopy))
            let w = 7.7 + j * 1.6 + curl
            // One closed shape for every eye: top lid height and bottom lid height. Happy pushes the bottom lid up past the middle.
            let top = Mo.mix(Mo.mix(-3.4, 9.6, open), 8.2, j), bot = Mo.mix(Mo.mix(6.4, 9.4, open), -4.6, j)
            var sp = Path()
            sp.move(to: pt(-w, 0))
            sp.addCurve(to: pt(w, 0), control1: pt(-w, -top * 4 / 3), control2: pt(w, -top * 4 / 3))
            sp.addCurve(to: pt(-w, 0), control1: pt(w, bot * 4 / 3), control2: pt(-w, bot * 4 / 3))
            sp.closeSubpath()
            e.fill(sp, with: .color(ink)); e.stroke(sp, with: .color(ink), style: .init(lineWidth: 1.9, lineJoin: .round))
            let shine = Mo.band(open, 0.25, 0.6) * (1 - j)
            if shine > 0.01 {
                var i = e; i.clip(to: sp); i.opacity = vis * shine
                if !tiny { i.fill(disc(0, 6.5, 7, 5), with: .radialGradient(Gradient(colors: [Color(hex: 0xC06A4C).opacity(0.85), Color(hex: 0xC06A4C).opacity(0)]), center: pt(0, 7.5), startRadius: 0, endRadius: 8)) }
                i.fill(disc(2.8 - p.lookX * 0.8, max(-4.2, 4.2 - top), 2.9, 3), with: .color(.white))
                if !tiny { i.fill(disc(-3.3, 3, 1.3, 1.3), with: .color(.white.opacity(0.8))) }
            }
            if p.brow > 0.02 {
                var br = Path(); br.move(to: pt(7 * s, -14.5)); br.addQuadCurve(to: pt(-6.5 * s, -19), control: pt(0.5 * s, -18.5))
                e.stroke(br, with: .color(Color(hex: 0x8A4C3C).opacity(p.brow * 0.85)), style: .init(lineWidth: 2.7, lineCap: .round))
            }
        }
        let mc = cos(turn), mv = Mo.band(mc, 0.05, 0.3)
        if mv > 0 {
            var m = b
            m.translateBy(x: 100 + 60 * sin(turn) + p.lookX * 1.5, y: 119.5 + fy); m.scaleBy(x: big * (0.35 + 0.65 * mc), y: big); m.opacity = mv
            let mo = Mo.clamp(p.mouth), mw = 7.8 + p.smile * 2 - mo * 1.2, dip = (p.smile * 6.4 + 0.6) * (1 - mo * 0.7), low = dip + mo * 13
            var mp = Path(); mp.move(to: pt(-mw, 0)); mp.addQuadCurve(to: pt(mw, 0), control: pt(0, dip))
            if mo > 0.03 {
                var hole = mp
                hole.addCurve(to: pt(-mw, 0), control1: pt(mw * 0.95, low * 1.25), control2: pt(-mw * 0.95, low * 1.25)); hole.closeSubpath()
                m.fill(hole, with: .color(Color(hex: 0x6B2430)))
                var tg = m; tg.clip(to: hole); tg.fill(disc(0, low * 0.62 + 5, 5.8, 4.8), with: .color(Color(hex: 0xFF8F86)))
                m.stroke(hole, with: .color(ink), style: .init(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            } else { m.stroke(mp, with: .color(ink), style: .init(lineWidth: tiny ? 4.4 : 3.5, lineCap: .round)) }
        }

        // Scene light: a wash of the evening, then a warm rim.
        if light.shadeStrength > 0 {
            b.fill(Path(CGRect(x: 25, y: 45, width: 150, height: 125)), with: .linearGradient(Gradient(colors: [light.shade.color(light.shadeStrength * 0.5), light.shade.color(light.shadeStrength)]), startPoint: pt(130, 56), endPoint: pt(80, 160)))
        }
        for (w, a) in tiny ? [(5.0, 0.6)] : [(11.0, 0.24), (6.5, 0.32), (3.0, 0.7)] {
            let r = light.rimStrength * a
            b.stroke(smooth, with: .linearGradient(Gradient(stops: [.init(color: light.rim.color(r), location: 0), .init(color: light.rim.color(r * 0.5), location: 0.45), .init(color: light.rim.color(0), location: 0.8)]), startPoint: pt(165, 80), endPoint: pt(82, 118)), lineWidth: w)
        }
        if rich { // three stray hairs
            var h = Path(); let sway = p.flop * 0.12 + (still ? 0 : sin(t * 1.3) * 0.6)
            for (x, d, l) in [(95.0, -4.0, 7.0), (100, 0.5, 9.5), (105, 4.5, 6.5)] { h.move(to: pt(x, 58)); h.addQuadCurve(to: pt(x + d + sway, 57 - l), control: pt(x + d * 0.2, 57 - l * 0.6)) }
            g.stroke(h, with: .color(Color(hex: 0xFFDCC4)), style: .init(lineWidth: 2.1, lineCap: .round))
            if light.shadeStrength > 0 { g.stroke(h, with: .color(light.shade.color(light.shadeStrength * 0.6)), style: .init(lineWidth: 2.1, lineCap: .round)) }
        }
        if tailCos > 0 { tail() }
        if curl > 0.01 {
            // Front paws tuck up under the chin, side by side.
            var c = g; c.opacity = Mo.band(curl, 0.2, 0.7); c.translateBy(x: 0, y: (1 - curl) * 5)
            for (x, tilt) in [(82.0, 7.0), (117.0, -7.0)] {
                var q = c; q.translateBy(x: x, y: 158); q.rotate(by: .degrees(tilt))
                q.fill(disc(0, 1.6, 18, 11), with: .color(Color(hex: 0xC4674F).opacity(0.28)))
                q.fill(disc(0, 0, 17.5, 10.5), with: .radialGradient(Gradient(colors: [Color(hex: 0xFFF8EE), Color(hex: 0xFFE2CB), Color(hex: 0xF2B497)]), center: pt(-3, -5), startRadius: 1, endRadius: 20))
                var toes = Path(); for tx in [-4.5, 4.0] { toes.move(to: pt(tx, 3)); toes.addLine(to: pt(tx, 7.6)) }
                if !tiny { q.stroke(toes, with: .color(Color(hex: 0xB3634E).opacity(0.5)), style: .init(lineWidth: 1.5, lineCap: .round)) }
                wash(q, disc(0, 0, 17.5, 10.5), 0.8)
            }
        }
    }
}

/// The creature. Alive at rest: breathing, blinking, ears. `level` 0...1 moves it with sound.
/// `heading` turns it: -1 left, 0 toward you, 1 right. `look` steers the eyes (-1...1). Tapping makes it hop unless `interactive` is false.
/// Raise `cheer` by one whenever something goes right: it does a run of happy hops.
struct Creature: View {
    var mood: Mood
    var level: Double
    var walking: Bool
    var heading: Double
    var look: CGPoint?
    var cheer: Int
    var interactive: Bool
    var light: CreatureLight
    @State private var rig = CreatureRig()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme

    init(mood: Mood = .calm, level: Double = 0, walking: Bool = false, heading: Double = 0, look: CGPoint? = nil, cheer: Int = 0, interactive: Bool = true, light: CreatureLight = .room) {
        self.mood = mood; self.level = level; self.walking = walking; self.heading = heading; self.look = look; self.cheer = cheer; self.interactive = interactive; self.light = light
    }

    static func target(_ mood: Mood, level: Double, heading: Double, look: CGPoint?, t: Double, still: Bool) -> CreaturePose {
        var p = CreaturePose.of(mood)
        p.yaw = heading * 0.62
        let lv = Mo.clamp(level)
        if mood == .speaking {
            // With no live level it still talks, in little phrases.
            let chatter = max(0, sin(t * 17) * 0.5 + sin(t * 11.3) * 0.4 + 0.2) * Mo.band(Mo.drift(t * 1.6, 5), -0.5, 0)
            p.mouth = lv > 0.02 ? min(1, lv * 1.25) : (still ? 0.3 : chatter * 0.6)
            if !still { p.squash += p.mouth * 0.035; p.lean += Mo.drift(t * 0.8, 9) * 3 }
        }
        if mood == .listening { p.ear += lv * 0.35; p.eye += lv * 0.05; if !still { p.lean += Mo.drift(t * 0.45, 2) * 2 } }
        if let look { p.lookX = look.x; p.lookY = look.y }
        guard !still, mood != .asleep else { return p }
        if look == nil {
            let g = Habit.glance(t), amt = mood == .listening || mood == .concerned ? 0.25 : mood == .sleepy ? 0.3 : 1
            p.lookX += g.x * amt; p.lookY += g.y * amt
            if mood == .curious { p.lean += g.x * 3 }
        }
        p.lid = Habit.blink(mood == .sleepy ? t * 0.7 : t)
        p.sway = Mo.drift(t * 0.33, 1) * 2.6
        if mood == .happy { p.lean += sin(t * 7.5) * 3.4 * Mo.band(Mo.drift(t * 0.7, 3), -0.1, 0.35) }   // a wiggle that comes and goes
        if mood == .sleepy { p.eye = 0.62 - 0.6 * Mo.band(sin(t * 0.9), -0.2, 0.6); p.lean += sin(t * 0.8) * 2; p.squash += sin(t * 0.8) * 0.012 }
        return p
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height), full = side * 1.6
            Ticker(fps: side < 60 ? 30 : nil) { t in
                Canvas { ctx, size in
                    let toward = walking && heading == 0 ? 0.55 : heading
                    rig.step(to: t, target: Self.target(mood, level: level, heading: toward, look: look, t: t, still: still), walking: walking, still: still, playful: mood == .happy)
                    var l = light
                    if scheme == .dark, light.shadeStrength == 0 { l.shade = Tone(0xB06088); l.shadeStrength = 0.13; l.rim = Tone(0xFFD3B0); l.shadow = 0.45 }
                    let u = side / 150
                    CreaturePainter.draw(ctx, at: CGPoint(x: size.width / 2, y: size.height / 2 + side / 2 - 5 * u), scale: u, size: side, rig: rig, t: t, light: l, still: still)
                }
            }
            .frame(width: full, height: full)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .allowsHitTesting(false)
            .overlay {
                if interactive && side >= 44 {
                    Color.clear.contentShape(Circle()).frame(width: side, height: side).onTapGesture { rig.poke(); Haptic.soft() }
                }
            }
            .onChange(of: cheer) { _, _ in rig.cheer(); Haptic.success() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mood == .asleep ? "Companion, asleep" : "Companion")
        .accessibilityAddTraits(.isImage)
    }
}
