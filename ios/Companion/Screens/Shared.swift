import SwiftUI

// Pieces only the screens share: page layout, reveals, dates, reading facts out of Signals.

// MARK: - Page

/// Scrolling, left-aligned page with a footer that stays put, or joins the scroll at accessibility sizes.
@MainActor struct Page<Content: View, Footer: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Short pages stand on the hills. Pages that scroll get open sky and a solid base under their buttons.
    var land = false
    /// No sky: for screens that are a form.
    var plain = false
    /// Brings the view with this id up into sight when it changes.
    var reveal: String?
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { reader in ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content
                    if typeSize.isAccessibilitySize { footerStack.padding(.top, 32) }
                }
                .padding(.horizontal, Gap.side)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: reveal) { _, id in
                guard let id else { return }
                Task { try? await Task.sleep(for: .seconds(0.35)); withAnimation(.settle) { reader.scrollTo(id, anchor: .bottom) } }
            } }
            .mask {
                VStack(spacing: 0) {
                    Rectangle().ignoresSafeArea(edges: .top)
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: typeSize.isAccessibilitySize ? 0 : 18)
                }
            }
            if !typeSize.isAccessibilitySize {
                footerStack
                    .padding(.horizontal, Gap.side)
                    .padding(.top, 4).padding(.bottom, 8)
                    .frame(maxWidth: 560).frame(maxWidth: .infinity)
                    .background { if !land { Ink.night.ignoresSafeArea(edges: .bottom) } }
            }
        }
        .foregroundStyle(Ink.cream)
        .background {
            ZStack(alignment: .bottom) {
                if plain { Ink.night.ignoresSafeArea() } else { DayBackground(horizon: land ? 0.8 : 1).ignoresSafeArea() }
                if !land, !plain {
                    LinearGradient(colors: [Ink.night.opacity(0), Ink.night], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.7))
                        .frame(height: 320).ignoresSafeArea(edges: .bottom)
                }
            }
        }
    }
    private var footerStack: some View {
        VStack(spacing: 6) { footer }.frame(maxWidth: .infinity)
    }
}
enum Gap {
    static let side: CGFloat = 24
    static let section: CGFloat = 32
}

/// Headline of a few words, one supporting line at most.
@MainActor struct Headline: View {
    var text: String
    var support: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.hero).accessibilityAddTraits(.isHeader)
            if let support { Text(support).font(.copy).foregroundStyle(Ink.soft) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Headline at the top of a page.
@MainActor struct HeadRow: View {
    var text: String
    var support: String?
    var mood: Mood
    var body: some View {
        Headline(text: text, support: support).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Motion

@MainActor private struct Reveal: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    var delay: Double
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || still ? 0 : 18)
            .scaleEffect(shown || still ? 1 : 0.97)
            .onAppear {
                withAnimation(still ? .easeOut(duration: 0.25) : .spring(response: 0.55, dampingFraction: 0.78).delay(delay)) { shown = true }
            }
    }
}
extension View {
    /// Content that settles in. `delay` orders it by meaning.
    func reveal(_ delay: Double = 0) -> some View { modifier(Reveal(delay: delay)) }
    /// Full-size touch target.
    func target() -> some View { frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
}
extension Animation {
    static let settle = Animation.spring(response: 0.5, dampingFraction: 0.82)
}

/// Words arrive one after another, the way someone says them. `unread` above 0 starts them dimmed, the way someone reads.
@MainActor struct Spoken: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var text: String
    var pace: Double = 0.075
    var delay: Double = 0
    var unread: Double = 0
    var ink: Color = Ink.cream
    @State private var start = Date.distantFuture
    @State private var finished = false

    private var words: [String] { text.components(separatedBy: " ") }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: finished || still)) { t in
            Text(line(at: still || finished ? .infinity : t.date.timeIntervalSince(start)))
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .task(id: text) {
            finished = false
            start = Date().addingTimeInterval(delay)
            try? await Task.sleep(for: .seconds(delay + pace * Double(words.count) + 0.5))
            if !Task.isCancelled { finished = true }
        }
    }
    private func line(at time: Double) -> AttributedString {
        var out = AttributedString()
        for (i, word) in words.enumerated() {
            var piece = AttributedString(i == 0 ? word : " " + word)
            let k = min(1, max(0, (time - Double(i) * pace) / 0.32))
            piece.foregroundColor = ink.opacity(unread + (1 - unread) * k)
            out += piece
        }
        return out
    }
}

// MARK: - Buttons

