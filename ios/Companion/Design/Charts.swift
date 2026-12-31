import SwiftUI

enum Days {
    static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }()
    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) : nil
    }
    static func key(_ d: Date) -> String { let p = cal.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!) }
    static func short(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
    static func hours(_ h: Double) -> String { let m = Int((h * 60).rounded()); return "\(m / 60)h \(String(format: "%02d", m % 60))m" }
}

/// Five weeks of evenings as a calendar. Each dot is one thing noticed that evening.
/// When `revealed`, the weekday that keeps coming back lights up and gets an outline.
struct PatternGrid: View {
    var insight: Insight
    var revealed: Bool
    var weeks = 5
    @State private var shown = 0.0
    @State private var lit = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.designClock) private var clock
    init(insight: Insight, revealed: Bool, weeks: Int = 5) { self.insight = insight; self.revealed = revealed; self.weeks = weeks }

    var body: some View {
        let m = Model(insight, weeks)
        GridDrawing(model: m, shown: clock == nil ? shown : 1, lit: clock == nil ? lit : (revealed ? 1 : 0))
            .aspectRatio(7.0 / (Double(weeks) + 0.75), contentMode: .fit)
            .onAppear {
                withAnimation(still ? nil : .linear(duration: 1.5)) { shown = 1 }
                if revealed { reveal(after: still ? 0 : 1.35) }
            }
            .onChange(of: revealed) { _, on in if on { reveal(after: 0) } else { withAnimation(.easeOut(duration: 0.3)) { lit = 0 } } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your last \(weeks) weeks")
            .accessibilityValue(m.spoken)
    }
    private func reveal(after d: Double) {
        withAnimation(still ? nil : .easeInOut(duration: 1.3).delay(d)) { lit = 1 }
        Task { try? await Task.sleep(for: .seconds(d + 0.5)); Haptic.success() }
    }

    struct Model {
        var cells: [(day: Int, month: String?, count: Int, future: Bool)] = []
        var weeks: Int, hard: Int, spoken = "", sources: Int
        init(_ i: Insight, _ weeks: Int) {
            self.weeks = weeks; hard = (i.weekday + 5) % 7        // Monday first, so the weekend stays together
            var count: [String: Int] = [:]
            for e in i.evidence { for d in Set(e.days) { count[d, default: 0] += 1 } }
            sources = i.evidence.count
            let last = count.keys.compactMap(Days.date).max() ?? Date(), c = Days.cal
            let back = (c.component(.weekday, from: last) + 5) % 7, monday = c.date(byAdding: .day, value: -back - (weeks - 1) * 7, to: last)!
            for k in 0..<weeks * 7 {
                let d = c.date(byAdding: .day, value: k, to: monday)!, n = c.component(.day, from: d)
                cells.append((n, n == 1 || k == 0 ? d.formatted(.dateTime.month(.abbreviated)) : nil, count[Days.key(d)] ?? 0, d > last))
            }
            let name = c.weekdaySymbols[max(0, min(6, i.weekday - 1))], column = (i.weekday + 5) % 7
            var hits = 0
            for w in 0..<weeks where cells[w * 7 + column].count > 0 { hits += 1 }
            spoken = "\(name)s stand out: something hard on \(hits) of \(weeks). " + i.evidence.map(\.fact).joined(separator: ". ")
        }
    }
}
/// The calendar view under its other name.
typealias WeekGrid = PatternGrid

