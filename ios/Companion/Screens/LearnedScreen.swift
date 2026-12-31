import SwiftUI

/// What helped, one promise for next week, then the light goes down.
@MainActor struct LearnedScreen: View {
    @Environment(Store.self) private var store
    @State private var copy: Keepsake?
    @State private var saving = false
    @State private var asleep: Bool
    init(asleep: Bool = false) { _asleep = State(initialValue: asleep) }

    var body: some View {
        ZStack {
            if asleep { goodnight.transition(.opacity) } else { learned.transition(.opacity) }
        }
        .sheet(isPresented: Binding(get: { copy != nil }, set: { if !$0 { copy = nil } })) { if let copy { KeepsakeSheet(copy: copy) } }
    }

    private var day: String { store.hardDay ?? "week" }
    private var helped: [Memory] { store.learned }

    private var learned: some View {
        Page {
            HeadRow(text: helped.isEmpty ? "Noted for next \(day)" : "What I learned about \(day)s", mood: store.feeling == "harder" ? .calm : .happy)
            VStack(spacing: 10) {
                ForEach(Array(helped.enumerated()), id: \.element.id) { i, m in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.title).font(.lead)
                        if !m.detail.isEmpty { Text(m.detail).font(.copy).foregroundStyle(Ink.soft) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18).background([Ink.sun, Ink.leaf, Ink.sky][i % 3], in: .rect(cornerRadius: 24))
                    .accessibilityElement(children: .combine)
                    .reveal(0.15 + Double(i) * 0.14)
                }
            }
            .padding(.top, 20)
            promise.padding(.top, 10).reveal(0.6)
            if !store.signals.sleep.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text(sleepLine).font(.lead).fixedSize(horizontal: false, vertical: true)
                    SleepBars(nights: Array(store.signals.recentNights.suffix(29)), highlight: marked).frame(height: 150)
                }
                .padding(18).background(Ink.card, in: .rect(cornerRadius: 26)).padding(.top, 10).reveal(0.8)
            }
        } footer: {
            ProblemNote { await keep() }
            Pair {
                QuietButton(title: saving ? "Saving" : "Keep a copy") { Task { await keep() } }.disabled(saving)
            } second: {
                PrimaryButton(title: "Good night") { sleep() }
            }
        }
    }

    private var promise: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Next \(day)").font(.copy)
            Text("Ideas ready by \(store.readyDay)").font(.title)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20).background(Ink.lilac, in: .rect(cornerRadius: 26))
        .accessibilityElement(children: .combine)
    }

    /// The night of the plan, once the phone has it. Until then, the nights it is hoping to change.
    private var planNight: SleepNight? { store.plan.flatMap { p in store.signals.sleep.first { $0.day == p.day } } }
    private var marked: Set<String> { planNight.map { [$0.day] } ?? Set(store.signals.shortNights.map(\.day)) }
    private var sleepLine: String {
        guard let n = planNight else { return "Your short nights so far. Tonight's shows up tomorrow." }
        let same = store.signals.recentNights.filter { $0.day != n.day && When.weekday(day: $0.day) == day }.map(\.hours)
        return n.hours > (same.max() ?? 99) ? "\(When.hours(n.hours)). Your best \(day) in weeks." : "You slept \(When.hours(n.hours))."
    }
    private func keep() async {
        saving = true
        let k = await store.keepsake()
        saving = false
        if let k { Haptic.success(); copy = k }
    }
    private func sleep() {
        Haptic.soft()
        withAnimation(.easeInOut(duration: 1.4)) { store.lateHour = true; asleep = true }
    }

    private var goodnight: some View {
        VStack(spacing: 0) {
            Spacer()
            Spoken(text: "Sleep well\(store.name.isEmpty ? "" : ", \(store.name)").", pace: 0.22, delay: 0.7).font(.hero)
            Spoken(text: "I've got next \(day).", pace: 0.18, delay: 1.9, ink: Ink.soft).font(.lead).padding(.top, 10)
            Creature(mood: .asleep).frame(width: 230, height: 230).padding(.top, 34).accessibilityHidden(true)
            Spacer(); Spacer()
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DayBackground().ignoresSafeArea() }
        .contentShape(Rectangle())
        .onTapGesture { store.go(.home) }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Goes home")
        .onAppear { store.lateHour = true }
    }
}

@MainActor struct KeepsakeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var copy: Keepsake
    var body: some View {
        SheetBody {
            Text(copy.title).font(.title).accessibilityAddTraits(.isHeader)
            Label(copy.savedTo == "box" ? "Saved to your Box" : "Kept with your Companion data. Box isn't connected.",
                  systemImage: copy.savedTo == "box" ? "checkmark.circle.fill" : "tray.fill")
                .font(.copy).foregroundStyle(Ink.soft).padding(.top, 8)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(copy.markdown.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.enumerated()), id: \.offset) { _, l in line(l) }
            }
            .foregroundStyle(Ink.paperInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20).background(Ink.paper, in: .rect(cornerRadius: 12)).padding(.top, 18)
            ShareLink(item: copy.markdown) {
                Text("Share it").font(.lead).foregroundStyle(Ink.onPeach).frame(maxWidth: .infinity, minHeight: 56).background(Ink.peach, in: .capsule)
            }
            .buttonStyle(.plain).padding(.top, 20)
            if let u = copy.url.flatMap(URL.init(string:)) { TextAction(title: "Open in Box") { openURL(u) } }
            TextAction(title: "Done") { dismiss() }
        }
    }
    @ViewBuilder private func line(_ l: String) -> some View {
        let bare = l.trimmingCharacters(in: CharacterSet(charactersIn: "#-* "))
        if l.hasPrefix("#") { Text(bare).font(.lead).padding(.top, 4) }
        else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if l.hasPrefix("- ") || l.hasPrefix("* ") { Circle().frame(width: 5, height: 5).offset(y: -3) }
                Text((try? AttributedString(markdown: l.hasPrefix("- ") || l.hasPrefix("* ") ? String(l.dropFirst(2)) : l)) ?? AttributedString(bare)).font(.copy)
            }
        }
    }
}