/// The main action, or what is still missing before it can happen.
@MainActor struct MainAction: View {
    var title: String
    var missing: String?
    var busy = false
    var action: () -> Void
    var body: some View {
        if let missing {
            Text(missing).font(.lead).foregroundStyle(Ink.soft).multilineTextAlignment(.center)
                .padding(.horizontal, 20).frame(maxWidth: .infinity, minHeight: 56)
                .background(Ink.card.opacity(0.92), in: .rect(cornerRadius: 24)).padding(.bottom, 5)
        } else { PrimaryButton(title: title, busy: busy, action: action) }
    }
}
/// Small text action for sheets, where a second key would compete.
@MainActor struct TextAction: View {
    var title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).font(.lead).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle()) }
            .buttonStyle(SquishStyle()).foregroundStyle(Ink.cream)
    }
}
/// Two answers side by side, stacked when the words get large.
@MainActor struct Pair<A: View, B: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder var first: A
    @ViewBuilder var second: B
    var body: some View {
        if size > .xxLarge { VStack(spacing: 8) { second; first } } else { HStack(spacing: 10) { first; second } }
    }
}

// MARK: - Notes

@MainActor struct ProblemNote: View {
    @Environment(Store.self) private var store
    var retryTitle = "Try again"
    var retry: () async -> Void
    var body: some View {
        if let problem = store.problem {
            VStack(alignment: .leading, spacing: 2) {
                Text(problem).font(.copy).fixedSize(horizontal: false, vertical: true)
                Button(retryTitle) { store.problem = nil; Task { await retry() } }
                    .font(.copy.weight(.semibold)).buttonStyle(.plain).target()
            }
            .foregroundStyle(Ink.cream)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 6)
            .background(Ink.raised, in: .rect(cornerRadius: 22))
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }
}

@MainActor struct OfflineNote: View {
    @Environment(Store.self) private var store
    var body: some View {
        if store.offline {
            Label("Offline, so this is a saved example.", systemImage: "wifi.slash")
                .font(.small).foregroundStyle(Ink.soft)
        }
    }
}

/// What it is doing with the person's words, then what it said back.
@MainActor struct SaidNote: View {
    @Environment(Store.self) private var store
    var body: some View {
        Group {
            if store.talk == .thinking {
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text(store.steps.last?.title ?? "Thinking").font(.copy).foregroundStyle(Ink.soft) }
            } else if !store.said.isEmpty { Bubble(text: store.said) }
        }
        .transition(.opacity.combined(with: .offset(y: 10)))
        .animation(.settle, value: store.said).animation(.settle, value: store.talk)
    }
}

/// Setup is two short steps, and you can always go back one.
@MainActor struct SetupBar: View {
    var step: Int
    var back: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 18, weight: .bold)).target() }
                .buttonStyle(.plain).padding(.leading, -14).accessibilityLabel("Back")
            ForEach(1 ... 2, id: \.self) { i in
                Capsule().fill(i <= step ? Ink.peach : Ink.line).frame(height: 4)
            }
            Color.clear.frame(width: 30, height: 1)
        }
        .frame(height: 44).padding(.top, -10).padding(.bottom, 4)
        .accessibilityElement(children: .contain).accessibilityLabel("Step \(step) of 2")
    }
}
@MainActor struct TopBar<Trailing: View>: View {
    var backTitle = "Back"
    var back: (() -> Void)?
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .bold)).target()
                }
                .buttonStyle(.plain).padding(.leading, -14).accessibilityLabel(backTitle)
            }
            if back != nil { Spacer() }
            trailing
        }
        .foregroundStyle(Ink.cream)
        .frame(minHeight: 44)
    }
}
extension TopBar where Trailing == EmptyView {
    init(backTitle: String = "Back", back: (() -> Void)?) { self.init(backTitle: backTitle, back: back, trailing: { EmptyView() }) }
}

