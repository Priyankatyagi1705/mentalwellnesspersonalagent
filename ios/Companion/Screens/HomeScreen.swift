import SwiftUI
import Charts

/// Home: what's coming, the pattern behind it, and everything it knows. Three ordinary tabs.
@MainActor struct HomeScreen: View {
    @Environment(Store.self) private var store
    @State private var talking = false

    var body: some View {
        @Bindable var store = store
        ZStack {
            if talking {
                NightTalk(length: 10) { withAnimation(.easeInOut(duration: 0.3)) { talking = false; store.lateHour = false } }
                    .transition(.opacity)
            } else {
                TabView(selection: $store.tab) {
                    TodayTab(talk: talk).tabItem { Label("Today", systemImage: "sun.max") }.tag(Store.HomeTab.today)
                    InsightsTab().tabItem { Label("Insights", systemImage: "chart.bar") }.tag(Store.HomeTab.insights)
                    MemoryScreen(embedded: true).tabItem { Label("You", systemImage: "person") }.tag(Store.HomeTab.you)
                }
                .tint(Ink.peachText).transition(.opacity)
            }
        }
        .onChange(of: store.talk) { _, t in if t == .listening, !talking { talk() } }
    }
    private func talk() {
        Haptic.soft()
        let h = Week.calendar.component(.hour, from: store.now)
        withAnimation(.easeInOut(duration: 0.3)) { talking = true; store.lateHour = h >= 18 || h < 5 }
    }
}

extension Sign {
    var icon: String { switch self { case .lateText: "message"; case .mention: "bubble.left.and.bubble.right"; case .heart: "heart"; case .shortNight: "bed.double" } }
}

// MARK: - Pieces

/// A white card with a hairline edge.
@MainActor struct Panel<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.card, in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.line.opacity(0.7)) }
    }
}
@MainActor private struct SectionTitle: View {
    var text: String
    var body: some View {
        Text(text).font(.lead).accessibilityAddTraits(.isHeader).padding(.top, 28).padding(.bottom, 10)
    }
}
@MainActor private struct TabPage<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 28)
                .frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(Ink.cream)
        .background(DayBackground())
    }
}

// MARK: - Today

@MainActor private struct TodayTab: View {
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    var talk: () -> Void

