import SwiftUI

/// The agent's real steps, one at a time, each with the piece of the person's own data it is about.
@MainActor struct ReadingScreen: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    /// The step on screen. It trails the stream so nothing flashes past unread.
    @State private var at = 0

    private var step: Step? { store.steps.indices.contains(at) ? store.steps[at] : nil }

    var body: some View {
        Page {
            HStack(alignment: .center, spacing: 6) {
                Creature(mood: store.problem == nil ? .curious : .concerned).frame(width: 92, height: 92).accessibilityHidden(true)
                Text(span).font(.lead).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, -6)
            if let step {
                VStack(alignment: .leading, spacing: 0) {
                    Text(step.title).font(.title).accessibilityAddTraits(.isHeader)
                    if !step.detail.isEmpty { Text(step.detail).font(.copy).foregroundStyle(Ink.soft).padding(.top, 6) }
                    SignalPiece(source: step.source).padding(.top, 20)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                .id(step.id)
                .transition(still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 34)),
                                                            removal: .opacity.combined(with: .offset(y: -26)).combined(with: .scale(scale: 0.96, anchor: .top))))
            } else if store.problem == nil {
                Text("Opening what you shared").font(.title).padding(.top, 14)
            }
        } footer: {
            ProblemNote { await store.read() }
            trail
        }
        .task(id: store.steps.count) { await turnPages() }
        .onChange(of: at) { Haptic.soft() }
    }

    /// Everything read so far, as a quiet row of marks.
    private var trail: some View {
        HStack(spacing: 8) {
            ForEach(Array(store.steps.enumerated()), id: \.element.id) { i, s in
                Image(systemName: SourceIcon.name(s.source))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(i == at ? Ink.onPeach : Ink.soft)
                    .frame(width: 36, height: 36)
                    .background(i == at ? Ink.peach : Ink.card.opacity(i < at ? 1 : 0.4), in: .circle)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .frame(minHeight: 40)
        .animation(.settle, value: store.steps.count).animation(.settle, value: at)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(store.steps.isEmpty ? "Starting" : "Step \(at + 1)")
    }
    private var span: String {
        let days = store.signals.sleep.count
        guard days >= 14 else { return "Reading what you shared" }
        return "Reading your last \(Count.word(Int((Double(days) / 7).rounded())).lowercased()) weeks"
    }
    private func turnPages() async {
        while at < store.steps.count - 1 {
            // Keep up when the stream runs ahead.
            let behind = store.steps.count - 1 - at
            try? await Task.sleep(for: .seconds(behind > 2 ? 0.9 : 1.9))
            if Task.isCancelled { return }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.84)) { at += 1 }
        }
    }
}

/// The last four weeks with each source on its own row, so what falls on the same day can be seen.
/// It shows what is there and leaves the conclusion to the agent.
@MainActor struct LinedUp: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var signals: Signals
    @State private var on = false

    var body: some View {
        let rows = rows
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                VStack(alignment: .leading, spacing: 7) {
                    Text(row.name).font(.small).foregroundStyle(Ink.soft)
                    HStack(spacing: 3) {
                        ForEach(Array(row.hits.enumerated()), id: \.offset) { c, hit in
                            RoundedRectangle(cornerRadius: 4).fill(hit ? row.tint : Ink.deep.opacity(0.7))
                                .frame(height: 30)
                                .scaleEffect(y: on || still ? 1 : 0.15, anchor: .bottom).opacity(on ? 1 : 0)
                                .animation(.spring(response: 0.4, dampingFraction: 0.7).delay(Double(c) * 0.025 + Double(r) * 0.08), value: on)
                        }
                    }
                }
            }
        }
        .padding(18).background(Ink.card, in: .rect(cornerRadius: 26))
        .onAppear { on = true }
        .accessibilityElement(children: .ignore).accessibilityLabel("Your last four weeks, lined up by day")
    }
    private var rows: [(name: String, tint: Color, hits: [Bool])] {
        let days = signals.recentNights.suffix(28).map(\.day)
        // Past midnight still belongs to the evening before.
        func evening(_ d: Date) -> String { Week.day(d.addingTimeInterval(-5 * 3600)) }
        let texts = Set(signals.lateTexts.map { evening($0.at) }), short = Set(signals.shortNights.map(\.day)), wrote = Set(signals.journal.map { evening($0.at) })
        return [(name: "Late texts", tint: Ink.sky, hits: days.map(texts.contains)), (name: "Short nights", tint: Ink.lilac, hits: days.map(short.contains)),
                (name: "Journal", tint: Ink.sun, hits: days.map(wrote.contains))].filter { $0.hits.contains(true) }
    }
}