/// Type it or say it.
@MainActor struct WordsSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var title: String
    var hint: String
    var examples: [String]
    var send: String
    var submit: (String) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        SheetBody {
            Text(title).font(.title).accessibilityAddTraits(.isHeader)
            TextField("", text: $text, prompt: Text(hint).foregroundStyle(Ink.faint), axis: .vertical)
                .textFieldStyle(.plain).font(.lead).lineLimit(2...7).focused($typing)
                .padding(18).frame(maxWidth: .infinity, alignment: .topLeading)
                .background(Ink.raised, in: .rect(cornerRadius: 20))
                .padding(.top, 18)
                .accessibilityLabel(hint)
            if clean.isEmpty {
                Flow(spacing: 8) {
                    ForEach(examples, id: \.self) { e in Chip(title: e) { text = e; Haptic.tap() } }
                }
                .padding(.top, 14)
                TalkButton(compact: true).frame(maxWidth: .infinity).padding(.top, 24)
            } else {
                PrimaryButton(title: send) { typing = false; submit(clean); dismiss() }.padding(.top, 20)
            }
        }
        .animation(.settle, value: clean.isEmpty)
        .onChange(of: store.talk) { old, new in
            // Spoken words were heard: the screen behind shows what changed.
            if old == .thinking, new != .thinking, !store.heard.isEmpty { dismiss() }
        }
    }
    private var clean: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Sheet that is as tall as what is in it.
@MainActor struct SheetBody<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 320
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Gap.side).padding(.top, 34).padding(.bottom, 20)
                .background(GeometryReader { g in Color.clear.preference(key: HeightKey.self, value: g.size.height) })
        }
        .scrollBounceBehavior(.basedOnSize)
        .onPreferenceChange(HeightKey.self) { h in Task { @MainActor in if abs(h - height) > 1 { height = h } } }
        .foregroundStyle(Ink.cream)
        #if os(macOS)
        .frame(width: 375).frame(minHeight: height)
        .background(Ink.card)
        #endif
        .presentationDetents([.height(height), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Ink.card)
        .presentationCornerRadius(36)
    }
}
private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Wrapping row for chips.
struct Flow: Layout {
    var spacing: CGFloat = 10
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = place(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? r.width, height: r.height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in place(b.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .init(width: b.width, height: nil))
        }
    }
    private func place(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
        for v in subviews {
            let s = v.sizeThatFits(.init(width: width, height: nil))
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing; row = max(row, s.height); widest = max(widest, x - spacing)
        }
        return (points, widest, y + row)
    }
}

// MARK: - Dates

enum When {
    private static func make(_ template: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.setLocalizedDateFormatFromTemplate(template); return f
    }
    private static let monthDay = make("MMMd"), clock = make("jmm"), full = make("EEEEMMMMd")

    static func date(_ day: String) -> Date? { Week.date(day: day) }
    static func short(_ d: Date) -> String { monthDay.string(from: d) }
    static func short(day: String) -> String { date(day).map(short) ?? day }
    static func long(_ d: Date) -> String { full.string(from: d) }
    /// "5:52 PM", or "4 PM" on the hour
    static func time(_ d: Date) -> String {
        clock.string(from: d).replacingOccurrences(of: "\u{202f}", with: " ").replacingOccurrences(of: ":00", with: "")
    }
    static func weekday(_ n: Int) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names[((n - 1) % 7 + 7) % 7]
    }
    static func weekday(of d: Date) -> String { weekday(Week.calendar.component(.weekday, from: d)) }
    static func weekday(day: String) -> String? { date(day).map(weekday(of:)) }
    private static func hour(_ h: Int) -> (String, String) {
        let x = (h % 24 + 24) % 24
        return ("\(x % 12 == 0 ? 12 : x % 12)", x < 12 ? "AM" : "PM")
    }
    /// "5 to 11 PM", "10 PM to 1 AM"
    static func window(_ a: Int, _ b: Int) -> String {
        let s = hour(a), e = hour(b)
        if b % 24 == 0 { return "\(s.0) \(s.1) to midnight" }
        return s.1 == e.1 ? "\(s.0) to \(e.0) \(e.1)" : "\(s.0) \(s.1) to \(e.0) \(e.1)"
    }
    /// "3h 54m"
    static func hours(_ h: Double) -> String { let m = Int((h * 60).rounded()); return "\(m / 60)h \(String(format: "%02d", m % 60))m" }
}
enum Count {
    static func word(_ n: Int) -> String {
        let w = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"]
        return n >= 0 && n < w.count ? w[n] : "\(n)"
    }
    static func of(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
}

// MARK: - The person's own data, read plainly

extension Signals {
    private var cal: Calendar { Week.calendar }
    /// Messages they sent between 10 PM and 4 AM, newest last.
    var lateTexts: [Message] {
        messages.filter { $0.fromMe && { $0 >= 22 || $0 < 4 }(cal.component(.hour, from: $0.at)) }.sorted { $0.at < $1.at }
    }
    /// How many late texts each evening held. After midnight still counts as the evening before.
    var lateByEvening: [String: Int] {
        Dictionary(grouping: lateTexts) { Week.day($0.at.addingTimeInterval(-4 * 3600)) }.mapValues(\.count)
    }
    var recentNights: [SleepNight] { Array(sleep.sorted { $0.day < $1.day }.suffix(35)) }
    var shortNights: [SleepNight] { recentNights.filter { $0.hours < 5 } }
    /// Typical night, leaving the short ones out.
    var usualHours: Double? {
        let rest = recentNights.filter { $0.hours >= 5 }.map(\.hours).sorted()
        return rest.isEmpty ? nil : rest[rest.count / 2]
    }
    /// An evening that used to repeat every week, and what each of those evenings has held lately.
    var repeatingEvening: [(day: Date, title: String?)] {
        let evenings = calendar.filter { cal.component(.hour, from: $0.start) >= 17 }
        let groups = Dictionary(grouping: evenings) { "\($0.title)|\(cal.component(.weekday, from: $0.start))" }
        guard let best = groups.values.filter({ $0.count >= 2 }).max(by: { $0.count < $1.count }),
              let first = best.map(\.start).min(),
              let lastKnown = (sleep.compactMap { When.date($0.day) } + messages.map(\.at) + best.map(\.start)).max() else { return [] }
        var rows: [(Date, String?)] = [], d = cal.startOfDay(for: first)
        while d <= lastKnown {
            rows.append((d, evenings.first { cal.isDate($0.start, inSameDayAs: d) }?.title))
            guard let n = cal.date(byAdding: .day, value: 7, to: d) else { break }
            d = n
        }
        let empties = rows.reversed().prefix { $0.1 == nil }.count
        return Array(rows.suffix(max(4, min(6, empties + 2)))).map { (day: $0.0, title: $0.1) }
    }
    var trusted: Person? { people.first(where: \.trusted) }
}

extension Store {
    /// The weekday this is all about, from the insight or the plan. Never assumed.
    var hardDay: String? { insight.map { When.weekday($0.weekday) } ?? plan.flatMap { When.weekday(day: $0.day) } }

