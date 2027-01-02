import SwiftUI

/// What helps, in plain groups anyone can answer. Turning one on asks who, where or which, with ideas from what they connected.
@MainActor struct HelpsScreen: View {
    @Environment(Store.self) private var store
    @State private var on: Set<String> = []
    @State private var picks: Set<String> = []
    /// What they typed themselves, under the thing it belongs to.
    @State private var added: [String: [Help]] = [:]
    @State private var adding: HelpNeed?

    var body: some View {
        Page(plain: true) {
            SetupBar(step: 2) { store.go(.connect) }
            Headline(text: "What helps when it's hard?").padding(.top, 8)
            Text("Pick a few, then make them yours. Companion suggests only things like these.")
                .font(.copy).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            ForEach(HelpNeed.groups, id: \.title) { group in
                Text(group.title).font(.small.weight(.semibold)).foregroundStyle(Ink.soft).padding(.top, 20).padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                Panel(padding: 0) {
                    ForEach(group.needs) { n in
                        row(n)
                        if n.id != group.needs.last?.id { Rectangle().fill(Ink.line.opacity(0.6)).frame(height: 1).padding(.leading, 58) }
                    }
                }
            }
            Text("What you can count on").font(.lead).padding(.top, 28).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                promise("hand.raised", "It asks before it does anything.")
                promise("bell", "No daily reminders. It reaches out only when signs line up, like a hard message and a racing heart. Your lock screen shows no names and no feelings.")
                promise("phone", store.signals.trusted.map { "If you're in danger, it shows 988 and \($0.name)." } ?? "If you're in danger, it shows 988 right away.")
                promise("cross.case", "It's a companion, not a therapist.")
            }
            .padding(.top, 12)
        } footer: {
            PrimaryButton(title: on.isEmpty ? "Skip and continue" : "Continue", action: next)
        }
        .task {
            // Already answered: show the answers lighting up one by one.
            for h in store.signals.helps where on.isEmpty || !chosen.contains(where: { $0.id == h.id }) {
                try? await Task.sleep(for: .seconds(0.35))
                withAnimation(.settle) { show(h) }
                Haptic.tap()
            }
        }
        .onChange(of: store.heard) { _, words in if let n = adding, !words.isEmpty { add(words, to: n) } }
        .sheet(item: $adding) { n in
            WordsSheet(title: n.ask, hint: "Anything at all", examples: n.examples, send: "Add it") { add($0, to: n) }
        }
    }

    private func options(_ n: HelpNeed) -> [Help] { n.options(store.signals) + (added[n.id] ?? []) }
    /// What they turned on, as specific as they made it.
    private var chosen: [Help] {
        HelpNeed.all.filter { on.contains($0.id) }.flatMap { n in
            let some = options(n).filter { picks.contains($0.id) }
            return some.isEmpty ? [n.plain] : some
        }
    }
    private func show(_ h: Help) {
        let n = HelpNeed.all.first { $0.id == h.id || $0.options(store.signals).contains { $0.id == h.id } } ?? HelpNeed.all.first { $0.kind == h.kind } ?? HelpNeed.other
        on.insert(n.id)
        guard h.id != n.id else { return }
        if !options(n).contains(where: { $0.id == h.id }) { added[n.id, default: []].append(h) }
        picks.insert(h.id)
    }
    private func next() {
        store.setHelps(chosen)
        Haptic.soft()
        Task {
            // Asked here, right under what it would be used for.
            await store.notifier.ask()
            guard store.stage == .helps else { return }
            store.go(.reading)
            await store.read()
        }
    }
    private func row(_ n: HelpNeed) -> some View {
        let isOn = on.contains(n.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button { toggle(n.id) } label: {
                HStack(spacing: 14) {
                    Image(systemName: Self.icon(n.kind)).font(.system(size: 17)).frame(width: 28)
                    Text(n.title).font(.copy.weight(.semibold)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    CheckBox(on: isOn)
                }
                .padding(.horizontal, 16).frame(minHeight: 56).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore).accessibilityLabel(n.title)
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton).accessibilityAction { toggle(n.id) }
            if isOn, !n.ask.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(n.ask).font(.small).foregroundStyle(Ink.soft)
                    Flow(spacing: 8) {
                        ForEach(options(n)) { h in small(h.title, on: picks.contains(h.id)) { pick(h.id) } }
                        small("Add your own", icon: "plus") { adding = n }
                    }
                    // Where a choice and something close by meet, say so.
                    ForEach(options(n).filter { picks.contains($0.id) && n.kind != "person" && $0.detail.contains("away") }) { h in
                        Label(h.detail, systemImage: "mappin.and.ellipse").font(.small).foregroundStyle(Ink.peachText)
                    }
                }
                .padding(.leading, 58).padding(.trailing, 16).padding(.bottom, 16)
                .transition(.opacity)
            }
        }
    }
    private func small(_ title: String, icon: String? = nil, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                else if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
                Text(title).font(.small.weight(.semibold))
            }
            .foregroundStyle(icon == nil ? Ink.cream : Ink.peachText)
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(on ? Ink.leaf : Ink.raised, in: .capsule)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func promise(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(Ink.peachText).frame(width: 22).accessibilityHidden(true)
            Text(text).font(.small).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func toggle(_ id: String) {
        Haptic.tap()
        withAnimation(.settle) { if on.remove(id) == nil { on.insert(id) } }
    }
    private func pick(_ id: String) {
        Haptic.tap()
        withAnimation(.settle) { if picks.remove(id) == nil { picks.insert(id) } }
    }
    private func add(_ words: String, to n: HelpNeed) {
        let h = Help(id: "custom-\(UUID().uuidString.prefix(8))", title: words, detail: "You told me", kind: n.kind)
        withAnimation(.settle) { added[n.id, default: []].append(h); picks.insert(h.id); on.insert(n.id) }
        Haptic.success()
    }
    static func icon(_ kind: String) -> String {
        switch kind {
        case "person": "person.2.fill"
        case "call": "phone.fill"
        case "show": "play.tv.fill"
        case "shower": "shower.fill"
        case "move": "figure.dance"
        case "write": "pencil.line"
        case "rest": "bed.double.fill"
        case "place", "walk": "figure.walk"
        case "sunset", "leave": "sun.horizon.fill"
        case "music": "music.note"
        case "food", "meal": "fork.knife"
        case "space": "moon.fill"
        default: "sparkles"
        }
    }
    static func tint(_ kind: String) -> Color {
        switch kind {
        case "person", "meal", "call": Ink.blush
        case "place", "sunset", "leave", "show": Ink.sun
        case "music", "shower", "write": Ink.sky
        case "food", "walk", "move": Ink.leaf
        default: Ink.lilac
        }
    }
}