    var body: some View {
        TabPage {
            header
            WeekStrip(now: store.now, hard: store.feeling == nil ? planDate : nil).padding(.top, 18)
            // Today comes first. What's ahead comes after.
            Group { if let n = store.notice { reachingOut(n) } else { talkRow } }.padding(.top, 18).transition(.opacity)
            upNext.padding(.top, 12)
            ProblemNote { await store.preparePlan() }.padding(.top, 12)
            lately
            if !store.signals.recentNights.isEmpty || !store.signals.messages.isEmpty {
                SectionTitle(text: "Your week")
                if typeSize.isAccessibilitySize { VStack(spacing: 12) { metrics } } else { HStack(alignment: .top, spacing: 12) { metrics } }
            }
            OfflineNote().padding(.top, 16)
        }
        .animation(.settle, value: store.notice)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(When.long(store.now)).font(.small).foregroundStyle(Ink.soft)
                Text(greeting).font(.hero).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            Button { store.go(.safety) } label: {
                Label("Help now", systemImage: "phone").font(.small.weight(.semibold))
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(Ink.card, in: .capsule).target()
            }
            .buttonStyle(.plain)
        }
    }
    private var greeting: String {
        let h = Week.calendar.component(.hour, from: store.now)
        if h < 5 { return store.name.isEmpty ? "Still up?" : "Still up, \(store.name)?" }
        let part = h >= 18 ? "Good evening" : h < 12 ? "Good morning" : "Good afternoon"
        return store.name.isEmpty ? part : "\(part), \(store.name)"
    }
    private var planDate: Date? {
        if let d = store.plan.flatMap({ When.date($0.day) }) { return d }
        guard let w = store.insight?.weekday else { return nil }
        return (0 ..< 7).compactMap { Week.calendar.date(byAdding: .day, value: $0, to: store.now) }.first { Week.calendar.component(.weekday, from: $0) == w }
    }
    private var dayName: String { planDate.map { Week.calendar.isDate($0, inSameDayAs: store.now) ? "Tonight" : "\(When.weekday(of: $0)) evening" } ?? "Tonight" }

    /// What is coming, and the one thing to do about it.
    @ViewBuilder private var upNext: some View {
        if store.wantsSpace {
            Panel {
                Text("Quiet tonight").font(.title)
                Text("You asked for space. Companion won't message you.").font(.copy).foregroundStyle(Ink.soft).padding(.top, 4)
            }
        } else if store.feeling != nil {
            Panel {
                label("Next up")
                Text("Next \(store.hardDay ?? "week")").font(.title)
                Text("New ideas will be ready by \(store.readyDay).").font(.copy).foregroundStyle(Ink.soft).padding(.top, 4)
            }
        } else if let plan = store.plan, !plan.items.isEmpty {
            let set = !store.picked.isEmpty
            let items = plan.items.filter { !set || store.picked.contains($0.id) }.sorted { $0.at < $1.at }
            Panel {
                label(set ? "Your plan" : store.planPreparedBy == "automation" ? "Prepared for you" : "Ready for you")
                Text(dayName).font(.title)
                Text(set ? "You're all set." : "Usually your hardest time. Here are \(Count.word(items.count).lowercased()) ways to make it easier.")
                    .font(.copy).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(When.time(item.at)).font(.small.monospacedDigit()).foregroundStyle(Ink.soft).frame(width: 66, alignment: .leading)
                            Text(item.title).font(.copy.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 11)
                        .overlay(alignment: .top) { Rectangle().fill(Ink.line.opacity(0.7)).frame(height: 1) }
                    }
                }
                .padding(.top, 14)
                PrimaryButton(title: set ? "View plan" : "Choose what sounds good") { Haptic.tap(); store.go(.plan) }.padding(.top, 8)
            }
        } else if store.insight != nil {
            Panel {
                label("Coming up")
                Text(dayName).font(.title)
                Text("Usually your hardest time. Companion can find a few things that might help.").font(.copy).foregroundStyle(Ink.soft)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                if store.working {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(store.steps.last?.title ?? "Finding ideas").font(.copy.weight(.medium)).contentTransition(.opacity)
                    }
                    .frame(minHeight: 52)
                } else {
                    PrimaryButton(title: "Find ideas") { Task { await store.preparePlan() } }.padding(.top, 16)
                }
            }
        } else {
            Panel {
                Text("Start with your data").font(.title)
                Text("Connect at least one source so Companion can learn which evenings are harder.").font(.copy).foregroundStyle(Ink.soft)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                PrimaryButton(title: "Connect your data") { store.go(.connect) }.padding(.top, 16)
            }
        }
    }
    private var lastNight: SleepNight? { store.signals.recentNights.last }
    private var opener: String { store.smallHours ? "Can't sleep? I'm here" : (lastNight?.hours ?? 9) < 5 ? "Short night. How are you?" : "How's today going?" }
    /// What it already knows, so they don't have to start with it.
    private var known: String {
        guard let n = lastNight, n.hours < 5 else { return "Leave a voice note. Ten seconds is enough." }
        return "You slept \(When.hours(n.hours)) last night. No need to explain, just talk."
    }
    /// What they tried on other days, and what worked.
    @ViewBuilder private var lately: some View {
        let helped = store.moments.filter { $0.helped == true }.suffix(3).reversed()
        if !helped.isEmpty {
            SectionTitle(text: "What's been helping")
            Panel {
                ForEach(Array(helped)) { m in
                    if let e = m.did {
                        HStack(spacing: 12) {
                            Image(systemName: e.icon).font(.system(size: 15)).foregroundStyle(Ink.peachText).frame(width: 24)
                            Text(e.title(store)).font(.copy.weight(.medium))
                            Spacer(minLength: 8)
                            Text("\(When.weekday(of: m.at)), \(When.time(m.at))").font(.small).foregroundStyle(Ink.soft)
                        }
                        .padding(.vertical, 6).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
    private func label(_ text: String) -> some View {
        Text(text).font(.small.weight(.semibold)).foregroundStyle(Ink.peachText).padding(.bottom, 4)
    }

    /// Companion speaking first, with its reasons in plain sight and a way to say "not this time".
    private func reachingOut(_ n: Notice) -> some View {
        Panel {
            Text(n.about == nil ? "Rough moment?" : "That can bring a lot back").font(.title)
            Text("I'm here. You don't have to explain.").font(.copy).foregroundStyle(Ink.soft).padding(.top, 4)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(n.reasons) { r in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: r.sign.icon).font(.system(size: 15)).foregroundStyle(Ink.hardText).frame(width: 22)
                        Text(r.text).font(.copy).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 14)
            Pair {
                QuietButton(title: "Not this time") { Haptic.tap(); withAnimation(.settle) { store.notThisTime() } }
            } second: {
                PrimaryButton(title: "Talk to me") { talk(); store.wasRight() }
            }
            .padding(.top, 16)
        }
    }

    private var talkRow: some View {
        Button(action: talk) {
            Panel {
                HStack(spacing: 14) {
                    Image(systemName: "mic.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(Ink.onPeach)
                        .frame(width: 42, height: 42).background(Ink.peach, in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        if let note = store.note {
                            Text("\u{201C}\(note.text)\u{201D}").font(.journal).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                            Text("Your voice note, \(When.time(note.at)). Tap to add another.").font(.small).foregroundStyle(Ink.soft)
                        } else {
                            Text(opener).font(.lead)
                            Text(known).font(.small).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var metrics: some View {
        let nights = Array(store.signals.recentNights.suffix(7))
        if let last = nights.last {
            MetricCard(title: "Sleep", value: When.hours(last.hours), note: "Last night", bars: nights.map { ($0.day, $0.hours, $0.hours < 5) }) { store.tab = .insights }
        }
        if !store.signals.messages.isEmpty {
            let days = lateByDay
            MetricCard(title: "Late texts", value: "\(Int(days.reduce(0) { $0 + $1.1 }))", note: "Past 7 nights", bars: days.map { ($0.0, $0.1, $0.1 >= 3) }) { store.tab = .insights }
        }
    }
    /// Texts sent after 10 PM, by the evening they belong to.
    private var lateByDay: [(String, Double)] {
        let c = Week.calendar, counts = store.signals.lateByEvening
        return (1 ... 7).reversed().compactMap { c.date(byAdding: .day, value: -$0, to: store.now) }.map { (Week.day($0), Double(counts[Week.day($0)] ?? 0)) }
    }
}

/// The next seven days, with the harder one marked.
@MainActor private struct WeekStrip: View {
    var now: Date
    var hard: Date?
    var body: some View {
        let c = Week.calendar
        HStack(spacing: 0) {
            ForEach(0 ..< 7, id: \.self) { i in
                let d = c.date(byAdding: .day, value: i, to: now) ?? now, isHard = hard.map { c.isDate($0, inSameDayAs: d) } ?? false
                VStack(spacing: 6) {
                    Text(When.weekday(of: d).prefix(3)).font(.caption.weight(.medium)).foregroundStyle(i == 0 ? Ink.cream : Ink.soft)
                    Text("\(c.component(.day, from: d))").font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(i == 0 ? Ink.onPeach : Ink.cream)
                        .frame(width: 36, height: 36).background(i == 0 ? Ink.peach : .clear, in: .circle)
                    Circle().fill(isHard ? Ink.hard : .clear).frame(width: 6, height: 6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(When.long(d))\(i == 0 ? ", today" : "")\(isHard ? ", often a harder evening" : "")")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

@MainActor private struct MetricCard: View {
    var title: String
    var value: String
    var note: String
    var bars: [(day: String, value: Double, flagged: Bool)]
    var open: () -> Void
    var body: some View {
        Button(action: open) {
            Panel(padding: 14) {
                HStack {
                    Text(title).font(.small.weight(.medium)).foregroundStyle(Ink.soft)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Ink.faint)
                }
                Text(value).font(.title.monospacedDigit()).padding(.top, 6)
                Text(note).font(.footnote).foregroundStyle(Ink.soft)
                Chart(bars, id: \.day) { b in
                    BarMark(x: .value("Day", b.day), y: .value(title, max(b.value, 0.12)), width: .ratio(0.62))
                        .foregroundStyle(b.flagged ? Ink.hard : Ink.usual).cornerRadius(3)
                }
                .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 52).padding(.top, 12).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(title). \(value). \(note)").accessibilityAddTraits(.isButton)
    }
}

// MARK: - Insights

@MainActor private struct InsightsTab: View {
    @Environment(Store.self) private var store

    var body: some View {
        TabPage {
            Text("Insights").font(.hero).accessibilityAddTraits(.isHeader)
            if let i = store.insight {
                Text("From the last five weeks of what you shared").font(.small).foregroundStyle(Ink.soft).padding(.top, 2)
                Panel {
                    Text("Your pattern").font(.small.weight(.semibold)).foregroundStyle(Ink.hardText)
                    Text(i.headline).font(.title).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    Text(i.why).font(.copy).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }
                .padding(.top, 18)
                if !store.signals.recentNights.isEmpty { sleep(i).padding(.top, 12) }
                if !store.signals.lateTexts.isEmpty { texts(i).padding(.top, 12) }
                SectionTitle(text: "What this is based on")
                Panel {
                    ForEach(i.evidence) { e in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Image(systemName: SourceIcon.name(e.source)).font(.system(size: 15)).foregroundStyle(Ink.soft).frame(width: 22)
                                Text(e.fact).font(.copy).fixedSize(horizontal: false, vertical: true)
                            }
                            if let q = e.quote, !q.isEmpty {
                                Text("\u{201c}\(q)\u{201d}").font(.small.italic()).foregroundStyle(Ink.soft).padding(.leading, 34).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 10)
                        if e.id != i.evidence.last?.id { Rectangle().fill(Ink.line.opacity(0.7)).frame(height: 1).padding(.leading, 34) }
                    }
                }
                QuietButton(title: "Something's not right") { store.go(.insight) }.padding(.top, 14)
                Text("Companion notices patterns. It doesn't diagnose.").font(.footnote).foregroundStyle(Ink.soft)
                    .frame(maxWidth: .infinity).padding(.top, 14)
            } else {
                Panel {
                    Text("No pattern yet").font(.title)
                    Text("Share a little more and Companion will keep looking.").font(.copy).foregroundStyle(Ink.soft).padding(.top, 4)
                    PrimaryButton(title: "Connect your data") { store.go(.connect) }.padding(.top, 16)
                }
                .padding(.top, 18)
            }
        }
    }

    private func isHard(_ day: String, _ i: Insight) -> Bool { When.date(day).map { Week.calendar.component(.weekday, from: $0) == i.weekday } ?? false }
    private func average(_ n: [SleepNight]) -> Double? { n.isEmpty ? nil : n.map(\.hours).reduce(0, +) / Double(n.count) }

    private func sleep(_ i: Insight) -> some View {
        let nights = store.signals.recentNights, hard = nights.filter { isHard($0.day, i) }, rest = nights.filter { !isHard($0.day, i) }, day = When.weekday(i.weekday)
        return Panel {
            Text("Sleep").font(.lead)
            HStack(alignment: .top, spacing: 28) {
                if let a = average(hard) { stat("\(day) nights", When.hours(a), Ink.hard) }
                if let a = average(rest) { stat("Other nights", When.hours(a), Ink.usual) }
            }
            .padding(.top, 12)
            Chart {
                ForEach(nights) { n in
                    if let d = When.date(n.day) {
                        BarMark(x: .value("Night", d, unit: .day), y: .value("Hours", n.hours), width: .ratio(0.7))
                            .foregroundStyle(isHard(n.day, i) ? Ink.hard : Ink.usual).cornerRadius(2)
                    }
                }
            }
            .chartYScale(domain: 0 ... 10)
            .chartYAxis { AxisMarks(position: .trailing, values: [0, 4, 8]) { v in
                AxisGridLine().foregroundStyle(Ink.line)
                AxisValueLabel { if let h = v.as(Int.self) { Text("\(h)h").foregroundStyle(Ink.soft) } }
            } }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { v in
                AxisValueLabel { if let d = v.as(Date.self) { Text(When.short(d)).foregroundStyle(Ink.soft) } }
            } }
            .frame(height: 170).padding(.top, 16)
            .accessibilityLabel("Hours slept each night. \(day) nights are shown in amber.")
        }
    }
    private func texts(_ i: Insight) -> some View {
        let counts = store.signals.lateByEvening
        let week = (1 ... 7).map { w in (name: String(When.weekday(w).prefix(3)), n: counts.filter { k, _ in When.date(k).map { Week.calendar.component(.weekday, from: $0) == w } ?? false }.values.reduce(0, +), hard: w == i.weekday) }
        return Panel {
            Text("Texts sent after 10 PM").font(.lead)
            Text("By evening").font(.small).foregroundStyle(Ink.soft).padding(.top, 2)
            Chart(week, id: \.name) { d in
                BarMark(x: .value("Day", d.name), y: .value("Texts", d.n), width: .ratio(0.55))
                    .foregroundStyle(d.hard ? Ink.hard : Ink.usual).cornerRadius(4)
                    .annotation(position: .top, spacing: 4) { if d.n > 0 { Text("\(d.n)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Ink.cream) } }
            }
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks { _ in AxisValueLabel().foregroundStyle(Ink.soft) } }
            .frame(height: 140).padding(.top, 14)
        }
    }
    private func stat(_ name: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) { Circle().fill(color).frame(width: 8, height: 8); Text(name).font(.small).foregroundStyle(Ink.soft) }
            Text(value).font(.title.monospacedDigit())
            Text("average").font(.caption).foregroundStyle(Ink.soft)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Ten seconds, no typing, no advice back. Then "Got it." and the time.
@MainActor struct NightTalk: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    var close: () -> Void
    enum Beat { case ready, listening, got, typing }
    @State private var beat: Beat = .ready
    @State private var pressedAt: Date?
    @State private var latched = false      // started with a quick tap, so letting go does not stop it
    @State private var opening: Task<Void, Never>?
    @State private var limit: Task<Void, Never>?
    @State private var start = Date()
    @State private var text = ""
    @State private var ease: Ease?
    @FocusState private var focused: Bool
    let length: Double
    init(length: Double = 10, close: @escaping () -> Void) { self.length = length; self.close = close }

    var body: some View {
        if let ease { EaseScreen(ease: ease, close: close).transition(.opacity) } else { page }
    }
    private var offering: Bool { beat == .got && !store.said.isEmpty }
    private var page: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: leave) { Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).target() }
                    .buttonStyle(.plain).accessibilityLabel("Close")
                Spacer()
            }
            .padding(.horizontal, 10)
            Spacer(minLength: 8)
            Text(title).font(.hero).contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            Text(line).font(beat == .got && !store.heard.isEmpty ? .journal : .lead).foregroundStyle(beat == .got ? Ink.cream : Ink.soft).multilineTextAlignment(.center)
                .frame(maxWidth: 320, minHeight: offering ? 0 : 84, alignment: .top).padding(.top, 10)
                .contentTransition(.opacity).animation(.easeOut, value: line)
            if !offering { ring.padding(.vertical, 12).transition(.opacity) }
            if beat == .got, !store.said.isEmpty {
                Text(store.said).font(.lead).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Gap.side).padding(.top, 20).transition(.opacity)
                EaseList { e in withAnimation(.easeInOut(duration: 0.4)) { ease = e } }
                    .padding(.horizontal, Gap.side).padding(.top, 36).transition(.opacity)
            }
            Spacer(minLength: 8)
            controls.padding(.horizontal, Gap.side).padding(.bottom, 12)
        }
        .foregroundStyle(Ink.cream)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DayBackground().ignoresSafeArea() }
        .onDisappear { limit?.cancel() }
        .onChange(of: store.talk) { old, t in
            if t == .denied { withAnimation(.settle) { beat = .typing } }
            else if old == .listening, beat == .listening { withAnimation(.settle) { beat = .got }; Haptic.success() }
        }
        .onChange(of: store.heard) { _, words in if beat == .got, !words.isEmpty { store.keepMoment(words) } }
        .animation(.settle, value: store.said)
    }

    /// The small hours, when nobody else is up.
    private var small: Bool { store.smallHours }
    private var title: String {
        switch beat {
        case .ready: small ? "I'm here" : "How's today going?"
        case .listening: "I'm listening"
        case .got: "Got it. \(When.time(store.now))"
        case .typing: "Type it instead"
        }
    }
    private var line: String {
        switch beat {
        case .ready: small ? "Hold and say what's on your mind. No need to start from the beginning." : "Press and hold to leave a voice note. Ten seconds is enough."
        case .typing: store.talk == .denied ? "I can't use the microphone right now." : "A few words are enough."
        case .got: store.heard
        case .listening: latched ? "Tap when you're done." : "Let go when you're done."
        }
    }
    private var ring: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: beat != .listening)) { t in
            let k = beat == .listening ? min(1, max(0, t.date.timeIntervalSince(start) / length)) : beat == .got ? 1 : 0
            Image(systemName: beat == .got ? "checkmark" : beat == .typing ? "keyboard" : "mic.fill")
                .font(.system(size: 54, weight: .medium)).foregroundStyle(Ink.peachText).contentTransition(.symbolEffect(.replace))
                .frame(width: 200, height: 200)
                .background {
                    Circle().fill(Ink.card)
                    Circle().fill(Ink.peach.opacity(0.14)).scaleEffect(still ? 1 : 1 + store.level * 0.22)
                }
                .overlay { Circle().trim(from: 0, to: k).stroke(Ink.peach, style: .init(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)) }
        }
        .scaleEffect(pressedAt != nil && !still ? 0.95 : 1).animation(.spring(response: 0.3, dampingFraction: 0.6), value: pressedAt)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if pressedAt == nil { down() } }.onEnded { _ in up() })
        .allowsHitTesting(beat == .ready || beat == .listening)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beat == .listening ? "Stop and send" : "Leave a voice note").accessibilityAddTraits(.isButton)
        .accessibilityHidden(beat == .got || beat == .typing)
        .accessibilityAction { if beat == .ready { latched = true; listen() } else { Task { await finish() } } }
    }
    @ViewBuilder private var controls: some View {
        switch beat {
        case .ready: QuietButton(title: "Type it instead") { withAnimation(.settle) { beat = .typing } }
        case .listening: QuietButton(title: "Cancel", action: leave)
        case .got: PrimaryButton(title: offering ? "I just needed to say it" : store.lateHour ? "Good night" : "Done", action: close)
        case .typing:
            VStack(spacing: 14) {
                TextField("", text: $text, prompt: Text("Today was...").foregroundStyle(Ink.faint), axis: .vertical)
                    .textFieldStyle(.plain).font(.lead).lineLimit(1...4).focused($focused)
                    .padding(18).background(Ink.raised, in: .rect(cornerRadius: 20)).accessibilityLabel("What's on your mind")
                MainAction(title: "That's all", missing: text.isEmpty ? "Take your time" : nil) {
                    let words = text; focused = false
                    withAnimation(.settle) { beat = .got }
                    Haptic.success()
                    Task { await store.say(words) }
                }
            }
        }
    }
    // Hold and let go, or tap once to start and once to send.
    private func down() {
        pressedAt = Date()
        if beat == .ready { listen() }
    }
    private func up() {
        let held = pressedAt.map { Date().timeIntervalSince($0) } ?? 0
        pressedAt = nil
        guard beat == .listening else { return }
        if latched { Task { await finish() } } else if held < 0.35 { latched = true } else { Task { await finish() } }
    }
    private func listen() {
        guard beat == .ready else { return }
        Haptic.soft()
        start = Date()
        withAnimation(.settle) { beat = .listening }
        opening = Task { await store.startTalking(); if store.talk == .denied { beat = .typing } }
        limit = Task { try? await Task.sleep(for: .seconds(length)); if !Task.isCancelled { await finish() } }
    }
    private func finish() async {
        guard beat == .listening else { return }
        limit?.cancel()
        // Let the microphone finish opening first, so a quick release still closes it.
        await opening?.value
        guard beat == .listening else { return }
        withAnimation(.settle) { beat = .got }
        Haptic.success()
        await store.stopTalking()
    }
    /// Leaving without letting go sends nothing.
    private func leave() {
        limit?.cancel()
        if beat == .listening { store.cancelTalking() }
        close()
    }
}