    /// The agent prepares three days before the hard day.
    var readyDay: String { insight.map { When.weekday($0.weekday - 3) } ?? "then" }

    /// Turning a source off drops what it had given.
    func turnOff(_ kind: SourceKind) {
        connected.remove(kind)
        switch kind {
        case .messages: signals.messages = []; importedChat = nil
        case .journal: signals.journal = []
        case .notes: signals.notes = []
        case .health: signals.sleep = []
        case .calendar: signals.calendar = []
        case .music: signals.playlists = []
        case .location: signals.places = []
        }
    }
    func isToday(_ day: String) -> Bool { day == Week.day(now) }
    func checkHealth() async -> Health? { try? await agent.health() }
    func recentActivity() async -> [Deed] { (try? await agent.activity()) ?? [] }
    /// What a source actually handed over, in one short line.
    func received(_ kind: SourceKind) -> String? {
        func n(_ c: Int, _ one: String, _ many: String) -> String? { c == 0 ? nil : Count.of(c, one, many) }
        switch kind {
        case .messages: return n(signals.messages.count, "message", "messages").map { m in importedChat.map { "\(m) with \($0)" } ?? m }
        case .journal: return n(signals.journal.count, "entry", "entries")
        case .notes: return n(signals.notes.count, "note", "notes")
        case .health: return n(signals.sleep.count, "night", "nights")
        case .calendar: return n(signals.calendar.count, "event", "events")
        case .music: return n(signals.playlists.count, "playlist", "playlists")
        case .location: return n(signals.places.count, "place close by", "places close by")
        }
    }
}

// MARK: - Real people

/// Calls the trusted person. Asks for the number once and keeps it on this phone only.
@MainActor struct CallTrusted<Label: View>: View {
    @Environment(\.openURL) private var openURL
    @AppStorage("trustedPhone") private var phone = ""
    var name: String
    @ViewBuilder var label: Label
    @State private var asking = false
    @State private var draft = ""
    var body: some View {
        Button {
            Haptic.tap()
            if let url { openURL(url) } else { asking = true }
        } label: { label }
        .buttonStyle(.plain)
        .accessibilityLabel("Call \(name)")
        .alert("What's \(name)'s number?", isPresented: $asking) {
            TextField("Phone number", text: $draft)
                #if os(iOS)
                .keyboardType(.phonePad)
                #endif
            Button("Save and call") { phone = draft; if let url { openURL(url) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It stays on this phone.") }
    }
    private var url: URL? {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        return digits.count < 3 ? nil : URL(string: "tel:\(digits)")
    }
}