/// A small true piece of what this source holds.
@MainActor struct SignalPiece: View {
    @Environment(Store.self) private var store
    var source: String
    private var s: Signals { store.signals }

    var body: some View {
        switch source {
        case "messages" where !s.lateTexts.isEmpty: texts
        case "sleep" where !s.sleep.isEmpty: nights
        case "journal" where !s.journal.isEmpty: words(s.journal.max { $0.at < $1.at }!)
        case "notes" where !s.notes.isEmpty: words(s.notes.max { $0.at < $1.at }!)
        case "calendar" where !s.repeatingEvening.isEmpty: evenings
        case "music" where !s.playlists.isEmpty: music
        case "people" where s.trusted != nil: person(s.trusted!)
        case "location" where !s.places.isEmpty: places
        case "thinking" where !s.sleep.isEmpty: LinedUp(signals: s)
        default: EmptyView()
        }
    }

    private var texts: some View {
        VStack(alignment: .trailing, spacing: 12) {
            ForEach(Array(s.lateTexts.suffix(4).enumerated()), id: \.element.id) { i, m in
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(When.short(m.at)), \(When.time(m.at))").font(.small).foregroundStyle(Ink.soft)
                    Bubble(text: m.text, mine: true)
                }
                .reveal(0.2 + Double(i) * 0.28)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
    private var nights: some View {
        VStack(alignment: .leading, spacing: 14) {
            SleepBars(nights: Array(s.recentNights.suffix(28)), highlight: Set(s.shortNights.map(\.day))).frame(height: 190)
            if let usual = s.usualHours { Text("Other nights are closer to \(When.hours(usual)).").font(.copy).foregroundStyle(Ink.soft) }
        }
        .padding(18).background(Ink.card, in: .rect(cornerRadius: 26))
    }
    /// Lit up word by word, at the pace of someone reading it.
    private func words(_ e: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(When.long(e.at)).font(.small).foregroundStyle(Ink.paperInk.opacity(0.7))
            Spoken(text: e.text, pace: 0.07, delay: 0.35, unread: 0.3, ink: Ink.paperInk).font(.journal).lineSpacing(7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(Ink.paper, in: .rect(cornerRadius: 10))
        .rotationEffect(.degrees(-0.8))
        .shadow(color: .black.opacity(0.1), radius: 14, y: 8)
    }
    private var evenings: some View {
        VStack(spacing: 8) {
            ForEach(Array(s.repeatingEvening.enumerated()), id: \.offset) { i, r in
                HStack(spacing: 14) {
                    Text(When.short(r.day)).font(.small).foregroundStyle(Ink.soft).frame(minWidth: 52, alignment: .leading)
                    Text(r.title ?? "Nothing planned").font(.copy.weight(r.title == nil ? .regular : .semibold))
                        .foregroundStyle(r.title == nil ? Ink.soft : Ink.cream)
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).padding(.horizontal, 16)
                        .background {
                            if r.title == nil { RoundedRectangle(cornerRadius: 15).strokeBorder(Ink.faint, style: .init(lineWidth: 1.5, dash: [5, 5])) }
                            else { RoundedRectangle(cornerRadius: 15).fill(Ink.leaf) }
                        }
                }
                .accessibilityElement(children: .combine)
                .reveal(0.15 + Double(i) * 0.16)
            }
        }
    }
    private var music: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(s.playlists.prefix(3).enumerated()), id: \.element.id) { i, p in
                Label { Text(p.sharedWith.map { "\(p.name), shared with \($0)" } ?? p.name).font(.lead) } icon: { Image(systemName: "music.note") }
                    .foregroundStyle(p.sharedWith == nil ? Ink.cream : Ink.soft)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(p.sharedWith == nil ? Ink.sky : Ink.card, in: .rect(cornerRadius: 18))
                    .reveal(0.2 + Double(i) * 0.2)
            }
        }
    }
    private func person(_ p: Person) -> some View {
        HStack(spacing: 16) {
            Text(p.name.prefix(1)).font(.title).frame(width: 60, height: 60).background(Ink.sun, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.lead)
                Text(p.lastSeen.flatMap { When.date($0) }.map { "Last seen \(When.short($0))" } ?? p.relation).font(.copy).foregroundStyle(Ink.soft)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Ink.card, in: .rect(cornerRadius: 26)).reveal(0.2)
    }
    private var places: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(s.places.prefix(3).enumerated()), id: \.element.id) { i, p in
                HStack { Text(p.name).font(.lead); Spacer(); Text("\(p.driveMinutes) min away").font(.copy).foregroundStyle(Ink.soft) }
                    .padding(16).background(Ink.card, in: .rect(cornerRadius: 18)).reveal(0.2 + Double(i) * 0.2)
            }
        }
    }
}