private struct GridDrawing: View, Animatable {
    var model: PatternGrid.Model, shown: Double, lit: Double
    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(shown, lit) }
        set { shown = newValue.first; lit = newValue.second }
    }
    var body: some View {
        Canvas { ctx, size in
            let cw = size.width / 7, head = cw * 0.62, ch = (size.height - head) / Double(model.weeks), gap = cw * 0.075, rad = cw * 0.24
            let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
            for c in 0..<7 {
                let hard = c == model.hard, on = hard ? Mo.band(lit, 0, 0.3) : 0
                let y = head * 0.42, f = Font.system(size: cw * 0.255, weight: .bold, design: .rounded)
                ctx.draw(Text(names[c]).font(f).foregroundStyle(Ink.soft.opacity(1 - on)), at: CGPoint(x: (Double(c) + 0.5) * cw, y: y))
                if on > 0 { ctx.draw(Text(names[c]).font(f).foregroundStyle(Ink.peachText.opacity(on)), at: CGPoint(x: (Double(c) + 0.5) * cw, y: y)) }
            }
            for (k, cell) in model.cells.enumerated() {
                let c = k % 7, r = k / 7, hard = c == model.hard
                let u = Mo.clamp((shown * 1.5 - Double(k) / Double(model.cells.count) * 1.0) / 0.35)
                guard u > 0 else { continue }
                // The hard column lights from the top week down.
                let on = hard && cell.count > 0 ? Mo.band(lit, 0.08 + Double(r) * 0.09, 0.32 + Double(r) * 0.09) : 0
                let grow = Mo.pop(u) * (1 + 0.09 * sin(on * .pi)), quiet = hard ? 1 : 1 - lit * 0.12
                let rect = CGRect(x: Double(c) * cw + gap, y: head + Double(r) * ch + gap, width: cw - gap * 2, height: ch - gap * 2)
                var g = ctx; g.translateBy(x: rect.midX, y: rect.midY); g.scaleBy(x: grow, y: grow); g.translateBy(x: -rect.midX, y: -rect.midY); g.opacity = min(1, u * 2) * quiet
                let shape = Path(roundedRect: rect, cornerRadius: rad, style: .continuous)
                g.fill(shape, with: .color(Ink.card))
                if cell.count > 0 { g.fill(shape, with: .color(Ink.lilac.opacity(0.75 * (1 - on)))) }
                if on > 0 { g.fill(shape, with: .color(Ink.peach.opacity(on))) }
                let ink = on > 0.5 ? Ink.onPeach : (cell.count > 0 ? Ink.cream : Ink.faint)
                g.draw(Text("\(cell.day)").font(.system(size: cw * 0.29, weight: cell.count > 0 ? .bold : .medium, design: .rounded)).foregroundStyle(ink), at: CGPoint(x: rect.midX, y: rect.midY - (cell.count > 0 ? ch * 0.12 : 0)))
                let n = min(cell.count, 5), ds = cw * 0.085, dg = ds * 1.55
                for i in 0..<n {
                    let du = Mo.pop((shown * 2 - 0.5 - Double(k) / Double(model.cells.count) - Double(i) * 0.05) / 0.3)
                    let x = rect.midX + (Double(i) - Double(n - 1) / 2) * dg, s = ds * du
                    if s > 0 { g.fill(Path(ellipseIn: CGRect(x: x - s / 2, y: rect.midY + ch * 0.2 - s / 2, width: s, height: s)), with: .color(ink)) }
                }
            }
            let o = Mo.band(lit, 0.45, 1)
            if o > 0 {
                let r = CGRect(x: Double(model.hard) * cw - gap * 0.3, y: head - gap * 0.3, width: cw + gap * 0.6, height: size.height - head + gap * 0.3).intersection(CGRect(x: 1.5, y: 0, width: size.width - 3, height: size.height - 1.5))
                ctx.stroke(Path(roundedRect: r, cornerRadius: rad * 1.35, style: .continuous).trimmedPath(from: 0, to: o), with: .color(Ink.cream), style: .init(lineWidth: 2.6, lineCap: .round))
            }
        }
    }
}

/// Hours slept, night by night. Highlighted nights rise last, in peach, with their hours written along the top.
struct SleepBars: View {
    var nights: [SleepNight]
    var highlight: Set<String>
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.designClock) private var clock
    init(nights: [SleepNight], highlight: Set<String> = []) { self.nights = nights; self.highlight = highlight }
    var body: some View {
        let sorted = nights.sorted { $0.day < $1.day }
        BarsDrawing(nights: sorted, highlight: highlight, shown: clock == nil ? shown : 1)
            .frame(minHeight: 120, idealHeight: 170)
            .onAppear { withAnimation(still ? nil : .linear(duration: 1.7)) { shown = 1 } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sleep over \(sorted.count) nights")
            .accessibilityValue(spoken(sorted))
    }
    private func spoken(_ all: [SleepNight]) -> String {
        let hot = all.filter { highlight.contains($0.day) }, rest = all.filter { !highlight.contains($0.day) }
        func avg(_ n: [SleepNight]) -> String { n.isEmpty ? "no data" : Days.hours(n.map(\.hours).reduce(0, +) / Double(n.count)) }
        return hot.isEmpty ? "Average \(avg(all))" : "Marked nights average \(avg(hot)). Other nights average \(avg(rest))."
    }
}
private struct BarsDrawing: View, Animatable {
    var nights: [SleepNight], highlight: Set<String>, shown: Double
    var animatableData: Double { get { shown } set { shown = newValue } }
    var body: some View {
        Canvas { ctx, size in
            guard !nights.isEmpty else { return }
            let n = Double(nights.count), top = 26.0, foot = 22.0, H = size.height - top - foot, bw = size.width / n, peak = max(8, nights.map(\.hours).max() ?? 8)
            let base = top + H
            var labelEnd = -100.0
            for (i, night) in nights.enumerated() {
                let hot = highlight.contains(night.day), start = hot ? 0.5 + Double(i) / n * 0.22 : Double(i) / n * 0.38
                let u = Mo.pop((shown - start) / 0.28), h = H * night.hours / peak * u, w = min(bw * 0.7, 22), x = (Double(i) + 0.5) * bw
                guard h > 0.5 else { continue }
                ctx.fill(Path(roundedRect: CGRect(x: x - w / 2, y: base - h, width: w, height: h), cornerRadius: min(w / 2, 7), style: .continuous), with: .color(hot ? Ink.peach : Ink.lilac))
                if hot {
                    let a = Mo.band(shown, start + 0.12, start + 0.27), hrs = Int(night.hours), mins = Int((night.hours - Double(hrs)) * 60 + 0.5)
                    let lx = min(max(x, 22), size.width - 22)
                    if let d = Days.date(night.day), lx - labelEnd > 46 {
                        ctx.draw(Text(Days.short(d)).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.soft.opacity(a)), at: CGPoint(x: lx, y: base + 13)); labelEnd = lx
                        ctx.draw(Text("\(hrs)h \(mins)m").font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(Ink.peachText.opacity(a)), at: CGPoint(x: lx, y: 9))
                    }
                }
            }
            var line = Path(); line.move(to: CGPoint(x: 0, y: base + 1)); line.addLine(to: CGPoint(x: size.width, y: base + 1))
            ctx.stroke(line, with: .color(Ink.line), lineWidth: 1.5)
        }
    }
}

/// A picture-book map: the path to the viewpoint fills in as the walk goes on, with the creature walking it.
struct RouteMap: View {
    var progress: Double
    @State private var drawn = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.designClock) private var clock
    init(progress: Double) { self.progress = progress }
    var body: some View {
        let p = Mo.clamp(progress)
        GeometryReader { geo in
            let s = max(geo.size.width / 390, geo.size.height / 300)
            RouteDrawing(progress: p, drawn: clock == nil ? drawn : 1, scale: s, moving: p > 0 && p < 1)
        }
        .clipped()
        .animation(still ? nil : .easeInOut(duration: 1.0), value: p)
        .onAppear { withAnimation(still ? nil : .easeInOut(duration: 1.4)) { drawn = 1 } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Walking route")
        .accessibilityValue(p >= 1 ? "You're there" : "\(Int(p * 100)) percent of the way")
    }
}
private struct RouteDrawing: View, Animatable {
    var progress: Double, drawn: Double, scale: Double, moving: Bool
    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(progress, drawn) }
        set { progress = newValue.first; drawn = newValue.second }
    }
    static let route: Path = {
        var p = Path(); p.move(to: CGPoint(x: 52, y: 246))
        p.addCurve(to: CGPoint(x: 158, y: 190), control1: CGPoint(x: 60, y: 204), control2: CGPoint(x: 116, y: 214))
        p.addCurve(to: CGPoint(x: 214, y: 118), control1: CGPoint(x: 206, y: 164), control2: CGPoint(x: 168, y: 126))
        p.addCurve(to: CGPoint(x: 330, y: 66), control1: CGPoint(x: 268, y: 108), control2: CGPoint(x: 292, y: 104))
        return p
    }()
    /// Even steps along the path, for placing the creature.
    static let table: [CGPoint] = (0...100).map { i in i == 0 ? CGPoint(x: 52, y: 246) : route.trimmedPath(from: 0, to: Double(i) / 100).currentPoint ?? CGPoint(x: 330, y: 66) }
    static func point(_ u: Double) -> CGPoint { let x = Mo.clamp(u) * 100, i = min(Int(x), 99), f = x - Double(i), a = table[i], b = table[i + 1]; return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f) }
    var body: some View {
        GeometryReader { geo in
            let ox = (geo.size.width - 390 * scale) / 2, oy = (geo.size.height - 300 * scale) / 2
            let here = Self.point(progress), ahead = Self.point(progress + 0.02), side = 56 * min(scale, 1.3)
            ZStack {
                Canvas { ctx, size in
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(day: 0xF4EFE2, night: 0x322860)))
                    var g = ctx; g.translateBy(x: ox, y: oy); g.scaleBy(x: scale, y: scale)
                    land(g)
                    let path = Self.route.trimmedPath(from: 0, to: max(drawn, 0.001))
                    g.stroke(path, with: .color(Color(day: 0xFFFFFF, night: 0x54488A)), style: .init(lineWidth: 17, lineCap: .round))
                    g.stroke(path, with: .color(Color(day: 0xB9A9C6, night: 0xB9AACC)), style: .init(lineWidth: 3.6, lineCap: .round, dash: [0.1, 9.5]))
                    if progress > 0.002 { g.stroke(Self.route.trimmedPath(from: 0, to: min(progress, drawn)), with: .color(Ink.peach), style: .init(lineWidth: 8.5, lineCap: .round)) }
                    goal(g, Mo.pop((drawn - 0.6) / 0.4))
                }
                Creature(mood: progress >= 1 ? .happy : .calm, walking: moving, heading: ahead.x >= here.x ? 0.7 : -0.7)
                    .frame(width: side, height: side)
                    .position(x: ox + here.x * scale, y: oy + here.y * scale - side * 0.34)
            }
        }
    }
    private func land(_ g: GraphicsContext) {
        let street = Color(day: 0xFFFFFF, night: 0x40346F), green = Color(day: 0xC9E8B4, night: 0x35615A), deep = Color(day: 0x9FD092, night: 0x2A4E50), water = Color(day: 0xB5DFF8, night: 0x2F4A86)
        var park = Path(); park.move(to: CGPoint(x: 236, y: -60)); park.addCurve(to: CGPoint(x: 268, y: 150), control1: CGPoint(x: 190, y: 30), control2: CGPoint(x: 216, y: 126)); park.addCurve(to: CGPoint(x: 480, y: 170), control1: CGPoint(x: 330, y: 176), control2: CGPoint(x: 420, y: 130)); park.addLine(to: CGPoint(x: 480, y: -60)); park.closeSubpath()
        g.fill(park, with: .color(green))
        var lake = Path(); lake.move(to: CGPoint(x: -60, y: -60)); lake.addLine(to: CGPoint(x: 116, y: -60)); lake.addCurve(to: CGPoint(x: 62, y: 86), control1: CGPoint(x: 150, y: 6), control2: CGPoint(x: 118, y: 70)); lake.addCurve(to: CGPoint(x: -60, y: 116), control1: CGPoint(x: 20, y: 98), control2: CGPoint(x: -20, y: 92)); lake.closeSubpath()
        g.fill(lake, with: .color(water))
        var st = Path()
        for (a, b, c) in [((-60.0, 168.0), (60.0, 132.0), (236.0, 190.0)), ((236, 190), (330, 214), (470, 200)), ((110, 360), (96, 240), (146, 90)), ((146, 90), (160, 40), (150, -60)), ((262, 360), (250, 270), (272, 200)), ((-60, 286), (150, 262), (470, 292)), ((368, 360), (352, 270), (366, 206))] {
            st.move(to: CGPoint(x: a.0, y: a.1)); st.addQuadCurve(to: CGPoint(x: c.0, y: c.1), control: CGPoint(x: b.0, y: b.1))
        }
        g.stroke(st, with: .color(street), style: .init(lineWidth: 11, lineCap: .round))
        var homes = Path()
        for (x, y) in [(20.0, 196.0), (176, 226), (204, 236), (300, 232), (324, 246), (180, 306), (30, 316), (206, 312), (300, 318), (118, 136)] { homes.addRoundedRect(in: CGRect(x: x, y: y, width: 21, height: 17), cornerSize: CGSize(width: 5, height: 5)) }
        g.fill(homes, with: .color(Color(day: 0xE5DBEE, night: 0x473A7A)))
        var trees = Path()
        for (x, y, r) in [(262.0, 24.0, 11.0), (284, 40, 8), (246, 76, 9), (376, 116, 11), (352, 128, 8), (392, 92, 9), (288, 142, 8), (256, 128, 7), (386, 24, 12), (30, 226, 8), (10, 240, 10)] { trees.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
        g.fill(trees, with: .color(deep))
    }
    private func goal(_ g: GraphicsContext, _ k: Double) {
        guard k > 0.01 else { return }
        var d = g; d.translateBy(x: 330, y: 62); d.scaleBy(x: k, y: k)
        let r = CGRect(x: -23, y: -23, width: 46, height: 46)
        d.fill(Path(ellipseIn: r.insetBy(dx: -4, dy: -4)), with: .color(Color(day: 0xFFFFFF, night: 0xFDF3EA)))
        var c = d; c.clip(to: Path(ellipseIn: r))
        c.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x8455AB), Color(hex: 0xF97C97), Color(hex: 0xFFC78A)]), startPoint: CGPoint(x: 0, y: -23), endPoint: CGPoint(x: 0, y: 14)))
        c.fill(Path(ellipseIn: CGRect(x: -9, y: 0, width: 18, height: 18)), with: .color(Color(hex: 0xFFEBB8)))
        c.fill(Path(ellipseIn: CGRect(x: -34, y: 10, width: 50, height: 34)), with: .color(Color(hex: 0x583473))); c.fill(Path(ellipseIn: CGRect(x: -8, y: 13, width: 50, height: 34)), with: .color(Color(hex: 0x3B2456)))
    }
}
